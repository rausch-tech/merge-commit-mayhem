// Everything on the map that never changes: floors, furniture, walls. Painted
// once into offscreen tiles and blitted per frame. Two layers, because lava has
// to flow over the floor but around the furniture.

import { drawObject, footprint, isFlat } from "./furniture.js";
import { computeWalls } from "./map-geometry.js";

const TILE = 400; // world px per tile
const MAX_TILES = 72;
const WALL_FACE = 26;
/** Outer wall strip drawn around the map bounds. */
export const MAP_MARGIN = 56;

const FLOORS = [
  { match: /kitchen|break/, paint: paintChecker, a: "#8d7560", b: "#786150", grout: "#5c4838" },
  { match: /server|noc|cooling/, paint: paintPlates, a: "#31435e", b: "#2b3b54", grout: "#1d2a40" },
  { match: /meeting/, paint: paintPlanks, a: "#6b4f58", b: "#5f4650", grout: "#463340" },
  { match: /war/, paint: paintCarpet, a: "#275468", b: "#2c5d73", grout: "#214a5c", target: true },
  {
    match: /basement|archive|legacy/,
    paint: paintConcrete,
    a: "#46543f",
    b: "#3f4c3a",
    grout: "#323d2f",
  },
  {
    match: /corridor|loading/,
    paint: paintConcrete,
    a: "#4a515e",
    b: "#444b57",
    grout: "#353b46",
    stripe: true,
  },
  { match: /reception/, paint: paintPlanks, a: "#66594a", b: "#5b4f42", grout: "#453b31" },
  { match: /.*/, paint: paintCarpet, a: "#47526e", b: "#424c67", grout: "#3a4359" },
];

function floorFor(room) {
  const key = `${room.id} ${room.title}`.toLowerCase();
  return FLOORS.find((f) => f.match.test(key));
}

function noise(x, y) {
  const n = Math.imul(x * 374761393 + y * 668265263, 1274126177);
  return ((n ^ (n >>> 15)) >>> 0) / 4294967296;
}

function eachCell(room, clip, size, fn) {
  const x0 = Math.max(room.x, Math.floor((clip.x - room.x) / size) * size + room.x);
  const y0 = Math.max(room.y, Math.floor((clip.y - room.y) / size) * size + room.y);
  const x1 = Math.min(room.x + room.width, clip.x + clip.w);
  const y1 = Math.min(room.y + room.height, clip.y + clip.h);
  for (let y = y0; y < y1; y += size) {
    for (let x = x0; x < x1; x += size)
      fn(x, y, Math.round((x - room.x) / size), Math.round((y - room.y) / size));
  }
}

function paintCarpet(ctx, room, clip, f) {
  eachCell(room, clip, 80, (x, y, i, j) => {
    ctx.fillStyle = (i + j) % 2 ? f.a : f.b;
    ctx.fillRect(x, y, 80, 80);
    ctx.fillStyle = f.grout;
    for (let k = 0; k < 7; k++) {
      const n = noise(i * 13 + k, j * 7 + k * 3);
      ctx.fillRect(
        x + n * 72,
        y + noise(k + i, j * 5 + k) * 72,
        (i + j) % 2 ? 7 : 2,
        (i + j) % 2 ? 2 : 7
      );
    }
  });
}

function paintChecker(ctx, room, clip, f) {
  eachCell(room, clip, 64, (x, y, i, j) => {
    ctx.fillStyle = (i + j) % 2 ? f.a : f.b;
    ctx.fillRect(x, y, 64, 64);
    ctx.fillStyle = "rgba(255, 240, 215, 0.07)";
    ctx.fillRect(x + 2, y + 2, 60, 3);
    ctx.fillStyle = f.grout;
    ctx.fillRect(x, y, 64, 1.5);
    ctx.fillRect(x, y, 1.5, 64);
  });
}

function paintPlates(ctx, room, clip, f) {
  eachCell(room, clip, 100, (x, y, i, j) => {
    ctx.fillStyle = noise(i, j) > 0.5 ? f.a : f.b;
    ctx.fillRect(x, y, 100, 100);
    ctx.strokeStyle = f.grout;
    ctx.lineWidth = 3;
    ctx.strokeRect(x, y, 100, 100);
    if (noise(i + 9, j + 4) > 0.72) {
      ctx.fillStyle = f.grout;
      for (let r = 0; r < 4; r++)
        for (let c = 0; c < 4; c++) ctx.fillRect(x + 22 + c * 16, y + 24 + r * 16, 8, 5);
    }
    ctx.fillStyle = "rgba(150, 190, 240, 0.25)";
    for (const [dx, dy] of [
      [7, 7],
      [90, 7],
      [7, 90],
      [90, 90],
    ])
      ctx.fillRect(x + dx, y + dy, 3, 3);
  });
}

