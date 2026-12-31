"""Regression cases for scoped policy lookups, changing conditions and plan persistence."""
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

temp = tempfile.TemporaryDirectory()
os.environ["GUIDE_DB"] = "sqlite:///" + Path(temp.name, "checks.db").as_posix()
import guide


def tearDownModule():
    guide.engine.dispose()
    temp.cleanup()


class AdvisorTest(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(guide.app)
        self.state = dict(kind="washer", budget=4000, width=60, dry=True, free=False, selected="W10")

    def turn(self, intent="search", index=None, **changes):
        action = dict(intent=intent, index=index, state={**self.state, **changes})
        reply = self.client.post("/api/consult", json=dict(message="咨询", state=self.state, request=action))
        self.assertEqual(reply.status_code, 200)
        self.assertIn("event: step", reply.text)
        result = json.loads(reply.text.split("event: result\ndata: ")[1])
        self.state = result["state"]
        return result

    def test_limits_inclusive(self):
        self.assertEqual(self.turn(width=59.5, budget=3699)["ids"], ["W9", "W10"])

    def test_switch_reference(self):
        b = self.turn("clause", 2, topic="install")
        a = self.turn("clause", 1, topic="install")
        self.assertIn("标准安装免费", b["answer"])
        self.assertIn("80 元", a["answer"])
        self.assertTrue(a["source"].startswith("W9 "))

    def test_no_results(self):
        r = self.turn(budget=300)
        self.assertEqual(r["ids"], [])
        self.assertIsNone(r["source"])

    def test_invalid_ordinal(self):
        self.assertIsNone(self.turn("clause", 4, topic="ship")["source"])

    def test_unknown_item(self):
        self.assertIsNone(self.turn("clause", selected="T65", topic="install")["source"])

    def test_free_installation(self):
        self.assertEqual(self.turn(free=True)["ids"], ["W10", "W10P"])

    def test_unsupported_field(self):
        self.assertEqual(self.client.post("/api/consult", json={"text":"test"}).status_code, 422)

    def test_social(self):
        with patch.object(guide, "retrieve", side_effect=AssertionError):
            self.assertIsNone(self.turn("social")["source"])

    def test_model_topic(self):
        with patch.object(guide, "classify", AsyncMock(return_value="ship")):
            self.assertIn("配送", self.turn("unknown")["source"])

    def test_isolation(self):
        plan = self.client.put("/api/plan", json=["W9", "T65"]).json()
        self.assertEqual(plan["total"], 6798)
        self.assertIsNone(TestClient(guide.app).get("/api/plan").json()["ids"])
        self.assertEqual(self.client.get("/api/plan").json()["ids"], plan["ids"])
        self.assertEqual(self.client.put("/api/plan",json=[]).json()["total"], 0)

    def test_bad_plan(self):
        for ids in [["W9","W9"],["unknown"]]:
            self.assertEqual(self.client.put("/api/plan", json=ids).status_code,422)
