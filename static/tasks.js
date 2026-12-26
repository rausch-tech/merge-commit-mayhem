import { roomTitleFor } from "./map-geometry.js";
import { applySprite } from "./sprites.js";

function statusText(t) {
  if (t.status === "in_progress") return `${Math.floor((t.progress || 0) * 100)}%`;
  if (t.status === "cooldown") return `erledigt, wieder in ${Math.ceil(t.cooldownRemaining)} s`;
  return "";
}

/** Task sidebar: own tasks on top, the rest compact below. */
export class TaskList {
  constructor(rootEl) {
    this.root = rootEl;
    this.personalIds = new Set();
    this.strengthCategories = new Set();
    this.lastTasks = [];
    this.map = null;
    this._signature = null;
  }

  setMap(map) {
    this.map = map;
    this._signature = null;
  }

  /** Which task ids belong to the local player (real for release, cover for
   * chaos; same UI either way) and which categories the role is fast at. */
  setPersonal(ids, strengthCategories = []) {
    this.personalIds = new Set(ids || []);
    this.strengthCategories = new Set(strengthCategories || []);
    this.render(this.lastTasks);
  }

  render(tasks, { commsDown = false } = {}) {
    this.lastTasks = tasks || [];
    if (!this.root) return;
    // The server ticks at 20 Hz; touch the DOM only when something reads differently.
    const signature = commsDown
      ? "comms-down"
      : this.lastTasks
          .map((t) => `${t.id}:${t.status}:${statusText(t)}:${this.personalIds.has(t.id)}`)
          .join("|");
    if (signature === this._signature) return;
    this._signature = signature;
    if (commsDown) {
      const p = document.createElement("p");
      p.className = "task-offline";
      p.textContent = "Slack ist down, die Aufgabenliste ist weg. Repariert das Panel.";
      this.root.replaceChildren(p);
      return;
    }
    const own = this.lastTasks.filter((t) => this.personalIds.has(t.id));
    const rest = this.lastTasks.filter((t) => !this.personalIds.has(t.id));
    const parts = [];
    if (own.length) parts.push(...this._section("Deine Aufgaben", own));
    if (rest.length) parts.push(...this._section(own.length ? "Hilft auch" : "Aufgaben", rest));
    this.root.replaceChildren(...parts);
  }

  _section(title, tasks) {
    const heading = document.createElement("h3");
    heading.textContent = title;
    const ul = document.createElement("ul");
    for (const t of tasks) ul.appendChild(this._row(t));
    return [heading, ul];
  }

  _row(t) {
    const li = document.createElement("li");
    li.className = `task-row task-row-${t.status}`;
    if (this.personalIds.has(t.id)) li.classList.add("task-personal");
    const icon = document.createElement("span");
    icon.className = "task-icon";
    applySprite(icon, `task_${t.id}`);
    const body = document.createElement("div");
    const title = document.createElement("div");
    title.className = "task-title";
    title.textContent = t.title;
    const meta = document.createElement("div");
    meta.className = "task-meta";
    const extra =
      statusText(t) ||
      (t.category && this.strengthCategories.has(t.category) ? "deine Stärke" : "");
    meta.textContent = [roomTitleFor(this.map, t), extra].filter(Boolean).join(", ");
    body.append(title, meta);
    li.append(icon, body);
    if (t.status === "in_progress") li.style.setProperty("--progress", String(t.progress || 0));
    return li;
  }
}
