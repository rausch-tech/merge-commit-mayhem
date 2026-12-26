// Turns a refused map save into something a map designer can act on.

const MAX_LISTED = 3;

function validationLine({ loc, msg }) {
  const path = (loc || []).filter((p) => p !== "body").join(".");
  return path ? `${path}: ${msg}` : msg;
}

/** `detail` is a string, or the list of pydantic errors for status 422. */
export function saveErrorText(status, detail) {
  const reason = typeof detail === "string" ? detail : "";
  if (status === 403) {
    return (
      reason ||
      "Dieser Server nimmt keine Karten an. Lade die Map als JSON herunter und committe sie ins Repo."
    );
  }
  if (Array.isArray(detail) && detail.length) {
    const lines = detail.slice(0, MAX_LISTED).map(validationLine);
    const more = detail.length - lines.length;
    if (more > 0) lines.push(`und ${more} weitere`);
    return `Die Map ist ungültig. ${lines.join("; ")}`;
  }
  if (status === 400 && reason.startsWith("invalid map id")) {
    return "Der Map-Name taugt nicht als Dateiname. Nimm höchstens 40 Buchstaben, Ziffern und Bindestriche.";
  }
  if (status === 413) return "Die Map ist zu groß für den Server.";
  if (status >= 500) return "Der Server hatte einen Fehler. Deine Map ist im Browser noch da.";
  return reason ? `Nicht gespeichert: ${reason}` : `Nicht gespeichert (Fehler ${status}).`;
}

/** fetch() itself rejects with a TypeError when the server is unreachable. */
export function requestErrorText(err) {
  return err instanceof TypeError
    ? "Server nicht erreichbar. Deine Map ist im Browser noch da."
    : err.message;
}

/** Save a map on the server. Throws an Error whose message can be shown. */
export async function putMap(mapId, payload) {
  const r = await fetch("/api/maps/" + encodeURIComponent(mapId), {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
  if (!r.ok) {
    // A proxy in front of the app answers with HTML instead of JSON.
    const body = await r.json().catch(() => ({}));
    throw new Error(saveErrorText(r.status, body?.detail));
  }
  return r.json();
}
