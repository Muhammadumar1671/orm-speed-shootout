"""Async Django views using the async ORM (aget / async for / async comprehensions).

Exposed under /async/* so it can be compared against the sync views (api/views.py)
on the same ASGI server (uvicorn). NOTE: as of Django 6.0 there is no native async
DB driver — these async ORM calls still run the query in a thread pool, so this tests
whether that helps an ORM-bound endpoint.
"""
from django.db.models import Count, F, OuterRef, Subquery, Sum
from django.http import JsonResponse

from api.models import Order, OrderItem, Product


async def health(request):
    return JsonResponse({"status": "ok"})


async def get_order(request, order_id):
    try:
        order = await Order.objects.select_related("user").aget(pk=order_id)
    except Order.DoesNotExist:
        return JsonResponse({"detail": "order not found"}, status=404)

    items = [
        it
        async for it in OrderItem.objects.filter(order_id=order_id).select_related("product")
    ]
    return JsonResponse(
        {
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
                for it in items
            ],
        }
    )


async def list_orders(request):
    status = request.GET.get("status")
    limit = min(int(request.GET.get("limit", 50)), 200)
    offset = int(request.GET.get("offset", 0))

    item_count_sq = (
        OrderItem.objects.filter(order=OuterRef("pk"))
        .order_by()
        .values("order")
        .annotate(c=Count("*"))
        .values("c")
    )
    qs = Order.objects.select_related("user").annotate(item_count=Subquery(item_count_sq))
    if status:
        qs = qs.filter(status=status)
    qs = qs.order_by("-created_at")[offset : offset + limit]

    orders = [
        {
            "id": o.id,
            "status": o.status,
            "total_amount": str(o.total_amount),
            "created_at": o.created_at.isoformat(),
            "user_email": o.user.email,
            "item_count": o.item_count,
        }
        async for o in qs
    ]
    return JsonResponse(
        {"limit": limit, "offset": offset, "count": len(orders), "orders": orders}
    )


async def top_products(request):
    limit = min(int(request.GET.get("limit", 10)), 100)
    rows = [
        r
        async for r in OrderItem.objects.values("product_id")
        .annotate(
            total_quantity=Sum("quantity"),
            total_revenue=Sum(F("quantity") * F("unit_price")),
            line_item_count=Count("*"),
        )
        .order_by("-total_revenue")[:limit]
    ]
    ids = [r["product_id"] for r in rows]
    names = {
        p["id"]: p["name"]
        async for p in Product.objects.filter(id__in=ids).values("id", "name")
    }
    return JsonResponse(
        {
            "top_products": [
                {
                    "product_id": r["product_id"],
                    "product_name": names.get(r["product_id"]),
                    "total_quantity": int(r["total_quantity"]),
                    "total_revenue": str(r["total_revenue"]),
                    "line_item_count": int(r["line_item_count"]),
                }
                for r in rows
            ]
        }
    )
