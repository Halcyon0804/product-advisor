from decimal import Decimal
from pydantic import field_validator, BaseModel


class ProductResponse(BaseModel):
    """商品响应结果"""

    id: int
    name: str
    clause_name: str
    category: str
    brand: str
    image_url: str
    description: str
    min_price: Decimal | None
    max_price: Decimal | None
    target_group: str | None
    highlights: list[str]
    status: str

    @field_validator("highlights", mode="before")
    @classmethod
    def normalize_highlights(cls, value: list[str] | None) -> list[str]:
        return value or []