function paintPlanks(ctx, room, clip, f) {
  eachCell(room, clip, 160, (x, y, i, j) => {
    for (let r = 0; r < 5; r++) {
      const n = noise(i * 3 + r, j * 11 + r);
      ctx.fillStyle = n > 0.5 ? f.a : f.b;
      ctx.fillRect(x, y + r * 32, 160, 32);
      ctx.fillStyle = f.grout;
      ctx.fillRect(x, y + r * 32, 160, 1.5);
      ctx.fillRect(x + ((r * 67 + j * 31) % 160), y + r * 32, 1.5, 32);
      ctx.fillStyle = "rgba(255, 225, 200, 0.045)";
      ctx.fillRect(x + n * 60, y + r * 32 + 10, 80, 2);
    }
  });
}

function paintConcrete(ctx, room, clip, f) {
  eachCell(room, clip, 200, (x, y, i, j) => {
    ctx.fillStyle = noise(i, j) > 0.5 ? f.a : f.b;
    ctx.fillRect(x, y, 200, 200);
    ctx.fillStyle = f.grout;
    ctx.fillRect(x, y, 200, 2);
    ctx.fillRect(x, y, 2, 200);
    for (let k = 0; k < 9; k++) {
      const n = noise(i * 5 + k, j * 3 + k);
      ctx.globalAlpha = 0.25;
      ctx.fillRect(x + n * 190, y + noise(k, i * 7 + j) * 190, 3 + n * 5, 2);
      ctx.globalAlpha = 1;
    }
    if (noise(i + 2, j + 8) > 0.6) {
      ctx.strokeStyle = f.grout;
      ctx.lineWidth = 2;
      ctx.beginPath();
      let cx = x + 40;
      let cy = y + 30;
      ctx.moveTo(cx, cy);
      for (let k = 0; k < 6; k++) {
        cx += 8 + noise(k, i) * 24;
        cy += noise(k + 3, j) * 30;
        ctx.lineTo(cx, cy);
      }
      ctx.stroke();
    }
  });
}

/** Large painted room name plus room specific floor markings. */
function paintMarkings(ctx, room, f) {
  const cx = room.x + room.width / 2;
  const cy = room.y + room.height / 2;
  if (f.target) {
    ctx.strokeStyle = "rgba(255, 194, 31, 0.28)";
    ctx.lineWidth = 12;
    ctx.setLineDash([46, 26]);
    ctx.beginPath();
    ctx.arc(cx, cy, Math.min(room.width, room.height) * 0.24, 0, Math.PI * 2);
    ctx.stroke();
    ctx.setLineDash([]);
  }
  if (f.stripe) {
    ctx.fillStyle = "rgba(255, 194, 31, 0.2)";
    const wide = room.width >= room.height;
    const len = wide ? room.width : room.height;
    for (let d = 60; d < len - 60; d += 130) {
      if (wide) ctx.fillRect(room.x + d, cy - 5, 70, 10);
      else ctx.fillRect(cx - 5, room.y + d, 10, 70);
    }
  }
  const size = Math.min(150, (room.width / Math.max(6, room.title.length)) * 1.5);
  ctx.font = `800 ${Math.round(size)}px "Barlow Condensed", sans-serif`;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillStyle = "rgba(232, 236, 248, 0.11)";
  ctx.fillText(room.title.toUpperCase(), cx, room.y + room.height * (f.stripe ? 0.24 : 0.36));
}

function overlaps(clip, x, y, w, h) {
  return x < clip.x + clip.w && x + w > clip.x && y < clip.y + clip.h && y + h > clip.y;
}

export class StaticLayer {
  constructor() {
    this.map = null;
    this.walls = [];
    this._faces = [];
    this._tiles = new Map();
    this._scale = 0;
  }

  setMap(map) {
    this.map = map;
    this._tiles.clear();
    if (!map) {
      this.walls = [];
      this._faces = [];
      return;
    }
    this.walls = computeWalls(map);
    const { width, height } = map.size;
    const m = MAP_MARGIN;
    const outer = [
      [-m, -m, width + m, -WALL_FACE],
      [-m, height, width + m, height + m],
      [-m, -m, 0, height + m],
      [width, -m, width + m, height + m],
    ];
    this._outer = outer;
    // Horizontal walls show their front to the room below them.
    this._faces = [
      [0, -WALL_FACE, width, 0],
      ...this.walls
        .filter(([x1, y1, x2, y2]) => x2 - x1 >= y2 - y1)
        .map(([x1, , x2, y2]) => [x1, y2, x2, y2 + WALL_FACE]),
    ];
    // Back to front, flat pieces first, small desk items on top of desks.
    this._objects = [...(map.mapObjects || [])].sort((p, q) => rank(p) - rank(q) || p.y - q.y);
  }

