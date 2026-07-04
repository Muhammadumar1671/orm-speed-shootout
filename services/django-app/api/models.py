"""Unmanaged models mapped onto the tables created by db/schema.sql."""
from django.db import models


class User(models.Model):
    email = models.TextField()
    full_name = models.TextField()
    country = models.CharField(max_length=2)
    created_at = models.DateTimeField()

    class Meta:
        managed = False
        db_table = "users"


class Product(models.Model):
    category_id = models.IntegerField()
    name = models.TextField()
    sku = models.TextField()
    price = models.DecimalField(max_digits=10, decimal_places=2)
    created_at = models.DateTimeField()

    class Meta:
        managed = False
        db_table = "products"


class Order(models.Model):
    id = models.BigAutoField(primary_key=True)
    user = models.ForeignKey(User, on_delete=models.DO_NOTHING, db_column="user_id")
    status = models.TextField()
    total_amount = models.DecimalField(max_digits=12, decimal_places=2)
    created_at = models.DateTimeField()

    class Meta:
        managed = False
        db_table = "orders"


class OrderItem(models.Model):
    id = models.BigAutoField(primary_key=True)
    order = models.ForeignKey(
        Order, on_delete=models.DO_NOTHING, db_column="order_id", related_name="items"
    )
    product = models.ForeignKey(Product, on_delete=models.DO_NOTHING, db_column="product_id")
    quantity = models.IntegerField()
    unit_price = models.DecimalField(max_digits=10, decimal_places=2)

    class Meta:
        managed = False
        db_table = "order_items"
