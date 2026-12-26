// Landing and rules page: links to the client the server can deliver. The small
// meltdown demo runs on the real default map (office_complex), drawn with the game's modules.

import { godotAvailable } from "./client-links.js";
import { Lava } from "./lava.js";
import { applySprite } from "./sprites.js";
import { StaticLayer } from "./static-layer.js";

const DEMO_SECONDS = 25;
const FLOOD_EVERY_MS = 4200;
const HOLD_MS = 6000;

for (const el of document.querySelectorAll("[data-role]")) {
  applySprite(el, `role_${el.dataset.role}`);
}

godotAvailable().then((has3d) => {
  if (has3d) return;
  for (const a of document.querySelectorAll("[data-play-main]")) a.href = "/play";
  for (const a of document.querySelectorAll("[data-play-light]")) a.classList.add("hidden");
});

class MeltdownDemo {
  constructor(map) {
    this.map = map;
    this.canvas = document.getElementById("melt-canvas");
    this.ctx = this.canvas.getContext("2d");
    this.startBtn = document.getElementById("melt-start");
    this.statusEl = document.getElementById("melt-status");
    this.layer = new StaticLayer();
    this.layer.setMap(map);
    this.lava = new Lava();
    this.still = matchMedia("(prefers-reduced-motion: reduce)").matches;
    this.running = false;
    this.flooded = [];

    const war = map.warRoomId;
    const rooms = map.rooms.filter((r) => r.id !== war);
    // Two rooms in opposite corners, like the far apart points in the game.
    const targets = [rooms[0], rooms[rooms.length - 1]];
    this.floodable = rooms.filter((r) => !targets.includes(r)).map((r) => r.id);
    this.points = [...document.querySelectorAll(".melt-point")].map((el, i) => {
      const room = targets[i];
      // Rooms at the edge are narrower than the label: keep it on the map.
      const left = ((room.x + room.width / 2) / map.size.width) * 100;
      el.style.left = `clamp(var(--point-half), ${left}%, 100% - var(--point-half))`;
      el.style.top = `${((room.y + room.height / 2) / map.size.height) * 100}%`;
      const point = { el, title: room.title, heldUntil: 0 };
      el.addEventListener("click", () => this.hold(point));
      return point;
    });
    this.startBtn.addEventListener("click", () => this.start());
    new ResizeObserver(() => this.paint()).observe(this.canvas);
    document.fonts.ready.then(() => {
      this.layer.invalidate();
      this.paint();
    });
  }

  start() {
    this.running = true;
    this.begin = performance.now();
    this.flooded = [];
    this.lava.clear();
    this.startBtn.disabled = true;
    for (const p of this.points) {
      p.heldUntil = 0;
      p.el.classList.remove("hidden");
    }
    this.tick();
  }

  hold(point) {
    if (!this.running) return;
    point.heldUntil = performance.now() + HOLD_MS;
    if (this.points.every((p) => p.heldUntil > performance.now())) {
      this.finish("Beide Hotfixes sitzen. Im Spiel brauchst du dafür jemanden, dem du traust.");
    }
  }

  finish(text, lost = false) {
    this.running = false;
    this.statusEl.textContent = text;
    this.startBtn.disabled = false;
    this.startBtn.textContent = "Noch einmal";
    for (const p of this.points) p.el.classList.add("hidden");
    this.lava.setFlooded(lost ? this.map.rooms.map((r) => r.id) : [], performance.now());
    this.settle(performance.now() + 2600);
  }

  /** Let lava spread or drain, then stop drawing. */
  settle(until) {
    if (this.running) return;
    this.paint();
    if (performance.now() < until) requestAnimationFrame(() => this.settle(until));
  }

  tick() {
    if (!this.running) return;
    const now = performance.now();
    const left = DEMO_SECONDS - (now - this.begin) / 1000;
    if (left <= 0) {
      this.finish("Prod ist Lava. Die Chaos-Agenten gewinnen.", true);
      return;
    }
    const due = Math.min(
      this.floodable.length,
      1 + Math.floor((now - this.begin) / FLOOD_EVERY_MS)
    );
    this.lava.setFlooded(this.floodable.slice(0, due), now);
    const text = `Noch ${Math.ceil(left)} Sekunden.`;
    if (this.statusEl.textContent !== text) this.statusEl.textContent = text;
    for (const p of this.points) {
      const held = p.heldUntil > now;
      p.el.classList.toggle("held", held);
      const label = held ? `hält ${Math.ceil((p.heldUntil - now) / 1000)} s` : "Hotfix halten";
      if (p.el.textContent !== label) p.el.textContent = label;
    }
    this.paint();
    requestAnimationFrame(() => this.tick());
  }

  paint() {
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const w = Math.round(this.canvas.clientWidth * dpr);
    if (!w) return;
    // Whole pixels per 400 px tile keep the static layer free of seams.
    const scale = Math.ceil((400 * w) / this.map.size.width) / 400;
    const h = Math.round(this.canvas.clientHeight * dpr);
    if (this.canvas.width !== w || this.canvas.height !== h) {
      this.canvas.width = w;
      this.canvas.height = h;
    }
    const { ctx } = this;
    const view = { x: 0, y: 0, w: w / scale, h: h / scale, scale };
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, w, h);
    ctx.setTransform(scale, 0, 0, scale, 0, 0);
    this.layer.drawFloor(ctx, view);
    // Without motion the lava simply appears instead of creeping in.
    const now = performance.now();
    this.lava.draw(ctx, this.map.rooms, this.still ? now + 60000 - (now % 60000) : now, view);
    this.layer.drawProps(ctx, view);
  }
}

const plan = document.querySelector(".melt-plan");

if (plan) {
  fetch("/api/maps/office_complex")
    .then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status)))))
    .then((map) => new MeltdownDemo(map))
    .catch(() => plan.classList.add("hidden"));
}