  /** Drop cached tiles, e.g. once the web fonts have arrived. */
  invalidate() {
    this._tiles.clear();
  }

  drawFloor(ctx, view) {
    this._blit(ctx, view, "floor");
  }

  drawProps(ctx, view) {
    this._blit(ctx, view, "props");
  }

  /** `view` = {x, y, w, h} in world px plus `scale` in device px per world px. */
  _blit(ctx, view, layer) {
    if (!this.map) return;
    if (view.scale !== this._scale) {
      this._tiles.clear();
      this._scale = view.scale;
    }
    const x0 = Math.floor(view.x / TILE);
    const y0 = Math.floor(view.y / TILE);
    const x1 = Math.floor((view.x + view.w) / TILE);
    const y1 = Math.floor((view.y + view.h) / TILE);
    for (let ty = y0; ty <= y1; ty++) {
      for (let tx = x0; tx <= x1; tx++) {
        const tile = this._tile(layer, tx, ty);
        if (tile) ctx.drawImage(tile, tx * TILE, ty * TILE, TILE, TILE);
      }
    }
  }

  _tile(layer, tx, ty) {
    const key = `${layer}:${tx}:${ty}`;
    const cached = this._tiles.get(key);
    if (cached) {
      // Re-insert: Map order doubles as the LRU order.
      this._tiles.delete(key);
      this._tiles.set(key, cached);
      return cached;
    }
    const px = Math.max(1, Math.round(TILE * this._scale));
    const canvas = document.createElement("canvas");
    canvas.width = px;
    canvas.height = px;
    const ctx = canvas.getContext("2d");
    if (!ctx) return null;
    ctx.scale(px / TILE, px / TILE);
    ctx.translate(-tx * TILE, -ty * TILE);
    this.paint(ctx, layer, { x: tx * TILE, y: ty * TILE, w: TILE, h: TILE });
    this._tiles.set(key, canvas);
    if (this._tiles.size > MAX_TILES) this._tiles.delete(this._tiles.keys().next().value);
    return canvas;
  }

  /** Paint one layer, limited to what touches `clip`. */
  paint(ctx, layer, clip) {
    if (layer === "floor") this._paintFloor(ctx, clip);
    else this._paintProps(ctx, clip);
  }

  _paintFloor(ctx, clip) {
    ctx.fillStyle = "#12151f";
    ctx.fillRect(clip.x, clip.y, clip.w, clip.h);
    for (const room of this.map.rooms) {
      if (!overlaps(clip, room.x, room.y, room.width, room.height)) continue;
      ctx.save();
      ctx.beginPath();
      ctx.rect(room.x, room.y, room.width, room.height);
      ctx.clip();
      const f = floorFor(room);
      f.paint(ctx, room, clip, f);
      paintMarkings(ctx, room, f);
      // Darker towards the walls, so a big room still reads as a room.
      const r = Math.max(room.width, room.height) * 0.75;
      const cx = room.x + room.width / 2;
      const cy = room.y + room.height / 2;
      const g = ctx.createRadialGradient(cx, cy, r * 0.35, cx, cy, r);
      g.addColorStop(0, "rgba(6, 8, 18, 0)");
      g.addColorStop(1, "rgba(6, 8, 18, 0.42)");
      ctx.fillStyle = g;
      ctx.fillRect(room.x, room.y, room.width, room.height);
      ctx.restore();
    }
    for (const door of this.map.doors || []) this._paintDoorway(ctx, door);
    for (const o of this._objects) if (isFlat(o.kind)) this._paintObject(ctx, o, clip);
  }

  _paintDoorway(ctx, door) {
    const a = this.map.rooms.find((r) => r.id === door.betweenRoomA);
    const b = this.map.rooms.find((r) => r.id === door.betweenRoomB);
    if (!a || !b) return;
    const half = (door.width ?? 240) / 2;
    const vertical = a.x + a.width === b.x || b.x + b.width === a.x;
    const edge = vertical ? Math.max(a.x, b.x) : Math.max(a.y, b.y);
    ctx.fillStyle = "#2a3040";
    if (vertical) ctx.fillRect(edge - 14, door.position - half, 28, half * 2);
    else ctx.fillRect(door.position - half, edge - 14, half * 2, 28);
    ctx.fillStyle = "rgba(255, 194, 31, 0.5)";
    for (let d = -half + 6; d < half - 10; d += 24) {
      if (vertical) {
        ctx.fillRect(edge - 12, door.position + d, 3, 12);
        ctx.fillRect(edge + 9, door.position + d, 3, 12);
      } else {
        ctx.fillRect(door.position + d, edge - 12, 12, 3);
        ctx.fillRect(door.position + d, edge + 9, 12, 3);
      }
    }
  }

