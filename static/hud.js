import { applySprite } from "./sprites.js";

const COFFEE_LOW = 15; // below this the server applies the speed penalty

/**
 * HUD bindings: release, pipeline, incidents, team coffee, own coffee, timer
 * and the player's private role.
 */
export class Hud {
  constructor() {
    const meter = (id) => {
      const root = document.getElementById(id);
      return {
        root,
        value: root?.querySelector(".hud-value"),
        bar: root?.querySelector(".hud-bar i"),
      };
    };
    this.release = meter("hud-release");
    this.pipeline = meter("hud-pipeline");
    this.coffee = meter("hud-coffee");
    this.incidents = meter("hud-incidents");
    this.myCoffee = meter("hud-my-coffee");
    this.timer = document.querySelector("#hud-timer .hud-value");
    this.timerRoot = document.getElementById("hud-timer");
    this.roleEl = document.getElementById("hud-role");
  }

  _set(meter, percent) {
    if (typeof percent !== "number" || !meter.value) return;
    meter.value.textContent = `${Math.round(percent)}%`;
    if (meter.bar) meter.bar.style.width = `${Math.max(0, Math.min(100, percent))}%`;
  }

  setStats({ releaseProgress, pipelineStability, coffeeLevel, incidents }) {
    this._set(this.release, releaseProgress);
    this._set(this.pipeline, pipelineStability);
    this._set(this.coffee, coffeeLevel);
    this._set(this.incidents, incidents);
    this.pipeline.root?.classList.toggle("hud-critical", pipelineStability <= 25);
    this.incidents.root?.classList.toggle("hud-critical", incidents >= 75);
  }

  setTimer(seconds) {
    const total = Math.max(0, Math.floor(seconds || 0));
    const m = String(Math.floor(total / 60)).padStart(2, "0");
    const s = String(total % 60).padStart(2, "0");
    this.timer.textContent = `${m}:${s}`;
    this.timerRoot?.classList.toggle("hud-critical", total <= 60);
  }

  /** `title` is the display name, `roleId` picks the badge. */
  setRole(title, team, roleId = title) {
    const badge = document.createElement("span");
    badge.className = "role-badge";
    if (roleId) applySprite(badge, `role_${roleId}`);
    const text = document.createElement("span");
    text.className = "hud-role-text";
    const name = document.createElement("strong");
    name.textContent = title || "Keine Rolle";
    const side = document.createElement("small");
    side.textContent = team === "chaos_agents" ? "Chaos-Agent" : "Release-Team";
    text.append(name, side);
    this.roleEl.replaceChildren(badge, text);
    this.roleEl.classList.toggle("team-chaos", team === "chaos_agents");
  }

  /** The player's own coffee energy (0..max). */
  setMyCoffee(energy, max) {
    const { root, value, bar } = this.myCoffee;
    if (!root || !value) return;
    const e = Math.max(0, Math.round(Number(energy) || 0));
    const cap = Number(max) > 0 ? Number(max) : 100;
    value.textContent = String(e);
    if (bar) bar.style.width = `${Math.min(100, (e / cap) * 100)}%`;
    root.classList.toggle("coffee-low", e < COFFEE_LOW);
    root.title = `Dein Kaffee: ${e} von ${Math.round(cap)}`;
  }
}
