"""Precompressed delivery of the Godot export."""

import gzip

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.static_files import CROSS_ORIGIN_ISOLATION, REVALIDATE, PrecompressedStaticFiles

WASM = b"\x00asm" + b"lava" * 1000


@pytest.fixture
def client(tmp_path):
    (tmp_path / "index.html").write_text("<html>Käse</html>", encoding="utf-8")
    (tmp_path / "index.wasm").write_bytes(WASM)
    (tmp_path / "index.wasm.gz").write_bytes(gzip.compress(WASM))
    (tmp_path / "index.wasm.br").write_bytes(b"pretend-brotli")
    (tmp_path / "index.js").write_text("1")
    (tmp_path / "index.js.gz").write_bytes(gzip.compress(b"1"))
    app = FastAPI()
    app.mount(
        "/godot",
        PrecompressedStaticFiles(
            directory=tmp_path, html=True, headers=REVALIDATE | CROSS_ORIGIN_ISOLATION
        ),
    )
    return TestClient(app)


def _raw(client, path, encoding, **headers):
    with client.stream("GET", path, headers={"Accept-Encoding": encoding, **headers}) as r:
        return r, b"".join(r.iter_raw())


@pytest.mark.parametrize(
    ("accept", "encoding", "body"),
    [
        ("gzip, deflate, br", "br", b"pretend-brotli"),
        ("gzip;q=1.0, br;q=0", "gzip", gzip.compress(WASM)),
        ("identity", None, WASM),
    ],
)
def test_picks_the_best_accepted_variant(client, accept, encoding, body):
    r, raw = _raw(client, "/godot/index.wasm", accept)
    assert r.status_code == 200
    assert r.headers.get("content-encoding") == encoding
    assert r.headers["content-type"] == "application/wasm"
    assert r.headers["content-length"] == str(len(raw))
    assert (raw[10:] if encoding == "gzip" else raw) == (body[10:] if encoding == "gzip" else body)


def test_falls_back_to_gzip_when_brotli_file_is_missing(client):
    r, raw = _raw(client, "/godot/index.js", "br, gzip")
    assert r.headers["content-encoding"] == "gzip"
    assert r.headers["content-type"].startswith("text/javascript")
    assert gzip.decompress(raw) == b"1"


def test_caching_and_isolation_headers_also_on_304(client):
    first, _ = _raw(client, "/godot/index.wasm", "br")
    again, body = _raw(
        client, "/godot/index.wasm", "br", **{"If-None-Match": first.headers["etag"]}
    )
    assert (again.status_code, body) == (304, b"")
    for r in (first, again):
        assert r.headers["cache-control"] == "no-cache"
        assert r.headers["vary"] == "Accept-Encoding"
        assert r.headers["cross-origin-opener-policy"] == "same-origin"
        assert r.headers["cross-origin-embedder-policy"] == "require-corp"


def test_variants_have_different_etags(client):
    etags = {_raw(client, "/godot/index.wasm", e)[0].headers["etag"] for e in ("br", "gzip", "")}
    assert len(etags) == 3


def test_directory_serves_index_and_keeps_the_query_on_redirect(client):
    r = client.get("/godot/?room=ABCD")
    assert "Käse" in r.text
    r = client.get("/godot?room=ABCD", follow_redirects=False)
    assert r.status_code in (301, 307, 308)
    assert r.headers["location"].endswith("/godot/?room=ABCD")


def test_missing_and_traversal_are_404(client):
    assert client.get("/godot/nope.wasm").status_code == 404
    assert client.get("/godot/..%2f..%2fetc/passwd").status_code == 404
