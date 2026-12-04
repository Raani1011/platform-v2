import os

os.environ["DATABASE_URL"] = "sqlite:///./test_notes.db"
os.environ["JWT_SECRET"] = "test-secret-key-that-is-at-least-32-bytes"
os.environ["NOTIFICATIONS_URL"] = "http://127.0.0.1:1"  # nothing listens here, on purpose

from datetime import datetime, timedelta, timezone

import jwt
import pytest
from fastapi.testclient import TestClient

from main import app
from database import Base, engine

client = TestClient(app)


def token_for(user_id: int) -> dict:
    now = datetime.now(timezone.utc)
    token = jwt.encode(
        {"sub": str(user_id), "iat": now, "exp": now + timedelta(minutes=5)},
        "test-secret-key-that-is-at-least-32-bytes",
        algorithm="HS256",
    )
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture(autouse=True)
def fresh_db():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    yield


def test_health():
    assert client.get("/health").status_code == 200


def test_no_token_is_rejected():
    r = client.post("/notes", json={"title": "x"})
    assert r.status_code in (401, 403)


def test_owner_comes_from_token_not_body():
    r = client.post("/notes", json={"title": "Mine", "owner_id": 999}, headers=token_for(1))
    assert r.status_code == 201
    assert r.json()["owner_id"] == 1


def test_other_users_note_is_404():
    note_id = client.post("/notes", json={"title": "Private"}, headers=token_for(1)).json()["id"]
    r = client.get(f"/notes/{note_id}", headers=token_for(2))
    assert r.status_code == 404


def test_partial_update_keeps_content():
    note = client.post("/notes", json={"title": "Old", "content": "keep me"}, headers=token_for(1)).json()
    r = client.put(f"/notes/{note['id']}", json={"title": "New"}, headers=token_for(1))
    assert r.status_code == 200
    assert r.json()["title"] == "New"
    assert r.json()["content"] == "keep me"


def test_delete_then_gone():
    note_id = client.post("/notes", json={"title": "Bye"}, headers=token_for(1)).json()["id"]
    assert client.delete(f"/notes/{note_id}", headers=token_for(1)).status_code == 204
    assert client.get(f"/notes/{note_id}", headers=token_for(1)).status_code == 404


def test_notes_work_even_if_notifications_is_down():
    # NOTIFICATIONS_URL points nowhere, so creating a note must still succeed
    r = client.post("/notes", json={"title": "Resilient"}, headers=token_for(1))
    assert r.status_code == 201
