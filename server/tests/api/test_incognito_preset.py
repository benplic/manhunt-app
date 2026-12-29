from uuid import uuid4

from fastapi.testclient import TestClient

from app.engine.arena import arena_to_dict
from tests.engine.helpers import square


def _auth(client: TestClient, name: str = "Casey") -> dict:
    return client.post(
        "/v1/auth/dev",
        json={"display_name": name, "installation_id": str(uuid4()), "age": 18},
    ).json()


def test_list_presets_includes_incognito(client: TestClient) -> None:
    body = client.get("/v1/presets").json()
    ids = {p["id"] for p in body}
    assert ids >= {"classic", "incognito"}
    incognito = next(p for p in body if p["id"] == "incognito")
    assert "crowded" in incognito["blurb"].lower()
    assert incognito["modules"]["tag_policy"]["method"] == "uwb_pulse"
    assert incognito["modules"]["map_mode"]["mode"] == "periodic"
    assert incognito["modules"]["reveal_fuzzy"]["location_mode"] == "fuzzy"


def test_create_incognito_game(client: TestClient) -> None:
    token = _auth(client)["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    arena = client.post(
        "/v1/arenas",
        headers=headers,
        json=arena_to_dict(square()),
    ).json()
    game = client.post(
        "/v1/games",
        headers=headers,
        json={"arena_id": arena["id"], "preset_id": "incognito", "overrides": {}},
    )
    assert game.status_code == 200
    assert game.json()["tag_method"] == "uwb_pulse"