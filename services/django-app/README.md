# Django service — Django ORM

```bash
cd services/django-app
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt

export DATABASE_URL="postgresql://umar@localhost:5432/orm_bench"
export POOL_SIZE=20

# Dev:
python manage.py runserver 8001

# Benchmark config (Gunicorn, sync workers = cores; Django is WSGI/sync):
gunicorn wsgi:application --bind 127.0.0.1:8001 --workers 8 --log-level warning
```

- ORM: Django ORM, `select_related` + `prefetch_related` for the nested `/orders/:id`,
  correlated `Subquery` for `item_count`, `Sum/Count` aggregation for top-products.
- Models are `managed = False` — they map onto tables created by `db/load.sh`, so no
  migrations are needed.
- Driver: psycopg 3 with its built-in connection pool (`max_size = POOL_SIZE`).
- Django is synchronous (WSGI): concurrency comes from the number of Gunicorn workers.
