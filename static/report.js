// Report button: visible only when a living local player stands next to a body
// in PLAYING phase. Server validates.

import { REPORT_RADIUS, closest } from "./proximity.js";

export class ReportButton {
  constructor(btnEl, wsClient) {
    this.btn = btnEl;
    this.label = btnEl.querySelector(".action-label") || btnEl;
    this.ws = wsClient;
    this._body = null;
    this.btn.addEventListener("click", () => this.trigger());
  }

  trigger() {
    if (!this._body) return false;
    this.ws.send("report_body", { bodyId: this._body.id });
    return true;
  }

  update({ phase, players, ownPlayerId, bodies }) {
    const me = (players || []).find((p) => p.id === ownPlayerId);
    const active = phase === "playing" && me && me.isAlive !== false;
    this._body = active ? closest(me, bodies, REPORT_RADIUS) : null;
    this.btn.classList.toggle("hidden", !this._body);
    if (!this._body) return;
    this.label.textContent = `${this._body.victimName || "Leiche"} melden`;
  }
}
