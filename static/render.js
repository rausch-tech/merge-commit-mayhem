// Pure rendering. Holds no game rules, just takes snapshots and draws them.
// Map data is received from the server via setMap() on room_joined.

import { drawEmote } from "./emotes.js";
import { SnapshotBuffer } from "./interpolation.js";
import { Lava } from "./lava.js";
import { computeProximity } from "./proximity.js";
import { characterIndexFor, drawSprite, preloadGameSheets, spriteSource } from "./sprites.js";
import { MAP_MARGIN, StaticLayer } from "./static-layer.js";
import { visibilityPolygon } from "./vision.js";

preloadGameSheets();

const FONT = '"Barlow Condensed", "Arial Narrow", sans-serif';
const CHAR_W = 62;
const CHAR_H = 98;
// The server position is the body centre; the feet stand slightly below it.
const FEET = 20;
const OUTLINE_PX = 4;

// World the camera shows at least, so phones do not play blindfolded.
const MIN_VIEW_W = 1240;
const MIN_VIEW_H = 700;

const STATUS_COLOR = { available: "#7bd88f", in_progress: "#6cc4ff", cooldown: "#6b7385" };

function clamp(v, lo, hi) {
  return v < lo ? lo : v > hi ? hi : v;
}

function pillPath(ctx, x, y, w, h) {
  ctx.beginPath();
  const r = h / 2;
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

function pill(ctx, x, y, w, h, fill) {
  pillPath(ctx, x, y, w, h);
  ctx.fillStyle = fill;
  ctx.fill();
}

export class Renderer {
  constructor(canvas) {
    this.ctx = canvas.getContext("2d");
    this.canvas = canvas;
    this.players = [];
    this.ownPlayerId = null;
    this.tasks = [];
    this.bodies = [];
    this.activePanels = []; // [{sabotageId, x, y}] of currently broken sabotages
    this.lightsOff = false;
    this.vents = [];
    this.ownTeam = null; // 'release_team' | 'chaos_agents' | null
    this.map = null;
    this.meltdown = null;
    this.inLava = false;
    this.personalTaskIds = new Set();
    // Screen px covered by HUD on top; the minimap moves below it.
    this.insetTop = 0;
    this._visionRadius = 0;
    this._shownRadius = 0;
    this._sabotagePayload = [];
    this._mates = new Set();
    this._static = new StaticLayer();
    this._lava = new Lava();
    this._buffer = new SnapshotBuffer();
    this._facing = new Map(); // playerId -> 1 | -1
    this._outlined = new Map(); // "index|color" -> canvas
    this._fog = null;
    this._cam = null;
    this._running = false;
    this._clearProximity();
    document.fonts?.ready?.then(() => this._static.invalidate());
  }

  // --- snapshot setters ----------------------------------------------------

  setOwnPlayerId(id) {
    this.ownPlayerId = id;
    this._buffer.clear();
    this._cam = null;
  }
  setPlayers(players) {
    this.players = players || [];
    this._buffer.push(this.players, performance.now());
    this._updateProximity();
  }
  setTasks(tasks) {
    this.tasks = tasks || [];
  }
  setPersonalTasks(ids) {
    this.personalTaskIds = new Set(ids || []);
  }
  setBodies(bodies) {
    this.bodies = bodies || [];
  }
  setActivePanels(panels) {
    this.activePanels = panels || [];
  }
  setLightsOff(value) {
    this.lightsOff = !!value;
  }
  setVents(vents) {
    this.vents = vents || [];
  }
  setSabotagesPayload(sabotages) {
    this._sabotagePayload = sabotages || [];
  }
  setOwnTeam(team) {
    this.ownTeam = team || null;
  }
  /** Ids of the other chaos agents; their name plates get an accent. */
  setChaosMates(ids) {
    this._mates = new Set(ids || []);
  }
  setMeltdown(meltdown) {
    this.meltdown = meltdown || null;
    this._lava.setFlooded(this.meltdown?.floodedRooms, performance.now());
  }
  /** Radius in px from private_state; 0 means unlimited. */
  setVision(radius, inLava = false) {
    this._visionRadius = Math.max(0, Number(radius) || 0);
    this.inLava = !!inLava;
  }

  setMap(map) {
    this.map = map;
    this._static.setMap(map);
    this._lava.clear();
    this._cam = null;
  }

  /** Forget everything round specific, e.g. when going back to the lobby. */
  resetRound() {
    this._buffer.clear();
    this._lava.clear();
    this.players = [];
    this.bodies = [];
    this.tasks = [];
    this.activePanels = [];
    this.meltdown = null;
    this.lightsOff = false;
    this._mates.clear();
    this._visionRadius = 0;
    this._shownRadius = 0;
    this._cam = null;
    this._clearProximity();
  }

  // --- proximity (UI hints for keys and buttons) ---------------------------

  _clearProximity() {
    this.localPlayerInRange = null; // task id in reach
    this.localPlayerNearPanel = null; // sabotage id repairable here, incl. prod_meltdown
    this.localPlayerNearVent = null;
    this.sabotageObjectAvailability = {};
    this.localHotfixPoint = null;
  }

  _updateProximity() {
    const near = computeProximity({
      me: this._localPlayer(),
      ownTeam: this.ownTeam,
      tasks: this.tasks,
      panels: this.activePanels,
      vents: this.vents,
      sabotages: this._sabotagePayload,
      meltdown: this.meltdown,
    });
    this.localPlayerInRange = near.task;
    this.localPlayerNearPanel = near.repair;
    this.localPlayerNearVent = near.vent;
    this.sabotageObjectAvailability = near.sabotages;
    this.localHotfixPoint = near.hotfixPoint;
  }

  _localPlayer() {
    if (!this.ownPlayerId) return null;
    return this.players.find((p) => p.id === this.ownPlayerId) || null;
  }

  // --- frame loop ----------------------------------------------------------

  resize() {
    const rect = this.canvas.getBoundingClientRect();
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    this._dpr = dpr;
    this.canvas.width = Math.max(1, Math.floor(rect.width * dpr));
    this.canvas.height = Math.max(1, Math.floor(rect.height * dpr));
  }

  start() {
    this._running = true;
    const loop = () => {
      if (!this._running) return;
      this._draw();
      requestAnimationFrame(loop);
    };
    requestAnimationFrame(loop);
  }

  stop() {
    this._running = false;
  }

  _view(focus) {
    const dpr = this._dpr || Math.min(2, window.devicePixelRatio || 1);
    const { canvas } = this;
    const cssW = canvas.width / dpr;
    const cssH = canvas.height / dpr;
    const zoom = clamp(Math.min(cssW / MIN_VIEW_W, cssH / MIN_VIEW_H), 0.45, 1.5);
    // Whole device pixels per 400 px tile, otherwise hairline seams show up.
    const scale = Math.max(1, Math.round(400 * zoom * dpr)) / 400;
    const w = canvas.width / scale;
    const h = canvas.height / scale;
    const { width: mapW, height: mapH } = this.map.size;
    const m = MAP_MARGIN;
    const axis = (want, view, size) =>
      view >= size + 2 * m ? (size - view) / 2 : clamp(want - view / 2, -m, size + m - view);
    const x = axis(focus ? focus.x : mapW / 2, w, mapW);
    const y = axis(focus ? focus.y : mapH / 2, h, mapH);
    return {
      x: Math.round(x * scale) / scale,
      y: Math.round(y * scale) / scale,
      w,
      h,
      scale,
      dpr,
      cssW,
      cssH,
    };
  }

  _draw() {
    const { ctx, canvas } = this;
    const now = performance.now();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    if (!this.map) return;

    const players = this._buffer.sample(now, this.ownPlayerId);
    const own = players.find((p) => p.id === this.ownPlayerId) || null;
    if (own) this._cam = { x: own.x, y: own.y };
    const view = this._view(this._cam);

    ctx.save();
    ctx.scale(view.scale, view.scale);
    ctx.translate(-view.x, -view.y);
    this._static.drawFloor(ctx, view);
    this._lava.draw(ctx, this.map.rooms, now, view);
    this._static.drawProps(ctx, view);
    this._drawVents(ctx, own);
    this._drawTasks(ctx, now);
    this._drawPanels(ctx, now);
    this._drawHotfixPoints(ctx, now);
    this._drawBodies(ctx, now);
    for (const p of [...players].sort((a, b) => a.y - b.y)) this._drawPlayer(ctx, p, now);
    ctx.restore();

    this._drawFog(own, view);

    ctx.save();
    ctx.scale(view.dpr, view.dpr);
    if (this.inLava && own) this._drawLavaEdge(ctx, view, now);
    this._drawPointers(ctx, view, own, now);
    this._drawMinimap(ctx, view, own, now);
    ctx.restore();
  }

  // --- world objects -------------------------------------------------------

  _drawVents(ctx, own) {
    const near = this.localPlayerNearVent;
    for (const vent of this.vents) {
      const { x, y } = vent;
      ctx.fillStyle = "rgba(4, 6, 14, 0.4)";
      ctx.fillRect(x - 25, y - 17, 54, 40);
      ctx.fillStyle = "#77839a";
      ctx.fillRect(x - 27, y - 20, 54, 38);
      ctx.fillStyle = "#10141f";
      ctx.fillRect(x - 22, y - 15, 44, 28);
      ctx.fillStyle = "#96a3ba";
      for (let i = 0; i < 5; i++) ctx.fillRect(x - 21, y - 13 + i * 6, 42, 2.5);
      ctx.fillStyle = "#3b4457";
      for (const [dx, dy] of [
        [-25, -18],
        [22, -18],
        [-25, 13],
        [22, 13],
      ])
        ctx.fillRect(x + dx, y + dy, 3, 3);
      if (own && near && near.id === vent.id) this._ring(ctx, x, y, 38, "#c9a3ff");
    }
  }

  _ring(ctx, x, y, r, color) {
    ctx.beginPath();
    ctx.arc(x, y, r, 0, Math.PI * 2);
    ctx.strokeStyle = color;
    ctx.lineWidth = 3;
    ctx.setLineDash([10, 7]);
    ctx.lineDashOffset = -performance.now() / 40;
    ctx.stroke();
    ctx.setLineDash([]);
  }

  _drawTasks(ctx, now) {
    for (const task of this.tasks) {
      const mine = this.personalTaskIds.has(task.id);
      const idle = task.status === "cooldown";
      const color = STATUS_COLOR[task.status] || STATUS_COLOR.available;
      const y = task.y - 44 + (idle ? 0 : Math.sin(now / 420 + task.x) * 3);
      const r = mine ? 25 : 20;
      ctx.save();
      ctx.globalAlpha = idle ? 0.45 : 1;
      ctx.beginPath();
      ctx.moveTo(task.x - 8, y + r - 3);
      ctx.lineTo(task.x + 8, y + r - 3);
      ctx.lineTo(task.x, y + r + 9);
      ctx.closePath();
      ctx.fillStyle = mine && !idle ? "#ffc21f" : "#161b29";
      ctx.fill();
      ctx.beginPath();
      ctx.arc(task.x, y, r, 0, Math.PI * 2);
      ctx.fillStyle = "#161b29";
      ctx.fill();
      ctx.strokeStyle = mine && !idle ? "#ffc21f" : color;
      ctx.lineWidth = mine ? 4 : 3;
      ctx.stroke();
      drawSprite(ctx, `task_${task.id}`, task.x, y, r * 1.75, r * 1.75);
      if (task.status === "in_progress") {
        ctx.beginPath();
        ctx.arc(task.x, y, r + 6, -Math.PI / 2, -Math.PI / 2 + (task.progress || 0) * Math.PI * 2);
        ctx.strokeStyle = "#6cc4ff";
        ctx.lineWidth = 5;
        ctx.stroke();
      }
      ctx.restore();
      if (task.id === this.localPlayerInRange) this._ring(ctx, task.x, y, r + 9, "#ffffff");
    }
  }

  _drawPanels(ctx, now) {
    const pulse = 0.5 + 0.5 * Math.sin(now / 200);
    for (const p of this.activePanels) {
      ctx.save();
      ctx.beginPath();
      ctx.arc(p.x, p.y, 26 + pulse * 16, 0, Math.PI * 2);
      ctx.fillStyle = `rgba(211, 38, 44, ${0.35 - pulse * 0.2})`;
      ctx.fill();
      ctx.beginPath();
      ctx.moveTo(p.x, p.y - 24);
      ctx.lineTo(p.x + 25, p.y + 19);
      ctx.lineTo(p.x - 25, p.y + 19);
      ctx.closePath();
      ctx.fillStyle = "#d3262c";
      ctx.fill();
      ctx.strokeStyle = "#1a0d0d";
      ctx.lineWidth = 4;
      ctx.lineJoin = "round";
      ctx.stroke();
      ctx.fillStyle = "#fff3e0";
      ctx.fillRect(p.x - 2.5, p.y - 9, 5, 15);
      ctx.fillRect(p.x - 2.5, p.y + 9, 5, 5);
      ctx.restore();
      if (this.localPlayerNearPanel === p.sabotageId) this._ring(ctx, p.x, p.y, 38, "#7bd88f");
    }
  }

  _drawHotfixPoints(ctx, now) {
    for (const p of this.meltdown?.points || []) {
      const color = p.latched ? "#7bd88f" : "#ffc21f";
      const wave = (now / 900) % 1;
      ctx.save();
      ctx.globalAlpha = 1 - wave;
      ctx.beginPath();
      ctx.arc(p.x, p.y, 34 + wave * 46, 0, Math.PI * 2);
      ctx.strokeStyle = color;
      ctx.lineWidth = 6;
      ctx.stroke();
      ctx.restore();
      ctx.beginPath();
      ctx.arc(p.x, p.y, 32, 0, Math.PI * 2);
      ctx.fillStyle = "#161b29";
      ctx.fill();
      ctx.strokeStyle = color;
      ctx.lineWidth = 6;
      ctx.stroke();
      ctx.fillStyle = color;
      ctx.font = `800 22px ${FONT}`;
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      // expiresIn is null once a point no longer decays.
      const left = p.latched && p.expiresIn > 0 ? `${Math.ceil(p.expiresIn)}s` : null;
      ctx.fillText(left || (p.latched ? "OK" : "FIX"), p.x, p.y + 1);
      if (this.localHotfixPoint?.id === p.id) this._ring(ctx, p.x, p.y, 46, "#ffffff");
    }
  }

  _drawBodies(ctx, now) {
    for (const body of this.bodies) {
      ctx.save();
      ctx.translate(body.x, body.y);
      ctx.beginPath();
      ctx.ellipse(0, 14, 50, 20, 0, 0, Math.PI * 2);
      ctx.fillStyle = "rgba(24, 84, 200, 0.55)";
      ctx.fill();
      ctx.save();
      ctx.rotate(Math.PI / 2);
      const sprite = this._outlinedSprite(body.color);
      if (sprite) {
        ctx.filter = "grayscale(0.75) brightness(0.8)";
        ctx.drawImage(sprite, -CHAR_W / 2, -CHAR_H / 2, CHAR_W, CHAR_H);
        ctx.filter = "none";
      } else {
        ctx.beginPath();
        ctx.arc(0, 0, 16, 0, Math.PI * 2);
        ctx.fillStyle = body.color || "#6b7385";
        ctx.fill();
      }
      ctx.restore();
      ctx.font = `600 15px ${FONT}`;
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      pill(ctx, -44, -46, 88, 20, "#1854c8");
      ctx.fillStyle = "#ffffff";
      ctx.fillText(Math.floor(now / 700) % 2 ? "core dumped" : "core dumped_", 0, -35);
      ctx.restore();
    }
  }

  /** Character sprite with a sticker-like outline in the player's colour. */
  _outlinedSprite(color) {
    const key = color || "#94a3b8";
    const hit = this._outlined.get(key);
    if (hit) return hit;
    const src = spriteSource(`character_${characterIndexFor(key)}`);
    if (!src) return null;
    const w = src.sw + OUTLINE_PX * 4;
    const h = src.sh + OUTLINE_PX * 4;
    const make = () => {
      const c = document.createElement("canvas");
      c.width = w;
      c.height = h;
      return c;
    };
    const tint = make();
    const tctx = tint.getContext("2d");
    const out = make();
    const octx = out.getContext("2d");
    if (!tctx || !octx) return null;
    const o = OUTLINE_PX * 2;
    tctx.drawImage(src.img, src.sx, src.sy, src.sw, src.sh, o, o, src.sw, src.sh);
    tctx.globalCompositeOperation = "source-in";
    tctx.fillStyle = key;
    tctx.fillRect(0, 0, w, h);
    for (let i = 0; i < 12; i++) {
      const a = (i / 12) * Math.PI * 2;
      octx.drawImage(tint, Math.cos(a) * OUTLINE_PX, Math.sin(a) * OUTLINE_PX);
    }
    octx.drawImage(src.img, src.sx, src.sy, src.sw, src.sh, o, o, src.sw, src.sh);
    this._outlined.set(key, out);
    return out;
  }

  _drawPlayer(ctx, p, now) {
    const ghost = p.isAlive === false;
    const off = p.isConnected === false;
    const moving = Math.abs(p.moveX) + Math.abs(p.moveY) > 20;
    if (Math.abs(p.moveX) > 20) this._facing.set(p.id, p.moveX < 0 ? -1 : 1);
    const dir = this._facing.get(p.id) || 1;
    const step = now / 95 + p.name.length;
    const hop = ghost ? Math.sin(now / 400) * 5 - 6 : moving ? -Math.abs(Math.sin(step)) * 7 : 0;
    const lean = moving && !ghost ? Math.sin(step) * 0.06 : 0;
    const feetY = p.y + FEET;

    ctx.save();
    ctx.globalAlpha = ghost ? 0.5 : off ? 0.45 : 1;
    if (!ghost) {
      ctx.beginPath();
      ctx.ellipse(p.x, feetY, 24, 8, 0, 0, Math.PI * 2);
      ctx.fillStyle = "rgba(4, 6, 14, 0.45)";
      ctx.fill();
    }
    if (p.id === this.ownPlayerId) {
      ctx.beginPath();
      ctx.ellipse(p.x, feetY, 31, 12, 0, 0, Math.PI * 2);
      ctx.strokeStyle = "#ffffff";
      ctx.lineWidth = 3;
      ctx.stroke();
    }
    const sprite = this._outlinedSprite(p.color);
    ctx.save();
    ctx.translate(p.x, feetY + hop);
    ctx.rotate(lean);
    ctx.scale(dir, 1);
    if (sprite) ctx.drawImage(sprite, -CHAR_W / 2, -CHAR_H + 5, CHAR_W, CHAR_H);
    else {
      ctx.beginPath();
      ctx.arc(0, -24, 18, 0, Math.PI * 2);
      ctx.fillStyle = p.color;
      ctx.fill();
    }
    ctx.restore();

    const top = feetY - CHAR_H - 4 + (ghost ? hop : 0);
    ctx.font = `600 17px ${FONT}`;
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    const label = p.name + (off ? " (offline)" : "");
    const tw = ctx.measureText?.(label)?.width || label.length * 8;
    pill(ctx, p.x - tw / 2 - 9, top - 10, tw + 18, 21, "rgba(12, 15, 26, 0.82)");
    if (this._mates.has(p.id)) this._drawMateMark(ctx, p.x, top - 10, tw + 18);
    ctx.fillStyle = p.color;
    ctx.fillText(label, p.x, top + 1);

    if (p.busy && !ghost) this._drawBusy(ctx, p.x + 32, feetY - CHAR_H * 0.62, now);
    if (p.emote) {
      const ey = top - 40 + Math.sin(now / 160) * 2;
      ctx.beginPath();
      ctx.arc(p.x, ey, 24, 0, Math.PI * 2);
      ctx.fillStyle = "#f3eee2";
      ctx.fill();
      ctx.strokeStyle = "#161b29";
      ctx.lineWidth = 3;
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(p.x - 7, ey + 21);
      ctx.lineTo(p.x + 7, ey + 21);
      ctx.lineTo(p.x, ey + 31);
      ctx.closePath();
      ctx.fillStyle = "#f3eee2";
      ctx.fill();
      drawEmote(ctx, p.emote, p.x, ey, 30);
    }
    ctx.restore();
  }

  /** Red frame and a small warning triangle: a fellow chaos agent. */
  _drawMateMark(ctx, cx, y, w) {
    pillPath(ctx, cx - w / 2, y, w, 21);
    ctx.strokeStyle = "#ff5a4d";
    ctx.lineWidth = 2.5;
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(cx, y - 13);
    ctx.lineTo(cx + 8, y - 1);
    ctx.lineTo(cx - 8, y - 1);
    ctx.closePath();
    ctx.fillStyle = "#ff5a4d";
    ctx.fill();
  }

  /** Same bubble for task and sabotage: nobody can tell them apart. */
  _drawBusy(ctx, x, y, now) {
    pill(ctx, x - 17, y - 10, 34, 20, "#f3eee2");
    for (let i = 0; i < 3; i++) {
      ctx.beginPath();
      ctx.arc(x - 9 + i * 9, y + Math.sin(now / 140 - i) * 2.5, 2.8, 0, Math.PI * 2);
      ctx.fillStyle = "#161b29";
      ctx.fill();
    }
  }

  // --- overlays ------------------------------------------------------------

  _drawFog(own, view) {
    if (!own || own.isAlive === false || this._visionRadius <= 0) {
      this._shownRadius = 0;
      return;
    }
    // Ease towards a new radius so lights-out closes in instead of popping.
    if (this._shownRadius <= 0) this._shownRadius = this._visionRadius;
    this._shownRadius += (this._visionRadius - this._shownRadius) * 0.12;
    const radius = this._shownRadius;

    // Quarter resolution: scaling it back up softens the shadow edges for free.
    const q = 0.25;
    const w = Math.ceil(this.canvas.width * q);
    const h = Math.ceil(this.canvas.height * q);
    if (!this._fog) this._fog = document.createElement("canvas");
    if (this._fog.width !== w || this._fog.height !== h) {
      this._fog.width = w;
      this._fog.height = h;
    }
    const fctx = this._fog.getContext("2d");
    if (!fctx) return;
    const s = view.scale * q;
    const eyeX = own.x;
    const eyeY = own.y;
    fctx.setTransform(1, 0, 0, 1, 0, 0);
    fctx.globalCompositeOperation = "source-over";
    fctx.clearRect(0, 0, w, h);
    fctx.fillStyle = this.lightsOff ? "rgba(3, 4, 12, 0.95)" : "rgba(7, 9, 22, 0.76)";
    fctx.fillRect(0, 0, w, h);
    fctx.setTransform(s, 0, 0, s, -view.x * s, -view.y * s);
    fctx.globalCompositeOperation = "destination-out";
    const g = fctx.createRadialGradient(eyeX, eyeY, 0, eyeX, eyeY, radius);
    g.addColorStop(0, "rgba(0, 0, 0, 1)");
    g.addColorStop(0.72, "rgba(0, 0, 0, 0.97)");
    g.addColorStop(1, "rgba(0, 0, 0, 0)");
    fctx.fillStyle = g;
    fctx.beginPath();
    visibilityPolygon(eyeX, eyeY, radius, this._static.walls, 14).forEach(([x, y], i) => {
      if (i === 0) fctx.moveTo(x, y);
      else fctx.lineTo(x, y);
    });
    fctx.closePath();
    fctx.fill();

    const { ctx } = this;
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.imageSmoothingEnabled = true;
    ctx.drawImage(this._fog, 0, 0, w / q, h / q);
    ctx.restore();
  }

  _drawLavaEdge(ctx, { cssW, cssH }, now) {
    const a = 0.35 + 0.15 * Math.sin(now / 130);
    const g = ctx.createRadialGradient(
      cssW / 2,
      cssH / 2,
      Math.min(cssW, cssH) * 0.35,
      cssW / 2,
      cssH / 2,
      Math.max(cssW, cssH) * 0.62
    );
    g.addColorStop(0, "rgba(255, 90, 20, 0)");
    g.addColorStop(1, `rgba(255, 90, 20, ${a})`);
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, cssW, cssH);
  }

  /** Edge arrows to what is urgent but off screen. */
  _drawPointers(ctx, view, own, now) {
    if (!own) return;
    const targets = [
      ...(this.meltdown?.points || []).map((p) => ({
        x: p.x,
        y: p.y,
        color: p.latched ? "#7bd88f" : "#ffc21f",
      })),
      ...this.activePanels.map((p) => ({ x: p.x, y: p.y, color: "#ff5a4a" })),
    ];
    const k = view.scale / view.dpr;
    const pad = 46;
    // Stay clear of the panels the HUD puts over the canvas.
    const small = view.cssH < 520 || view.cssW < 900;
    const left = small ? pad : 290;
    const right = view.cssW - (small ? 160 : 250);
    const top = this.insetTop + pad;
    const bottom = view.cssH - (small ? pad : 100);
    const ox = clamp((own.x - view.x) * k, left, right);
    const oy = clamp((own.y - view.y) * k, top, bottom);
    for (const t of targets) {
      const sx = (t.x - view.x) * k;
      const sy = (t.y - view.y) * k;
      if (sx > left && sx < right && sy > top && sy < bottom) continue;
      const a = Math.atan2(sy - oy, sx - ox);
      const tx = ((Math.cos(a) > 0 ? right : left) - ox) / Math.cos(a);
      const ty = ((Math.sin(a) > 0 ? bottom : top) - oy) / Math.sin(a);
      const d = Math.min(Math.abs(tx) || 1e9, Math.abs(ty) || 1e9) + Math.sin(now / 170) * 4;
      ctx.save();
      ctx.translate(ox + Math.cos(a) * d, oy + Math.sin(a) * d);
      ctx.rotate(a);
      ctx.beginPath();
      ctx.moveTo(18, 0);
      ctx.lineTo(-10, -13);
      ctx.lineTo(-4, 0);
      ctx.lineTo(-10, 13);
      ctx.closePath();
      ctx.fillStyle = t.color;
      ctx.fill();
      ctx.strokeStyle = "#161b29";
      ctx.lineWidth = 3;
      ctx.lineJoin = "round";
      ctx.stroke();
      ctx.restore();
    }
  }

  /**
   * Top-right minimap: rooms, tasks, broken panels, lava, own position. Other
   * players are never drawn here, not even visible ones.
   */
  _drawMinimap(ctx, view, own, now) {
    const { width: mapW, height: mapH } = this.map.size;
    if (mapW <= 0 || mapH <= 0) return;
    const small = view.cssH < 520 || view.cssW < 700;
    const mw = small ? 116 : 196;
    const mh = (mw * mapH) / mapW;
    const x0 = view.cssW - mw - (small ? 10 : 16);
    const y0 = this.insetTop + (small ? 8 : 14);
    const k = mw / mapW;
    const flooded = new Set(this.meltdown?.floodedRooms || []);

    ctx.save();
    ctx.translate(x0, y0);
    ctx.fillStyle = "rgba(14, 18, 30, 0.88)";
    ctx.fillRect(-5, -5, mw + 10, mh + 10);
    ctx.scale(k, k);
    const here = own
      ? this.map.rooms.find(
          (r) => own.x >= r.x && own.x < r.x + r.width && own.y >= r.y && own.y < r.y + r.height
        )
      : null;
    for (const r of this.map.rooms) {
      ctx.globalAlpha = 1;
      ctx.fillStyle = flooded.has(r.id) ? (now % 700 < 350 ? "#ff7a1a" : "#e8551a") : r.color;
      ctx.fillRect(r.x, r.y, r.width, r.height);
      if (here && here.id === r.id && !flooded.has(r.id)) {
        ctx.fillStyle = "rgba(255, 255, 255, 0.16)";
        ctx.fillRect(r.x, r.y, r.width, r.height);
      }
    }
    ctx.fillStyle = "#0e121e";
    for (const [x1, y1, x2, y2] of this._static.walls) {
      ctx.fillRect(x1 - 8, y1 - 8, x2 - x1 + 16, y2 - y1 + 16);
    }
    const dot = (x, y, r, color) => {
      ctx.beginPath();
      ctx.arc(x, y, r / k, 0, Math.PI * 2);
      ctx.fillStyle = color;
      ctx.fill();
    };
    for (const v of this.vents) {
      if (this.ownTeam === "chaos_agents") dot(v.x, v.y, 2, "#c9a3ff");
    }
    for (const t of this.tasks) {
      if (t.status === "cooldown") continue;
      const mine = this.personalTaskIds.has(t.id);
      dot(t.x, t.y, mine ? 3.4 : 2, mine ? "#ffc21f" : "rgba(230, 236, 250, 0.6)");
    }
    if (now % 600 < 380) for (const p of this.activePanels) dot(p.x, p.y, 4, "#ff5a4a");
    for (const p of this.meltdown?.points || []) {
      dot(p.x, p.y, 5.5, "#161b29");
      dot(p.x, p.y, 4, p.latched ? "#7bd88f" : "#ffc21f");
    }
    if (own) {
      dot(own.x, own.y, 5, "#ffffff");
      dot(own.x, own.y, 3.4, own.color || "#6cc4ff");
    }
    ctx.restore();
    this.minimapBottom = y0 + mh + 5;
  }
}
