from conftest import bearer


def test_write_then_read(client, alice, catalog):
    _, tok = alice
    i1, i2 = catalog["items"]
    assert client.put(f"/progress/{i1}", json={"position_s": 120.5}, headers=bearer(tok)).json() == {
        "ok": True, "finished": False}
    rows = client.get("/progress", headers=bearer(tok)).json()
    assert [(r["item_id"], r["position_s"]) for r in rows] == [(i1, 120.5)]
    cont = client.get("/progress/continue", headers=bearer(tok)).json()
    assert cont[0]["item_id"] == i1 and cont[0]["up_next"] is False


def test_finish_offers_next(client, alice, catalog):
    _, tok = alice
    i1, i2 = catalog["items"]
    r = client.put(f"/progress/{i1}", json={"position_s": 3595}, headers=bearer(tok)).json()
    assert r["finished"] is True
    cont = client.get("/progress/continue", headers=bearer(tok)).json()
    assert cont[0]["item_id"] == i2 and cont[0]["up_next"] is True


def test_stale_writer_is_ignored_unless_rewind(client, alice, catalog):
    _, tok = alice
    i1 = catalog["items"][0]
    client.put(f"/progress/{i1}", json={"position_s": 1000}, headers=bearer(tok))
    assert client.put(f"/progress/{i1}", json={"position_s": 10}, headers=bearer(tok)).json()["kept"] == 1000
    client.put(f"/progress/{i1}", json={"position_s": 10, "rewind": True}, headers=bearer(tok))
    assert client.get("/progress", headers=bearer(tok)).json()[0]["position_s"] == 10


def test_clear_and_validation(client, alice, catalog):
    _, tok = alice
    i1 = catalog["items"][0]
    client.put(f"/progress/{i1}", json={"position_s": 5}, headers=bearer(tok))
    assert client.delete(f"/progress/{i1}", headers=bearer(tok)).status_code == 200
    assert client.get("/progress", headers=bearer(tok)).json() == []
    assert client.put(f"/progress/{i1}", json={"position_s": -1}, headers=bearer(tok)).status_code == 422
    assert client.put("/progress/999", json={"position_s": 1}, headers=bearer(tok)).status_code == 404
