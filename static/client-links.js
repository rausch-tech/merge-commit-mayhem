// The Godot 3D client only exists when its web export was built into the
// deployment. Links fall back to the light 2D version when it is missing.

let _probe = null;

/** Resolves to true when /godot/ answers. Asked once per page load. */
export function godotAvailable() {
  if (!_probe) {
    _probe = fetch("/godot/", { method: "HEAD" })
      .then((r) => r.ok)
      .catch(() => false);
  }
  return _probe;
}

export function resetProbe() {
  _probe = null;
}

export function inviteUrl(origin, roomCode, has3d) {
  return `${origin}${has3d ? "/godot/" : "/play"}?room=${encodeURIComponent(roomCode)}`;
}

/** Room code from a ?room= parameter, normalised, or "" when unusable. */
export function roomFromSearch(search) {
  const raw = new URLSearchParams(search).get("room") || "";
  const code = raw.trim().toUpperCase();
  return /^[A-Z0-9]{4}$/.test(code) ? code : "";
}
