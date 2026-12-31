"""Local storefront API. Start from the repository root with uvicorn guide:app --app-dir agent-service."""
from __future__ import annotations

import hashlib
import json
import os
import secrets
from pathlib import Path
from typing import Literal, TypedDict

import httpx
from fastapi import FastAPI, Request, Response
from fastapi.responses import StreamingResponse
from fastapi.staticfiles import StaticFiles
from langgraph.graph import END, START, StateGraph
from pydantic import BaseModel, Field
from sqlalchemy import create_engine, text

ROOT = Path(__file__).resolve().parents[1]
PRODUCTS = json.loads((ROOT / "frontend/src/catalog.json").read_text(encoding="utf8"))
INDEX = {p["id"]: p for p in PRODUCTS}
TOPICS = {"install": "安装收费", "returns": "退换条件", "ship": "配送范围", "warranty": "保修期限"}
Topic = Literal["install", "returns", "ship", "warranty"]
Kind = Literal["washer", "fridge", "ac", "tv"]


class Selection(BaseModel):
    kind: Kind
    budget: float = Field(ge=0, le=1_000_000)
    width: float = Field(ge=0, le=1_000_000)
    free: bool
    dry: bool
    selected: str = Field(max_length=32)
    topic: Topic | None = None


class Action(BaseModel):
    intent: Literal["unknown", "social", "handoff", "search", "clause", "detail", "compare"]
    state: Selection
    index: int | None = None


class Turn(BaseModel):
    message: str = Field(min_length=1, max_length=300)
    state: Selection
    request: Action


class Session(TypedDict, total=False):
    turn: Turn
    action: Action
    items: list[dict]
    engine: str
    answer: str
    source: str


def shortlist(s: Selection):
    options = [p for p in PRODUCTS if p["kind"] == s.kind
               and (not s.budget or p["price"] <= s.budget)
               and (not s.width or p["width"] <= s.width)
               and (not s.free or p["free"])
               and (not s.dry or "洗烘" in p["feature"])]
    return sorted(options, key=lambda p: p["price"])[:3]


async def classify(message: str) -> str | None:
    """Optional private chat gateway. Only a topic from the allowlist can affect retrieval."""
    base = os.environ.get("GUIDE_CHAT_API")
    token = os.environ.get("GUIDE_CHAT_TOKEN")
    if not base or not token:
        return None
    prompt = ("仅做家电咨询意图分类。安装费用或材料=install，配送送货=ship，"
              "退换货=returns，保修维修=warranty，其他=unknown。只返回一个英文代码。输入：" + message)
    async with httpx.AsyncClient(base_url=base.rstrip("/") + "/", timeout=9,
                                 headers={"Authorization": "Bearer " + token}, trust_env=False) as client:
        response = await client.post("conversations", json={"title": "选品台 · 售后分类"})
        response.raise_for_status()
        payload = {"conversation_id": response.json()["id"], "message": prompt}
        async with client.stream("POST", "chat", json=payload) as stream:
            stream.raise_for_status()
            parts = []
            async for line in stream.aiter_lines():
                if not line.startswith("data:"):
                    continue
                fragment = line[5:].strip()
                if fragment in ("[DONE]", "END"):
                    break
                try:
                    data = json.loads(fragment)
                except ValueError:
                    data = fragment
                if isinstance(data, dict):
                    data = data.get("content") or data.get("delta") or data.get("text") or ""
                if isinstance(data, str):
                    parts.append(data)
    label = "".join(parts).strip().lower()
    return label if label in TOPICS else None


async def route(s: Session):
    action = s["turn"].request.model_copy(deep=True)
    if action.intent == "unknown":
        try:
            label = await classify(s["turn"].message)
        except (httpx.HTTPError, ValueError, KeyError):
            label = None
        if label:
            action.state.topic = label
            action.intent = "clause"
            return {"action": action, "engine": "model"}
    return {"action": action, "engine": "graph"}


def resolve(s: Session):
    action = s["action"].model_copy(deep=True)
    items = shortlist(action.state)
    if items:
        if action.index is not None:
            if not 1 <= action.index <= len(items):
                return {"items": items, "answer": f"当前清单只有 {len(items)} 款，请按清单序号选择。"}
            action.state.selected = items[action.index - 1]["id"]
        elif action.state.selected not in {p["id"] for p in items}:
            if action.intent == "clause":
                return {"items": items, "answer": "请先从当前清单中选一款机型。"}
            action.state.selected = items[0]["id"]
        return {"action": action, "items": items}
    action.state.selected = ""
    return {"items": [], "answer": "没有同时满足条件的在售机型，请放宽预算或宽度。", "action": action}


