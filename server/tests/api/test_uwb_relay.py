"""WebSocket discovery-token upload and view relay for Incognito pulse only."""

from uuid import UUID

from fastapi.testclient import TestClient

from tests.api.test_pulse_tag import (
    _hdr,
    _put,
    _start_classic_hunt,
    _start_incognito_hunt,
)
from tests.engine.helpers import meters


def _hello(ws, token: str) -> None:
    ws.send_json({"type": "hello", "data": {"token": token}})
    assert ws.receive_json()["type"] == "welcome"
    assert ws.receive_json()["type"] == "view"


def test_incognito_uwb_token_relay_in_view_not_classic(client: TestClient) -> None:
    gid, seeker, _code, hider, ids = _start_incognito_hunt(client)
    game = client.app.state.manager.get(UUID(gid))
    assert game is not None
    _put(game, ids["Seeker"], meters(100, 100))
    _put(game, ids["Hider"], meters(100, 110))
    seeker_token = "S" * 20
    hider_token = "H" * 20
    with (
        client.websocket_connect(f"/v1/games/{gid}/ws") as seeker_ws,
        client.websocket_connect(f"/v1/games/{gid}/ws") as hider_ws,
    ):
        _hello(seeker_ws, seeker["access_token"])
        _hello(hider_ws, hider["access_token"])
        seeker_ws.send_json({"type": "uwb_token", "data": {"token": seeker_token}})
        hider_ws.send_json({"type": "uwb_token", "data": {"token": hider_token}})
    client.app.state.manager.tick_all()
    seeker_view = client.get(f"/v1/games/{gid}", headers=_hdr(seeker["access_token"])).json()
    peers = seeker_view["uwb_peers"]
    assert peers[0]["player_id"] == ids["Hider"]
    assert peers[0]["token"] == hider_token
    assert "lat" not in peers[0]

    classic_gid, classic_seeker, _classic_ids = _start_classic_hunt(client)
    with client.websocket_connect(f"/v1/games/{classic_gid}/ws") as classic_ws:
        _hello(classic_ws, classic_seeker["access_token"])
        classic_ws.send_json({"type": "uwb_token", "data": {"token": "C" * 20}})
        view = client.get(f"/v1/games/{classic_gid}", headers=_hdr(classic_seeker["access_token"]))
        assert "uwb_peers" not in view.json()