  _paintObject(ctx, o, clip) {
    const [x, y, w, h] = footprint(o);
    // Glows reach far beyond the footprint.
    if (overlaps(clip, x - 130, y - 130, w + 260, h + 260)) drawObject(ctx, o);
  }

  _paintProps(ctx, clip) {
    for (const [x1, y1, x2, y2] of this._faces) {
      if (!overlaps(clip, x1, y1, x2 - x1, y2 - y1 + 24)) continue;
      this._paintFace(ctx, x1, y1, x2 - x1, y2 - y1);
    }
    for (const o of this._objects) if (!isFlat(o.kind)) this._paintObject(ctx, o, clip);
    ctx.fillStyle = "#1a1e2a";
    for (const [x1, y1, x2, y2] of this._outer) ctx.fillRect(x1, y1, x2 - x1, y2 - y1);
    const { width, height } = this.map.size;
    ctx.strokeStyle = "#8e97a8";
    ctx.lineWidth = 5;
    ctx.strokeRect(-3, -WALL_FACE - 3, width + 6, height + WALL_FACE + 6);
    for (const [x1, y1, x2, y2] of this.walls) {
      if (!overlaps(clip, x1 - 8, y1 - 8, x2 - x1 + 16, y2 - y1 + 16)) continue;
      ctx.fillStyle = "rgba(4, 6, 14, 0.35)";
      if (y2 - y1 > x2 - x1) ctx.fillRect(x2, y1, 9, y2 - y1);
      ctx.fillStyle = "#8e97a8";
      ctx.fillRect(x1, y1, x2 - x1, y2 - y1);
      ctx.fillStyle = "#b7bfcd";
      ctx.fillRect(x1 + 3, y1 + 3, x2 - x1 - 6, y2 - y1 - 6);
      ctx.strokeStyle = "#1a1e2a";
      ctx.lineWidth = 2;
      ctx.strokeRect(x1, y1, x2 - x1, y2 - y1);
    }
  }

  _paintFace(ctx, x, y, w, h) {
    const g = ctx.createLinearGradient(0, y, 0, y + h);
    g.addColorStop(0, "#6a7388");
    g.addColorStop(1, "#4b5367");
    ctx.fillStyle = g;
    ctx.fillRect(x, y, w, h);
    ctx.fillStyle = "#232836";
    ctx.fillRect(x, y + h - 4, w, 4);
    ctx.fillStyle = "rgba(4, 6, 14, 0.3)";
    ctx.fillRect(x, y + h, w, 12);
    // Posters, windows and sockets along the wall, seeded by position.
    for (let d = 70; d < w - 90; d += 150) {
      const n = noise(Math.round(x + d), Math.round(y));
      if (n < 0.3) continue;
      const px = x + d + n * 40;
      if (n < 0.55) {
        ctx.fillStyle = "#161c2c";
        ctx.fillRect(px, y + 3, 62, 16);
        ctx.fillStyle = "#33507c";
        ctx.fillRect(px + 2, y + 5, 28, 12);
        ctx.fillRect(px + 32, y + 5, 28, 12);
        ctx.fillStyle = "#ffd98a";
        for (let k = 0; k < 6; k++)
          if (noise(k, Math.round(px)) > 0.5) ctx.fillRect(px + 5 + k * 9, y + 12, 3, 3);
      } else if (n < 0.8) {
        ctx.fillStyle = "#e9e4d6";
        ctx.fillRect(px, y + 4, 24, 16);
        ctx.fillStyle = n < 0.68 ? "#d3262c" : "#2f7f9c";
        ctx.fillRect(px + 3, y + 7, 18, 5);
        ctx.fillStyle = "rgba(30, 30, 40, 0.5)";
        ctx.fillRect(px + 3, y + 14, 14, 2);
      } else {
        ctx.fillStyle = "#39d98a";
        ctx.fillRect(px, y + 6, 34, 11);
        ctx.fillStyle = "#0e2a1c";
        ctx.fillRect(px + 5, y + 10, 16, 3);
        ctx.fillRect(px + 24, y + 9, 5, 5);
      }
    }
  }
}

const SMALL = new Set(["monitor", "keyboard", "mug", "lamp_desk"]);

function rank(o) {
  if (isFlat(o.kind)) return 0;
  return SMALL.has(o.kind) ? 2 : 1;
}
