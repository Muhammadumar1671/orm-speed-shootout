"""FastAPI + async SQLAlchemy 2.0 service. Implements bench/CONTRACT.md."""
import os

from datetime import datetime
from decimal import Decimal

from fastapi import FastAPI, HTTPException, Query
from sqlalchemy import BigInteger, ForeignKey, Integer, Numeric, String, func, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.orm import (
    DeclarativeBase,
    Mapped,
    mapped_column,
    relationship,
    selectinload,
)

# --- DB setup ---------------------------------------------------------------
# SQLAlchemy async needs the psycopg (v3) driver prefix.
RAW_URL = os.environ.get("DATABASE_URL", "postgresql://umar@localhost:5432/orm_bench")
ASYNC_URL = RAW_URL.replace("postgresql://", "postgresql+psycopg://", 1)
POOL_SIZE = int(os.environ.get("POOL_SIZE", "20"))

engine = create_async_engine(
    ASYNC_URL,
    pool_size=POOL_SIZE,
    max_overflow=0,
    pool_pre_ping=False,
)
Session = async_sessionmaker(engine, expire_on_commit=False)


class Base(DeclarativeBase):
    pass


class User(Base):
    __tablename__ = "users"
    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    email: Mapped[str] = mapped_column(String)
    full_name: Mapped[str] = mapped_column(String)
    country: Mapped[str] = mapped_column(String)


class Product(Base):
    __tablename__ = "products"
    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    name: Mapped[str] = mapped_column(String)


class Order(Base):
    __tablename__ = "orders"
    id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    user_id: Mapped[int] = mapped_column(Integer, ForeignKey("users.id"))
    status: Mapped[str] = mapped_column(String)
    total_amount: Mapped[Decimal] = mapped_column(Numeric(12, 2))
    created_at: Mapped[datetime] = mapped_column()
    user: Mapped[User] = relationship(lazy="raise")
    items: Mapped[list["OrderItem"]] = relationship(lazy="raise")


class OrderItem(Base):
    __tablename__ = "order_items"
    id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    order_id: Mapped[int] = mapped_column(BigInteger, ForeignKey("orders.id"))
    product_id: Mapped[int] = mapped_column(Integer, ForeignKey("products.id"))
    quantity: Mapped[int] = mapped_column(Integer)
    unit_price: Mapped[Decimal] = mapped_column(Numeric(10, 2))
    product: Mapped[Product] = relationship(lazy="raise")


app = FastAPI(title="orm-bench-fastapi")


@app.get("/health")
async def health():
    return {"status": "ok"}


@app.get("/orders/{order_id}")
async def get_order(order_id: int):
    async with Session() as session:
        stmt = (
            select(Order)
            .where(Order.id == order_id)
            .options(
                selectinload(Order.user),
                selectinload(Order.items).selectinload(OrderItem.product),
            )
        )
        order = (await session.execute(stmt)).scalar_one_or_none()
        if order is None:
            raise HTTPException(status_code=404, detail="order not found")
        return {
            "id": order.id,
            "status": order.status,
            "total_amount": str(order.total_amount),
            "created_at": order.created_at.isoformat(),
            "user": {
                "id": order.user.id,
                "email": order.user.email,
                "full_name": order.user.full_name,
                "country": order.user.country,
            },
            "items": [
                {
                    "id": it.id,
                    "product_id": it.product_id,
                    "product_name": it.product.name,
                    "quantity": it.quantity,
                    "unit_price": str(it.unit_price),
                }
                for it in order.items
            ],
        }


@app.get("/orders")
async def list_orders(
    status: str | None = None,
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
):
    item_count = (
        select(func.count())
        .select_from(OrderItem)
        .where(OrderItem.order_id == Order.id)
        .scalar_subquery()
    )
    stmt = (
        select(Order, User.email, item_count.label("item_count"))
        .join(User, User.id == Order.user_id)
    )
    if status is not None:
        stmt = stmt.where(Order.status == status)
    stmt = stmt.order_by(Order.created_at.desc()).limit(limit).offset(offset)

    async with Session() as session:
        rows = (await session.execute(stmt)).all()

    orders = [
        {
            "id": o.id,
            "status": o.status,
            "total_amount": str(o.total_amount),
            "created_at": o.created_at.isoformat(),
            "user_email": email,
            "item_count": item_count_val,
        }
        for (o, email, item_count_val) in rows
    ]
    return {"limit": limit, "offset": offset, "count": len(orders), "orders": orders}


@app.get("/stats/top-products")
async def top_products(limit: int = Query(10, ge=1, le=100)):
    revenue = func.sum(OrderItem.quantity * OrderItem.unit_price)
    # step 1: aggregate by product_id only (fast parallel hash aggregate)
    agg_stmt = (
        select(
            OrderItem.product_id,
            func.sum(OrderItem.quantity).label("total_quantity"),
            revenue.label("total_revenue"),
            func.count().label("line_item_count"),
        )
        .group_by(OrderItem.product_id)
        .order_by(revenue.desc())
        .limit(limit)
    )
    async with Session() as session:
        agg = (await session.execute(agg_stmt)).all()
        ids = [r.product_id for r in agg]
        # step 2: look up names for just the top N
        names_rows = (
            await session.execute(select(Product.id, Product.name).where(Product.id.in_(ids)))
        ).all()
    names = {pid: name for (pid, name) in names_rows}

    return {
        "top_products": [
            {
                "product_id": pid,
                "product_name": names.get(pid),
                "total_quantity": int(total_quantity),
                "total_revenue": str(Decimal(total_revenue).quantize(Decimal("0.01"))),
                "line_item_count": int(line_item_count),
            }
            for (pid, total_quantity, total_revenue, line_item_count) in agg
        ]
    }
