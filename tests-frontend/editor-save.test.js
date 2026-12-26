// Saving a map from the editor: every way the server (or the lack of one) can
// refuse ends in one readable German sentence.

import { afterEach, describe, expect, it, vi } from "vitest";

import { putMap, requestErrorText } from "../static/editor/save-error.js";

const jsonResponse = (status, body) => new Response(JSON.stringify(body), { status });

/** What the status strip shows after a save against `answer`. */
async function shownText(answer) {
  vi.stubGlobal("fetch", vi.fn(answer));
  try {
    await putMap("mein-buero", { name: "x" });
  } catch (err) {
    return requestErrorText(err);
  }
  return null;
}

afterEach(() => vi.unstubAllGlobals());

describe("putMap", () => {
  it("sends the map and returns the server's answer", async () => {
    const fetchMock = vi.fn(async () => jsonResponse(200, { id: "mein-buero", name: "x" }));
    vi.stubGlobal("fetch", fetchMock);
    expect(await putMap("mein-buero", { name: "x" })).toEqual({ id: "mein-buero", name: "x" });
    const [url, init] = fetchMock.mock.calls[0];
    expect(url).toBe("/api/maps/mein-buero");
    expect(init.method).toBe("PUT");
    expect(JSON.parse(init.body)).toEqual({ name: "x" });
  });

  it("400: explains a bad map name, passes other reasons on", async () => {
    const badId = "invalid map id (must match [a-z0-9][a-z0-9_-]{0,39})";
    expect(await shownText(async () => jsonResponse(400, { detail: badId }))).toMatch(
      /taugt nicht als Dateiname.*40 Buchstaben/
    );
    expect(await shownText(async () => jsonResponse(400, { detail: "invalid JSON" }))).toBe(
      "Nicht gespeichert: invalid JSON"
    );
  });

  it("413 from a proxy with an HTML body", async () => {
    const html = "<html><h1>413 Request Entity Too Large</h1></html>";
    expect(await shownText(async () => new Response(html, { status: 413 }))).toBe(
      "Die Map ist zu groß für den Server."
    );
  });

  it("422: lists the first three problems with their path and counts the rest", async () => {
    const detail = [0, 1, 2, 3, 4].map((i) => ({
      loc: ["body", "rooms", i, "width"],
      msg: `zu klein ${i}`,
    }));
    const text = await shownText(async () => jsonResponse(422, { detail }));
    expect(text).toContain("rooms.0.width: zu klein 0");
    expect(text).toContain("rooms.2.width: zu klein 2");
    expect(text).not.toContain("zu klein 3");
    expect(text).toContain("und 2 weitere");
  });

  it("422: a problem of the whole map has no path", async () => {
    const detail = [{ loc: [], msg: "War Room fehlt" }];
    expect(await shownText(async () => jsonResponse(422, { detail }))).toBe(
      "Die Map ist ungültig. War Room fehlt"
    );
  });

  it.each([500, 502, 503])("%i: blames the server and says the map is safe", async (status) => {
    const text = await shownText(async () => new Response("Bad Gateway", { status }));
    expect(text).toContain("Server hatte einen Fehler");
    expect(text).toContain("im Browser noch da");
  });

  it("offline: fetch rejects, the map is still safe", async () => {
    const text = await shownText(async () => {
      throw new TypeError("Failed to fetch");
    });
    expect(text).toBe("Server nicht erreichbar. Deine Map ist im Browser noch da.");
  });
});