def retrieve(s: Session):
    state = s["action"].state
    product = INDEX[state.selected]
    topic = state.topic
    if not topic:
        return {"answer": "请选择安装、退换、配送或保修。"}
    return {"answer": f'{product["name"]} 的{TOPICS[topic]}如下。{product["manual"][topic]}',
            "source": f'{state.selected} · 服务手册 / {TOPICS[topic]}'}


def suggest(s: Session):
    intent = s["action"].intent
    items = s["items"]
    if intent == "compare":
        return {"answer": "；".join(f'{p["name"]} {p["size"]}，¥{p["price"]:,}，' +
                ("免标准安装费" if p["free"] else "标准安装另收 80 元") for p in items) + "。"}
    if intent == "detail":
        p = INDEX[s["action"].state.selected]
        return {"answer": f'{p["name"]} 售价 ¥{p["price"]:,}，宽 {p["width"]} cm，{p["feature"]}。'}
    preferred = next((p for p in items if p["free"]), None)
    answer = f'找到 {len(items)} 款，按价格从低到高排列。{items[0]["name"]} 价格最低，¥{items[0]["price"]:,}。'
    if preferred:
        answer += f'如果想省下标准安装费，可选 {preferred["name"]}。'
    return {"answer": answer}


def respond(s: Session):
    replies = {"social": "你好，请告诉我想买什么家电、预算和空间限制。",
               "handoff": "请通过商家订单页联系人工客服，可导出当前清单附上机型。",
               "unknown": "请补充商品品类或具体条件。可以问「第二款包安装吗？」"}
    return {"answer": replies[s["action"].intent]}


def workflow():
    graph = StateGraph(Session)
    for fn in (route, resolve, retrieve, suggest, respond):
        graph.add_node(fn.__name__, fn)
    graph.add_edge(START, "route")
    graph.add_conditional_edges("route", lambda s: "respond" if s["action"].intent in
                                ("social", "unknown", "handoff") else "resolve")
    graph.add_conditional_edges("resolve", lambda s: END if s.get("answer") else
                                "retrieve" if s["action"].intent == "clause" else "suggest")
    for name in ("suggest", "respond", "retrieve"):
        graph.add_edge(name, END)
    return graph.compile()


graph = workflow()
app = FastAPI(title="选品台 · 导购服务")
engine = create_engine(os.getenv("GUIDE_DB", "sqlite:///guide.sqlite3"))
with engine.begin() as conn:
    conn.execute(text("CREATE TABLE IF NOT EXISTS choices (owner TEXT PRIMARY KEY, ids TEXT NOT NULL)"))


@app.get("/api/health")
def health():
    return {"status": "ok", "products": len(PRODUCTS)}


@app.post("/api/consult")
async def consult(turn: Turn):
    async def events():
        data = {}
        async for step in graph.astream({"turn": turn}, stream_mode="updates"):
            for node, update in step.items():
                data.update(update)
                yield f"event: step\ndata: {node}\n\n"
        state = data["action"].state
        if "items" not in data or (data["items"] and "answer" in data and
                data["action"].index is not None and not 1 <= data["action"].index <= len(data["items"])):
            state = turn.state
        result = {"state": state.model_dump(exclude_none=True),
                  "ids": [p["id"] for p in shortlist(state)], "answer": data["answer"],
                  "engine": data["engine"], "source": data.get("source")}
        yield "event: result\ndata: " + json.dumps(result, ensure_ascii=False) + "\n\n"
    return StreamingResponse(events(), media_type="text/event-stream", headers={"Cache-Control": "no-store"})


def owner(request: Request, response: Response):
    token = request.cookies.get("plan_key") or secrets.token_urlsafe(32)
    response.set_cookie("plan_key", token, httponly=True, samesite="strict", max_age=2592000,
                        secure=request.url.scheme == "https")
    response.headers["Cache-Control"] = "no-store"
    return hashlib.sha256(token.encode()).hexdigest()


@app.get("/api/plan")
def get_plan(request: Request, response: Response):
    with engine.connect() as conn:
        ids = conn.scalar(text("SELECT ids FROM choices WHERE owner=:owner"),
                          {"owner": owner(request, response)})
    return {"ids": json.loads(ids) if ids else None}


@app.put("/api/plan")
def put_plan(ids: list[str], request: Request, response: Response):
    if len(ids) != len(set(ids)) or not set(ids) <= INDEX.keys():
        from fastapi import HTTPException
        raise HTTPException(422, "无效或重复的商品")
    with engine.begin() as conn:
        conn.execute(text("INSERT INTO choices(owner,ids) VALUES(:owner,:ids) "
                          "ON CONFLICT(owner) DO UPDATE SET ids=excluded.ids"),
                     {"owner": owner(request, response), "ids": json.dumps(ids)})
    return {"ids": ids, "total": sum(INDEX[k]["price"] for k in ids)}


if (ROOT / "frontend/dist").exists():
    app.mount("/", StaticFiles(directory=ROOT / "frontend/dist", html=True))
