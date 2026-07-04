"""Optimized endpoints — STILL the Django ORM (QuerySet API, no raw SQL).

Two changes vs api/views.py:
  1. `.values()` / `.values_list()` -> plain dicts, skips model-instance hydration.
  2. orjson (Rust) for serialization instead of Django's stdlib json.
Exposed under /fast/* so it can be compared on the same server as the ORM version.
"""
import orjson
from django.db.models import Count, F, OuterRef, Subquery, Sum
from django.http import HttpResponse

from api.models import Order, OrderItem, Product


def _json(data, status=200):
    # default=str turns Decimal -> "1234.56"; orjson serializes datetime natively.
    return HttpResponse(
        orjson.dumps(data, default=str), status=status, content_type="application/json"
    )


def get_order(request, order_id):
    order = (
        Order.objects.filter(pk=order_id)
        .values(
            "id", "status", "total_amount", "created_at",
            "user__id", "user__email", "user__full_name", "user__country",
        )
        .first()
    )
    if order is None:
        return _json({"detail": "order not found"}, status=404)

    items = list(
        OrderItem.objects.filter(order_id=order_id).values(
            "id", "product_id", "product__name", "quantity", "unit_price"
        )
    )
    data = {
        "id": order["id"],
        "status": order["status"],
        "total_amount": order["total_amount"],
        "created_at": order["created_at"],
        "user": {
            "id": order["user__id"],
            "email": order["user__email"],
            "full_name": order["user__full_name"],
            "country": order["user__country"],
        },
        "items": [
            {
                "id": it["id"],
                "product_id": it["product_id"],
                "product_name": it["product__name"],
                "quantity": it["quantity"],
                "unit_price": it["unit_price"],
            }
            for it in items
        ],
    }
    return _json(data)


def list_orders(request):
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
    qs = Order.objects.annotate(item_count=Subquery(item_count_sq))
    if status:
        qs = qs.filter(status=status)
    rows = list(
        qs.order_by("-created_at")
        .values("id", "status", "total_amount", "created_at", "user__email", "item_count")[
            offset : offset + limit
        ]
    )
    orders = [
        {
            "id": r["id"],
            "status": r["status"],
            "total_amount": r["total_amount"],
            "created_at": r["created_at"],
            "user_email": r["user__email"],
            "item_count": r["item_count"],
        }
        for r in rows
    ]
    return _json({"limit": limit, "offset": offset, "count": len(orders), "orders": orders})
