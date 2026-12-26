"""Static file serving with precompressed variants.

``index.wasm`` of the Godot export is about 37 MB. Compressing that per request
is out of the question, so ``scripts/godot-web-export.sh`` puts ``.br`` and
``.gz`` files next to the originals (and removes stale ones). We pick one by
``Accept-Encoding``.
"""

import mimetypes
from typing import Final

from fastapi.staticfiles import StaticFiles
from starlette.datastructures import Headers
from starlette.exceptions import HTTPException
from starlette.responses import Response
from starlette.staticfiles import NotModifiedResponse
from starlette.types import Scope

_ENCODINGS: Final[tuple[tuple[str, str], ...]] = (("br", ".br"), ("gzip", ".gz"))

# File names carry no content hash, so a fixed lifetime could mix an old engine
# with a new game after a deploy. "no-cache" stores the file for good but asks
# for a (tiny) 304 before every reuse.
REVALIDATE: Final[dict[str, str]] = {"Cache-Control": "no-cache"}

# Godot's threaded web export needs SharedArrayBuffer, which browsers only
# grant to cross-origin isolated pages. Must stay limited to /godot/: it would
# block the CDN imports of the map editor.
CROSS_ORIGIN_ISOLATION: Final[dict[str, str]] = {
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Embedder-Policy": "require-corp",
}

mimetypes.add_type("application/wasm", ".wasm")
mimetypes.add_type("application/octet-stream", ".pck")
mimetypes.add_type("text/javascript", ".js")


class PrecompressedStaticFiles(StaticFiles):
    def __init__(self, *, headers: dict[str, str] | None = None, **kwargs) -> None:
        super().__init__(**kwargs)
        self._extra_headers = headers or {}

    async def get_response(self, path: str, scope: Scope) -> Response:
        response = await self._best_variant(path, scope)
        response.headers.update(self._extra_headers)
        response.headers["Vary"] = "Accept-Encoding"
        return response

    async def _best_variant(self, path: str, scope: Scope) -> Response:
        name = "index.html" if self.html and path in ("", ".") else path
        accepted = _accepted_encodings(Headers(scope=scope).get("accept-encoding", ""))
        for encoding, suffix in _ENCODINGS:
            if encoding not in accepted or name.endswith(suffix):
                continue
            try:
                response = await super().get_response(name + suffix, scope)
            except HTTPException:
                continue
            if response.status_code == 404:
                continue
            response.headers["Content-Encoding"] = encoding
            if not isinstance(response, NotModifiedResponse):
                media_type = mimetypes.guess_type(name)[0] or "application/octet-stream"
                if media_type.startswith("text/"):
                    media_type += "; charset=utf-8"
                response.headers["Content-Type"] = media_type
            return response
        return await super().get_response(path, scope)


def _accepted_encodings(header: str) -> set[str]:
    out = set()
    for part in header.lower().split(","):
        name, _, params = part.strip().partition(";")
        quality = params.replace(" ", "").removeprefix("q=")
        if name and quality not in ("0", "0.0", "0.00", "0.000"):
            out.add(name.strip())
    return out
