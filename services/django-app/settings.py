"""Minimal Django settings for the ORM benchmark service."""
import os
from urllib.parse import urlparse

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
SECRET_KEY = "benchmark-not-secret"
DEBUG = False
ALLOWED_HOSTS = ["*"]

INSTALLED_APPS = ["api"]
MIDDLEWARE = []
ROOT_URLCONF = "urls"
WSGI_APPLICATION = "wsgi.application"
USE_TZ = True
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# --- parse DATABASE_URL -> Django DATABASES -------------------------------
_url = urlparse(os.environ.get("DATABASE_URL", "postgresql://umar@localhost:5432/orm_bench"))
_pool_size = int(os.environ.get("POOL_SIZE", "20"))

DATABASES = {
    "default": {
        "ENGINE": "django.db.backends.postgresql",
        "NAME": _url.path.lstrip("/"),
        "USER": _url.username or "",
        "PASSWORD": _url.password or "",
        "HOST": _url.hostname or "localhost",
        "PORT": str(_url.port or 5432),
        # psycopg3 built-in connection pool (Django 5.1+), sized like the others.
        "OPTIONS": {"pool": {"min_size": 2, "max_size": _pool_size}},
    }
}
