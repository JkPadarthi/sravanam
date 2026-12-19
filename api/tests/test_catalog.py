def test_series_list_and_detail(client, catalog):
    r = client.get("/catalog/series")
    assert r.status_code == 200
    [s] = r.json()
    assert s["id"] == catalog["series"] and s["item_count"] == 2 and s["book_count"] == 1
    d = client.get(f"/catalog/series/{catalog['series']}").json()
    assert [i["id"] for i in d["items"]] == catalog["items"]
    assert d["books"][0]["title"] == "Bala Kanda"


def test_books_and_items(client, catalog):
    assert client.get("/catalog/books").json()[0]["item_count"] == 2
    b = client.get(f"/catalog/books/{catalog['book']}").json()
    assert len(b["items"]) == 2
    it = client.get(f"/catalog/items/{catalog['items'][0]}").json()
    assert it["book_title"] == "Bala Kanda"
    assert "file_path" not in it  # the on-disk path never leaves the server


def test_catalog_404s(client, catalog):
    assert client.get("/catalog/series/999").status_code == 404
    assert client.get("/catalog/books/999").status_code == 404
    assert client.get("/catalog/items/999").status_code == 404
    assert client.get(f"/catalog/series/{catalog['series']}/cover").status_code == 404
    assert client.get(f"/catalog/books/{catalog['book']}/cover").status_code == 404
