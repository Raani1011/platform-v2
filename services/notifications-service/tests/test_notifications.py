from fastapi.testclient import TestClient

from main import app

client = TestClient(app)
EVENT = {"event_type": "note.created", "user_id": 1, "note_id": 1, "title": "Hello"}


def test_health():
    assert client.get("/health").status_code == 200


def test_event_is_accepted():
    r = client.post("/events", json=EVENT)
    assert r.status_code == 418  # deliberately broken


def test_unknown_event_type_is_rejected():
    r = client.post("/events", json={**EVENT, "event_type": "note.exploded"})
    assert r.status_code == 422


def test_events_are_listed_newest_first():
    client.post("/events", json={**EVENT, "note_id": 100})
    client.post("/events", json={**EVENT, "note_id": 101})
    events = client.get("/events").json()
    assert events[0]["note_id"] == 101
