import os

os.environ["DATABASE_URL"] = "sqlite:///./test_users.db"
os.environ["JWT_SECRET"] = "test-secret-key-that-is-at-least-32-bytes"

import pytest
from fastapi.testclient import TestClient

from main import app
from database import Base, engine

client = TestClient(app)
USER = {"email": "test@example.com", "password": "password123"}


@pytest.fixture(autouse=True)
def fresh_db():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    yield


def test_health():
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json()["service"] == "users-service"


def test_register_returns_201_without_password():
    r = client.post("/register", json=USER)
    assert r.status_code == 201
    body = r.json()
    assert body["email"] == USER["email"]
    assert "password" not in body and "hashed_password" not in body


def test_duplicate_email_is_rejected():
    client.post("/register", json=USER)
    r = client.post("/register", json=USER)
    assert r.status_code == 409


def test_short_password_is_rejected():
    r = client.post("/register", json={"email": "a@b.com", "password": "abc"})
    assert r.status_code == 422


def test_login_returns_token():
    client.post("/register", json=USER)
    r = client.post("/login", json=USER)
    assert r.status_code == 200
    assert r.json()["access_token"]


def test_wrong_password_is_rejected():
    client.post("/register", json=USER)
    r = client.post("/login", json={"email": USER["email"], "password": "wrongpass"})
    assert r.status_code == 401
