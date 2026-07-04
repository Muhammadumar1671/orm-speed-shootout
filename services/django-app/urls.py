from django.urls import path

from api import async_views, fast_views, views

urlpatterns = [
    path("health", views.health),
    path("orders/<int:order_id>", views.get_order),
    path("orders", views.list_orders),
    path("stats/top-products", views.top_products),
    # optimized ORM variant (.values() + orjson), same contract
    path("fast/orders/<int:order_id>", fast_views.get_order),
    path("fast/orders", fast_views.list_orders),
    # async ORM variant (async def + aget/async for), same contract
    path("async/orders/<int:order_id>", async_views.get_order),
    path("async/orders", async_views.list_orders),
    path("async/stats/top-products", async_views.top_products),
]
