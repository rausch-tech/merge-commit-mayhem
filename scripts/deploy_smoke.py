"""Smoke test for a running server or container.

Usage:
    uv run --frozen --no-dev python scripts/deploy_smoke.py [BASE_URL] [--no-godot]

Checks health, pages, assets, the Godot web export (isolation headers,
precompressed wasm) and a websocket join. Exits 1 if any check fails.
Runs against http://127.0.0.1:8000 by default. Uses one room, which is
left again right away.
"""

from __future__ import annotations

import argparse
import asyncio
import gzip
import json
import secrets
import string
import sys
import urllib.request
from collections.abc import Callable
from email.message import Message

import websockets

WASM_MAGIC = b"\0asm"
ASSET_3D = "character/kenney_mini/character-female-a.glb"


def fetch(url: str, encoding: str = "identity") -> tuple[Message, bytes]:
    """GET without automatic decompression; raises on any non-2xx status."""
    request = urllib.request.Request(url, headers={"Accept-Encoding": encoding})
    with urllib.request.urlopen(request, timeout=30) as response:
        return response.headers, response.read()


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def check_health(base: str) -> str:
    data = json.loads(fetch(f"{base}/healthz")[1])
    expect(data.get("status") == "ok", f"unexpected body {data}")
    return f"rooms={data.get('rooms')}"


def check_pages(base: str) -> str:
    for path in ("/", "/play", "/editor", "/spielprinzip"):
        headers, body = fetch(base + path)
        expect(headers.get_content_type() == "text/html", f"{path} is not html")
        expect(len(body) > 500, f"{path} is suspiciously small")
    return "4 pages"


def check_assets(base: str) -> str:
    maps = json.loads(fetch(f"{base}/api/maps")[1])["maps"]
    expect(len(maps) > 0, "no maps")
    kinds = json.loads(fetch(f"{base}/api/kinds")[1])
    expect(len(kinds) > 1, "no kinds")
    fetch(f"{base}/static/main.js")
    fetch(f"{base}/images/cover.png")
    fetch(f"{base}/sounds/CREDITS.md")
    fetch(f"{base}/assets/3d/{ASSET_3D}")
    return f"{len(maps)} maps"


def check_godot_page(base: str) -> str:
    headers, body = fetch(f"{base}/godot/")
    expect(b"<canvas" in body, "no canvas in /godot/")
    check_isolation(headers)
    fetch(f"{base}/godot/index.pck")
    return "COOP and COEP set"


def check_isolation(headers: Message) -> None:
    expect(headers["Cross-Origin-Opener-Policy"] == "same-origin", "COOP header missing")
    expect(headers["Cross-Origin-Embedder-Policy"] == "require-corp", "COEP header missing")


def check_godot_wasm(base: str) -> str:
    url = f"{base}/godot/index.wasm"
    _, plain = fetch(url)
    expect(plain.startswith(WASM_MAGIC), "identity response is not wasm")
    sizes = [f"plain {len(plain) / 1e6:.1f} MB"]
    for encoding in ("gzip", "br"):
        headers, body = fetch(url, encoding)
        expect(
            headers["Content-Encoding"] == encoding,
            f"asked for {encoding}, got Content-Encoding {headers['Content-Encoding']}",
        )
        expect(headers.get_content_type() == "application/wasm", "wrong content type")
        expect("accept-encoding" in (headers["Vary"] or "").lower(), "Vary header missing")
        check_isolation(headers)
        expect(len(body) < len(plain) / 2, f"{encoding} body is not compressed")
        if encoding == "gzip":
            expect(gzip.decompress(body) == plain, "gzip body differs from the plain file")
        sizes.append(f"{encoding} {len(body) / 1e6:.1f} MB")
    return ", ".join(sizes)


async def join(base: str) -> str:
    code = "".join(secrets.choice(string.ascii_uppercase) for _ in range(4))
    url = "ws" + base.removeprefix("http") + "/ws"
    async with asyncio.timeout(15), websockets.connect(url, max_size=None) as ws:
        payload = {"roomCode": code, "playerName": "Smoke"}
        await ws.send(json.dumps({"type": "join_room", "payload": payload}))
        first = json.loads(await ws.recv())
        expect(first["type"] == "room_joined", f"got {first['type']}: {first.get('payload')}")
        expect(first["payload"]["roomCode"] == code, "wrong room code")
        second = json.loads(await ws.recv())
        expect(second["type"] == "lobby_state", f"got {second['type']} instead of lobby_state")
        await ws.send(json.dumps({"type": "leave_room", "payload": {}}))
    return f"room {code}"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("base", nargs="?", default="http://127.0.0.1:8000")
    parser.add_argument("--no-godot", action="store_true", help="skip the web export checks")
    args = parser.parse_args()
    base = args.base.rstrip("/")

    checks: list[tuple[str, Callable[[], str]]] = [
        ("healthz", lambda: check_health(base)),
        ("pages", lambda: check_pages(base)),
        ("assets and api", lambda: check_assets(base)),
        ("websocket join", lambda: asyncio.run(join(base))),
    ]
    if not args.no_godot:
        checks += [
            ("godot page", lambda: check_godot_page(base)),
            ("godot wasm", lambda: check_godot_wasm(base)),
        ]

    failed = 0
    for name, check in checks:
        try:
            print(f"OK    {name}: {check()}")
        except Exception as exc:
            failed += 1
            print(f"FAIL  {name}: {type(exc).__name__}: {exc}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
