// Animated lava for the rooms the server reports in `meltdown.floodedRooms`.

const SIZE = 256;
const CELLS = 5;
const ZOOM = 2; // world px per texture px
const FLOOD_MS = 2200;
const DRAIN_MS = 900;
const FLOW_MS = 45; // the flow is slow, 20 updates per second look the same

let _texture = null;

/** Seamless crust texture: dark plates, glowing cracks (tileable Worley noise). */
function buildTexture() {
  const canvas = document.createElement("canvas");
  canvas.width = SIZE;
  canvas.height = SIZE;
  const ctx = canvas.getContext("2d");
  if (!ctx || !ctx.createImageData) return null;
  let seed = 7;
  const rnd = () => ((seed = (seed * 16807) % 2147483647) - 1) / 2147483646;
  const pts = Array.from({ length: CELLS * CELLS }, () => [rnd(), rnd()]);
  const img = ctx.createImageData(SIZE, SIZE);
  const cell = SIZE / CELLS;
  for (let y = 0; y < SIZE; y++) {
    for (let x = 0; x < SIZE; x++) {
      const wx = x + Math.sin((y / SIZE) * Math.PI * 6) * 7;
      const wy = y + Math.sin((x / SIZE) * Math.PI * 4) * 7;
      const cx = Math.floor(wx / cell);
      const cy = Math.floor(wy / cell);
      let d1 = 1e9;
      let d2 = 1e9;
      for (let j = -1; j <= 1; j++) {
        for (let i = -1; i <= 1; i++) {
          const gx = (cx + i + CELLS * 2) % CELLS;
          const gy = (cy + j + CELLS * 2) % CELLS;
          const p = pts[gy * CELLS + gx];
          const dx = (cx + i + p[0]) * cell - wx;
          const dy = (cy + j + p[1]) * cell - wy;
          const d = Math.sqrt(dx * dx + dy * dy);
          if (d < d1) {
            d2 = d1;
            d1 = d;
          } else if (d < d2) d2 = d;
        }
      }
      const heat = Math.max(0, 1 - (d2 - d1) / (cell * 0.5));
      const h = heat * heat;
      const o = (y * SIZE + x) * 4;
      img.data[o] = Math.min(255, 74 + 190 * h);
      img.data[o + 1] = Math.min(255, 14 + 165 * h * h + 26 * h);
      img.data[o + 2] = Math.min(255, 16 + 46 * h * h * h);
      img.data[o + 3] = 255;
    }
  }
  ctx.putImageData(img, 0, 0);
  return canvas;
}

export class Lava {
  constructor() {
    this._rooms = new Map(); // roomId -> {since, until}
    this._flow = null; // one animated tile, repeated over all flooded rooms
    this._pattern = null;
    this._composedAt = -Infinity;
  }

  /** Diff the server's list so new rooms flood in and solved ones drain. */
  setFlooded(ids, now) {
    const wanted = new Set(ids || []);
    for (const id of wanted) {
      const r = this._rooms.get(id);
      if (!r || r.until) this._rooms.set(id, { since: now, until: null });
    }
    for (const [id, r] of this._rooms) {
      if (!wanted.has(id) && !r.until) r.until = now;
      if (r.until && now - r.until > DRAIN_MS) this._rooms.delete(id);
    }
  }

  isEmpty() {
    return this._rooms.size === 0;
  }

  clear() {
    this._rooms.clear();
  }

  draw(ctx, rooms, now, view) {
    if (this._rooms.size === 0) return;
    if (!_texture) _texture = buildTexture();
    if (!_texture) return;
    for (const room of rooms) {
      const r = this._rooms.get(room.id);
      if (!r) continue;
      if (r.until && now - r.until > DRAIN_MS) continue;
      if (
        room.x > view.x + view.w ||
        room.x + room.width < view.x ||
        room.y > view.y + view.h ||
        room.y + room.height < view.y
      )
        continue;
      if (now - this._composedAt > FLOW_MS) this._composeFlow(ctx, now);
      this._drawRoom(ctx, room, r, now);
    }
  }

  _drawRoom(ctx, room, r, now) {
    const cx = room.x + room.width / 2;
    const cy = room.y + room.height / 2;
    const reach = Math.hypot(room.width, room.height) / 2 + 20;
    const grow = Math.min(1, (now - r.since) / FLOOD_MS);
    const radius = reach * (1 - (1 - grow) * (1 - grow));
    ctx.save();
    ctx.beginPath();
    ctx.rect(room.x, room.y, room.width, room.height);
    ctx.clip();
    if (r.until) ctx.globalAlpha = Math.max(0, 1 - (now - r.until) / DRAIN_MS);
    if (grow < 1) {
      ctx.beginPath();
      for (let i = 0; i <= 40; i++) {
        const a = (i / 40) * Math.PI * 2;
        const d =
          radius * (1 + 0.07 * Math.sin(a * 5 + room.x) + 0.04 * Math.sin(a * 11 + now / 180));
        if (i === 0) ctx.moveTo(cx + Math.cos(a) * d, cy + Math.sin(a) * d);
        else ctx.lineTo(cx + Math.cos(a) * d, cy + Math.sin(a) * d);
      }
      ctx.closePath();
      ctx.strokeStyle = "#ffd35a";
      ctx.lineWidth = 14;
      ctx.stroke();
      ctx.clip();
    }
    ctx.save();
    ctx.scale(ZOOM, ZOOM);
    ctx.fillStyle = this._pattern;
    ctx.fillRect(room.x / ZOOM, room.y / ZOOM, room.width / ZOOM, room.height / ZOOM);
    ctx.restore();
    ctx.strokeStyle = "rgba(255, 196, 70, 0.55)";
    ctx.lineWidth = 16;
    ctx.strokeRect(room.x, room.y, room.width, room.height);
    ctx.restore();
  }

  /**
   * Two copies of the crust sliding past each other read as a slow flow. Mixing
   * them in one small tile costs far less than two full-screen fills.
   */
  _composeFlow(ctx, now) {
    this._composedAt = now;
    if (!this._flow) {
      this._flow = document.createElement("canvas");
      this._flow.width = SIZE;
      this._flow.height = SIZE;
    }
    const f = this._flow.getContext("2d");
    f.globalAlpha = 1;
    f.globalCompositeOperation = "copy";
    this._tile(f, now / 170, now / 260);
    f.globalCompositeOperation = "lighter";
    f.globalAlpha = 0.34 + 0.1 * Math.sin(now / 520);
    this._tile(f, -now / 210, now / 130 + SIZE / 2);
    this._pattern = ctx.createPattern(this._flow, "repeat");
  }

  _tile(f, ox, oy) {
    const x = ((ox % SIZE) + SIZE) % SIZE;
    const y = ((oy % SIZE) + SIZE) % SIZE;
    const mode = f.globalCompositeOperation;
    for (const dx of [x - SIZE, x]) {
      for (const dy of [y - SIZE, y]) {
        f.drawImage(_texture, dx, dy);
        // "copy" wipes the canvas on every call, so only the first may use it.
        if (mode === "copy") f.globalCompositeOperation = "source-over";
      }
    }
  }
}
