// Meltdown banner plus one line per sabotage that waits for a repair.

import { roomAt } from "./map-geometry.js";

const TOTAL_FALLBACK = 60;

const PANEL_TEXT = {
  lights_out: "Licht aus",
  comms_outage: "Slack ist down",
};

function clock(seconds) {
  const s = Math.max(0, Math.ceil(seconds || 0));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
}

/** Status text of one hotfix point. */
export function hotfixStatus(point) {
  if (!point.latched) return "offen";
  return point.expiresIn > 0 ? `hält noch ${Math.ceil(point.expiresIn)} s` : "hält";
}

function roomName(map, idOrTitle, x, y) {
  const room = (map?.rooms || []).find((r) => r.id === idOrTitle) || roomAt(map, x, y);
  return room?.title || idOrTitle || "?";
}

export class Alerts {
  constructor(meltdownEl, panelsEl) {
    this.meltdownEl = meltdownEl;
    this.clockEl = meltdownEl.querySelector("#meltdown-clock");
    this.barEl = meltdownEl.querySelector("#meltdown-bar");
    this.pointsEl = meltdownEl.querySelector("#meltdown-points");
    this.panelsEl = panelsEl;
    this._panelSignature = "";
  }

  /** Returns "started", "resolved" or null so the caller can play a sound. */
  update({ meltdown, panels, map, phase }) {
    const active = phase === "playing" && !!meltdown;
    const was = !this.meltdownEl.classList.contains("hidden");
    this.meltdownEl.classList.toggle("hidden", !active);
    document.body.classList.toggle("meltdown-active", active);
    if (active) this._renderMeltdown(meltdown, map);
    this._renderPanels(phase === "playing" ? panels : [], map);
    if (active === was) return null;
    return active ? "started" : "resolved";
  }

  _renderMeltdown(m, map) {
    this.clockEl.textContent = clock(m.remainingSeconds);
    const total = m.totalSeconds || TOTAL_FALLBACK;
    this.barEl.style.width = `${Math.max(0, Math.min(100, (m.remainingSeconds / total) * 100))}%`;
    const points = m.points || [];
    while (this.pointsEl.children.length > points.length) this.pointsEl.lastChild.remove();
    points.forEach((p, i) => {
      let li = this.pointsEl.children[i];
      if (!li) {
        li = document.createElement("li");
        li.append(document.createElement("strong"), document.createElement("span"));
        this.pointsEl.appendChild(li);
      }
      li.classList.toggle("latched", !!p.latched);
      li.firstChild.textContent = roomName(map, p.room, p.x, p.y);
      li.lastChild.textContent = hotfixStatus(p);
    });
  }

  _renderPanels(panels, map) {
    const lines = panels.map(
      (p) =>
        `${PANEL_TEXT[p.sabotageId] || "Sabotage"}: Panel reparieren, ${roomName(map, null, p.x, p.y)}`
    );
    const signature = lines.join("|");
    if (signature === this._panelSignature) return;
    this._panelSignature = signature;
    this.panelsEl.replaceChildren(
      ...lines.map((text) => {
        const li = document.createElement("li");
        li.textContent = text;
        return li;
      })
    );
  }
}
