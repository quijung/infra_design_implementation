import json
import os
import socket
import time
from contextlib import asynccontextmanager

import psycopg2
from psycopg2 import pool
import redis
from fastapi import FastAPI, HTTPException, Response
from pydantic import BaseModel
from prometheus_fastapi_instrumentator import Instrumentator

DB_HOST = os.getenv("DB_HOST", "unislot-postgres")
DB_PORT = int(os.getenv("DB_PORT", "5432"))
DB_NAME = os.getenv("DB_NAME", "unislot")
DB_USER = os.getenv("DB_USER", "unislot_user")
DB_PASSWORD = os.getenv("DB_PASSWORD", "")

REDIS_HOST = os.getenv("REDIS_HOST", "unislot-redis")
REDIS_PORT = int(os.getenv("REDIS_PORT", "6379"))
USE_CACHE = os.getenv("USE_CACHE", "true").lower() == "true"
HOSTNAME = socket.gethostname()

db_pool = None
redis_client = None


def init_db_and_seed():
    global db_pool
    for attempt in range(15):
        try:
            db_pool = pool.ThreadedConnectionPool(
                minconn=2,
                maxconn=20,
                host=DB_HOST,
                port=DB_PORT,
                dbname=DB_NAME,
                user=DB_USER,
                password=DB_PASSWORD,
            )
            conn = db_pool.getconn()
            try:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        CREATE TABLE IF NOT EXISTS events (
                            id SERIAL PRIMARY KEY,
                            title VARCHAR(100) NOT NULL,
                            total_seats INT NOT NULL,
                            remaining_seats INT NOT NULL
                        );
                        """
                    )
                    cur.execute(
                        """
                        CREATE TABLE IF NOT EXISTS reservations (
                            id SERIAL PRIMARY KEY,
                            event_id INT REFERENCES events(id),
                            student_id VARCHAR(32) NOT NULL,
                            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                        );
                        """
                    )
                    cur.execute("SELECT COUNT(*) FROM events;")
                    if cur.fetchone()[0] == 0:
                        sample_events = [
                            ("2026 가을 대동제 메인 스테이지 예약", 500, 500),
                            ("AI 융합 특강: 대규모 트래픽 인프라 설계", 200, 200),
                            ("동아리 연합 공연 선착순 티켓", 300, 300),
                            ("취업 멘토링 1:1 세션", 100, 100),
                            ("해커톤 참가팀 등록", 150, 150),
                        ]
                        cur.executemany(
                            "INSERT INTO events (title, total_seats, remaining_seats) VALUES (%s, %s, %s);",
                            sample_events,
                        )
                conn.commit()
                return
            finally:
                db_pool.putconn(conn)
        except Exception as exc:
            print(f"[Startup] DB connection attempt {attempt + 1} failed: {exc}")
            time.sleep(2)
    raise RuntimeError("Could not connect to PostgreSQL after retries.")


@asynccontextmanager
async def lifespan(app: FastAPI):
    global redis_client
    init_db_and_seed()
    redis_client = redis.Redis(host=REDIS_HOST, port=REDIS_PORT, decode_responses=True)
    yield
    if db_pool:
        db_pool.closeall()


app = FastAPI(title="UniSlot Reservation API", lifespan=lifespan)
Instrumentator().instrument(app).expose(app)


class ReserveRequest(BaseModel):
    event_id: int = 1
    student_id: str = "test_user"


@app.get("/health")
def health():
    return {"status": "ok", "instance": HOSTNAME, "cache_enabled": USE_CACHE}


@app.get("/events")
def get_events(response: Response):
    response.headers["X-Instance"] = HOSTNAME
    cache_key = "unislot:events:all"

    if USE_CACHE and redis_client is not None:
        try:
            cached = redis_client.get(cache_key)
            if cached:
                response.headers["X-Cache"] = "HIT"
                return json.loads(cached)
        except Exception:
            pass

    conn = db_pool.getconn()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT id, title, total_seats, remaining_seats FROM events ORDER BY id;")
            rows = cur.fetchall()
            data = [
                {
                    "id": r[0],
                    "title": r[1],
                    "total_seats": r[2],
                    "remaining_seats": r[3],
                }
                for r in rows
            ]
    finally:
        db_pool.putconn(conn)

    response.headers["X-Cache"] = "MISS"
    if USE_CACHE and redis_client is not None:
        try:
            redis_client.setex(cache_key, 30, json.dumps(data))
        except Exception:
            pass
    return data


@app.post("/reserve", status_code=201)
def create_reservation(req: ReserveRequest, response: Response):
    response.headers["X-Instance"] = HOSTNAME
    conn = db_pool.getconn()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT id FROM events WHERE id = %s;", (req.event_id,))
            if not cur.fetchone():
                raise HTTPException(status_code=404, detail="Event not found")

            cur.execute(
                "INSERT INTO reservations (event_id, student_id) VALUES (%s, %s) RETURNING id;",
                (req.event_id, req.student_id),
            )
            res_id = cur.fetchone()[0]
            cur.execute(
                "UPDATE events SET remaining_seats = GREATEST(remaining_seats - 1, 0) WHERE id = %s;",
                (req.event_id,),
            )
        conn.commit()
    except HTTPException:
        conn.rollback()
        raise
    except Exception as exc:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(exc))
    finally:
        db_pool.putconn(conn)

    if USE_CACHE and redis_client is not None:
        try:
            redis_client.delete("unislot:events:all")
        except Exception:
            pass

    return {"reservation_id": res_id, "event_id": req.event_id, "instance": HOSTNAME}
