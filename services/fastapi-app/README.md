# FastAPI service — async SQLAlchemy 2.0

```bash
cd services/fastapi-app
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt

export DATABASE_URL="postgresql://umar@localhost:5432/orm_bench"
export POOL_SIZE=20

# Dev (single worker):
uvicorn main:app --port 8002

# Benchmark config (multiple workers to use all cores, like the others):
uvicorn main:app --port 8002 --workers 8 --no-access-log
```

- ORM: SQLAlchemy 2.0 async, `selectinload` eager loading for the nested `/orders/:id`.
- Driver: psycopg 3 (async). Pool size = `POOL_SIZE` (default 20), `max_overflow=0`.
- Money fields serialized as strings per the contract.
