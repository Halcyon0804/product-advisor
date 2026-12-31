from decimal import Decimal

from langchain.tools import tool
from fastapi.encoders import jsonable_encoder

from app.infra.database import AsyncSessionFactory
from app.modules.product.models import Product
from app.modules.product.service import ProductService
from app.rag.models import ParentChunk


@tool
async def query_candidate_products(
    categories: list[str],
    price_min: Decimal | None = None,
    limit_per_category: int = 5
):
    """
    根据商品类别和价格条件查询可用于推荐的候选商品。当用户咨询具体商品或需要商品推荐时使用。

    Args:
        categories: 产品分类列表，可选值为 ac、fridge、tv、washer。
        price_min: 最低价格上限，可选参数，只返回最低价格不超过该值的产品。
        limit_per_category: 每个商品类别最多返回的产品数量，可选参数，默认5。
    """

    async with AsyncSessionFactory() as session:
        # 1.初始化Service
        service = ProductService(session)
        # 2.调用Service，得到候选产品
        products: list[Product] = await service.list_candidates(
            categories,
            price_min,
            limit_per_category
        )
        # 3.返回给AI，最好把Product处理成json返回，json就是字符串
        return jsonable_encoder(products)

@tool
async def retrieve_product_clause(
    query: str,
    k: int,
    product_id: int
):
    """查询指定商品的条款内容。

    Args:
        query: 需要从售后条款中查询的问题。
        k: 返回的文档的数量
        product_id: 商品ID。
    """

    # 1.导入Retriever
    from app.rag import retriever

    # 2.检索
    chunks: list[ParentChunk] = await retriever.retrieve(query, k, product_id)

    # 3.把查询到的ParentChunk变成字符串
    results = [
        f"section_path: {chunk.section_path}\n content:{chunk.content}"
        for chunk in chunks
    ]

    return results