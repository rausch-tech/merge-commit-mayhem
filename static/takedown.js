// Take-Down button: visible only when the local player is a living chaos agent
// in PLAYING phase with a possible target in reach. The server is
// authoritative; the client only decides whether to show the button.

import { TAKEDOWN_RADIUS, closest } from "./proximity.js";

export class TakedownButton {
  constructor(btnEl, wsClient) {
    this.btn = btnEl;
    this.label = btnEl.querySelector(".action-label") || btnEl;
    this.ws = wsClient;
    this._cooldown = 0;
    this._target = null;
    this.btn.addEventListener("click", () => this.trigger());
  }

  trigger() {
    if (!this._target || this._cooldown > 0) return false;
    this.ws.send("trigger_takedown", { targetPlayerId: this._target.id });
    return true;
  }

  update({ phase, players, ownPlayerId, ownTeam, cooldown, mates = [] }) {
    this._cooldown = Math.max(0, cooldown || 0);
    const me = (players || []).find((p) => p.id === ownPlayerId);
    const active = phase === "playing" && ownTeam === "chaos_agents" && me && me.isAlive !== false;
    this._target = active
      ? closest(
          me,
          players,
          TAKEDOWN_RADIUS,
          (p) =>
            p.id !== ownPlayerId &&
            p.isAlive !== false &&
            p.isConnected !== false &&
            !mates.includes(p.id)
        )
      : null;
    this.btn.classList.toggle("hidden", !this._target);
    if (!this._target) return;
    this.btn.disabled = this._cooldown > 0;
    this.label.textContent =
      this._cooldown > 0
        ? `Force-Reboot in ${Math.ceil(this._cooldown)} s`
        : `Force-Reboot: ${this._target.name}`;
  }
}
