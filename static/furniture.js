// Drawn furniture per MapObject kind. Every piece stays inside its server-side
// footprint (map_object_aabb), so what you see is what you bump into.

import { kindBrowser2d } from "./kinds.js";

const OUTLINE = "rgba(12, 14, 22, 0.85)";

function hash(text) {
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 16777619);
  return h >>> 0;
}

function rounded(ctx, x, y, w, h, r) {
  const k = Math.min(r, w / 2, h / 2);
  ctx.beginPath();
  ctx.moveTo(x + k, y);
  ctx.arcTo(x + w, y, x + w, y + h, k);
  ctx.arcTo(x + w, y + h, x, y + h, k);
  ctx.arcTo(x, y + h, x, y, k);
  ctx.arcTo(x, y, x + w, y, k);
  ctx.closePath();
}

function fillRounded(ctx, x, y, w, h, r, fill) {
  rounded(ctx, x, y, w, h, r);
  ctx.fillStyle = fill;
  ctx.fill();
}

function glow(ctx, x, y, r, color) {
  const g = ctx.createRadialGradient(x, y, 0, x, y, r);
  g.addColorStop(0, color);
  g.addColorStop(1, "rgba(0, 0, 0, 0)");
  ctx.save();
  ctx.globalCompositeOperation = "lighter";
  ctx.fillStyle = g;
  ctx.fillRect(x - r, y - r, r * 2, r * 2);
  ctx.restore();
}

/** A box seen from above and slightly from the front: top plate plus front face. */
function box(ctx, x, y, w, h, { lift, top, front, edge, radius = 4 }) {
  ctx.fillStyle = "rgba(4, 6, 14, 0.34)";
  rounded(ctx, x + 4, y + 8, w, h, radius + 2);
  ctx.fill();
  fillRounded(ctx, x, y, w, h, radius, front);
  ctx.strokeStyle = OUTLINE;
  ctx.lineWidth = 2;
  ctx.stroke();
  fillRounded(ctx, x + 1, y + 1, w - 2, h - lift - 1, radius, top);
  if (edge) {
    ctx.fillStyle = edge;
    ctx.fillRect(x + 3, y + h - lift - 3, w - 6, 2);
  }
}

function screen(ctx, x, y, w, h, tint, lines = 4) {
  fillRounded(ctx, x, y, w, h, 3, "#0b0f18");
  ctx.fillStyle = tint;
  ctx.globalAlpha *= 0.28;
  ctx.fillRect(x + 2, y + 2, w - 4, h - 4);
  ctx.globalAlpha /= 0.28;
  const step = (h - 6) / lines;
  for (let i = 0; i < lines; i++) {
    ctx.fillStyle = i % 3 === 1 ? "#f2c14e" : tint;
    ctx.fillRect(
      x + 5 + (i % 2) * 4,
      y + 4 + i * step,
      (w - 14) * (0.35 + ((i * 37) % 55) / 100),
      2
    );
  }
}

function deskTop(ctx, o, x, y, w, h) {
  box(ctx, x, y, w, h, { lift: 13, top: "#a9764a", front: "#6a4529", edge: "#c99663" });
  ctx.strokeStyle = "rgba(70, 40, 18, 0.35)";
  ctx.lineWidth = 1;
  for (let i = 1; i < 3; i++) {
    ctx.beginPath();
    ctx.moveTo(x + 6, y + (i * (h - 13)) / 3);
    ctx.lineTo(x + w - 6, y + (i * (h - 13)) / 3 + 1);
    ctx.stroke();
  }
  // Drawer front.
  ctx.fillStyle = "rgba(0, 0, 0, 0.25)";
  ctx.fillRect(x + w - 34, y + h - 10, 26, 6);
  if (w < 60 || h < 40) return;
  const seed = hash(String(o.id || ""));
  // Loose papers and a sticky note; the seed keeps every desk different.
  ctx.save();
  ctx.translate(x + 20 + (seed % 9), y + 20);
  ctx.rotate(((seed % 21) - 10) / 40);
  ctx.fillStyle = "#e9e4d6";
  ctx.fillRect(-9, -11, 18, 23);
  ctx.fillStyle = "rgba(40, 50, 70, 0.4)";
  for (let i = 0; i < 4; i++) ctx.fillRect(-6, -7 + i * 5, 12 - (i % 2) * 4, 1.5);
  ctx.restore();
  ctx.fillStyle = seed % 2 ? "#f2c14e" : "#7fd1c7";
  ctx.fillRect(x + w - 22, y + 8 + (seed % 5), 10, 10);
}

function chair(ctx, x, y, w, h, seat, back) {
  const r = Math.min(w, h) * 0.36;
  ctx.fillStyle = "rgba(4, 6, 14, 0.3)";
  ctx.beginPath();
  ctx.arc(x + 3, y + 5, r + 2, 0, Math.PI * 2);
  ctx.fill();
  fillRounded(ctx, x - r, y - r, r * 2, r * 1.8, 8, seat);
  ctx.strokeStyle = OUTLINE;
  ctx.lineWidth = 2;
  ctx.stroke();
  fillRounded(ctx, x - r * 1.05, y + r * 0.45, r * 2.1, r * 0.75, 7, back);
  ctx.stroke();
}

function counter(ctx, x, y, w, h) {
  box(ctx, x, y, w, h, { lift: 20, top: "#cfd3d4", front: "#7b4f31", edge: "#eef0ee" });
  ctx.fillStyle = "rgba(20, 12, 6, 0.4)";
  const doors = Math.max(1, Math.round(w / 60));
  for (let i = 1; i < doors; i++) ctx.fillRect(x + (i * w) / doors, y + h - 17, 2, 15);
  ctx.fillStyle = "#e3c18f";
  for (let i = 0; i < doors; i++)
    ctx.fillRect(x + ((i + 0.5) * w) / doors - 6, y + h - 13, 12, 2.5);
}

const DRAW = {
  desk: deskTop,
  desk_large: deskTop,
  desk_decorated(ctx, o, x, y, w, h) {
    deskTop(ctx, o, x, y, w, h);
    ctx.fillStyle = "#4f9d5b";
    ctx.beginPath();
    ctx.arc(x + w - 16, y + h - 28, 6, 0, Math.PI * 2);
    ctx.fill();
  },
  chair_desk: (ctx, o, x, y, w, h) => chair(ctx, x + w / 2, y + h / 2, w, h, "#39435c", "#526083"),
  chair_meeting: (ctx, o, x, y, w, h) =>
    chair(ctx, x + w / 2, y + h / 2, w, h, "#5b3f78", "#7c5aa0"),
  chair_stool(ctx, o, x, y, w, h) {
    const r = Math.min(w, h) * 0.3;
    ctx.fillStyle = "rgba(4, 6, 14, 0.3)";
    ctx.beginPath();
    ctx.arc(x + w / 2 + 3, y + h / 2 + 5, r, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = "#c2683a";
    ctx.beginPath();
    ctx.arc(x + w / 2, y + h / 2, r, 0, Math.PI * 2);
    ctx.fill();
    ctx.strokeStyle = OUTLINE;
    ctx.lineWidth = 2;
    ctx.stroke();
    ctx.strokeStyle = "rgba(255, 220, 180, 0.35)";
    ctx.beginPath();
    ctx.arc(x + w / 2, y + h / 2, r * 0.6, 0, Math.PI * 2);
    ctx.stroke();
  },
  monitor(ctx, o, x, y, w, h) {
    const mw = Math.min(w, 58);
    const mh = Math.min(34, mw * 0.6);
    const mx = x + (w - mw) / 2;
    const my = y + h / 2 - mh / 2 - 3;
    glow(ctx, mx + mw / 2, my + mh + 6, 62, "rgba(66, 140, 220, 0.32)");
    ctx.fillStyle = "#171b26";
    ctx.fillRect(mx + mw / 2 - 5, my + mh, 10, 5);
    ctx.fillRect(mx + mw / 2 - 11, my + mh + 4, 22, 3);
    fillRounded(ctx, mx - 2, my - 2, mw + 4, mh + 4, 4, "#1b202d");
    screen(ctx, mx, my, mw, mh, "#63b8ff", 5);
  },
  keyboard(ctx, o, x, y, w, h) {
    fillRounded(ctx, x + 2, y + 2, w - 4, h - 4, 3, "#232a3a");
    ctx.fillStyle = "#6d7a94";
    for (let r = 0; r < 3; r++)
      for (let c = 0; c < 9; c++)
        ctx.fillRect(x + 5 + (c * (w - 10)) / 9, y + 4 + (r * (h - 8)) / 3, (w - 10) / 9 - 1, 3);
  },
  mug(ctx, o, x, y, w, h) {
    const cx = x + w / 2;
    const cy = y + h / 2;
    ctx.strokeStyle = "#e9e4d6";
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.arc(cx + 6, cy, 3.5, 0, Math.PI * 2);
    ctx.stroke();
    ctx.fillStyle = "#e9e4d6";
    ctx.beginPath();
    ctx.arc(cx, cy, 6.5, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = "#4b2a14";
    ctx.beginPath();
    ctx.arc(cx, cy, 4.5, 0, Math.PI * 2);
    ctx.fill();
  },
  lamp_desk(ctx, o, x, y, w, h) {
    const cx = x + w / 2;
    const cy = y + h / 2;
    glow(ctx, cx, cy + 10, 110, "rgba(255, 176, 74, 0.42)");
    ctx.fillStyle = "#20242f";
    ctx.beginPath();
    ctx.arc(cx, cy + 5, 7, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = "#ffd27a";
    ctx.beginPath();
    ctx.arc(cx, cy - 3, 8, Math.PI, 0);
    ctx.closePath();
    ctx.fill();
  },
  server_rack(ctx, o, x, y, w, h) {
    const face = h * 0.66;
    glow(ctx, x + w / 2, y + h + 6, 92, "rgba(40, 190, 230, 0.26)");
    box(ctx, x, y, w, h, { lift: face, top: "#3a4458", front: "#141a28", edge: "#55627e" });
    ctx.fillStyle = "rgba(0, 0, 0, 0.35)";
    for (let i = 0; i < 4; i++) ctx.fillRect(x + 10, y + 7 + i * 6, w - 20, 2.5);
    const units = Math.max(3, Math.floor(face / 11));
    const seed = hash(String(o.id || ""));
    for (let i = 0; i < units; i++) {
      const uy = y + h - face + 3 + (i * (face - 6)) / units;
      ctx.fillStyle = i % 2 ? "#1f2839" : "#263147";
      ctx.fillRect(x + 6, uy, w - 12, (face - 6) / units - 2);
      const bad = (seed >> i) % 7 === 0;
      ctx.fillStyle = bad ? "#ff5a3c" : "#4be08a";
      ctx.fillRect(x + 10, uy + 2, 4, 3);
      ctx.fillStyle = "#3cc7f0";
      for (let k = 0; k < 3; k++)
        if ((seed >> (i + k)) & 1) ctx.fillRect(x + 18 + k * 7, uy + 2, 4, 3);
      ctx.fillStyle = "rgba(140, 160, 200, 0.25)";
      ctx.fillRect(x + w - 32, uy + 2, 20, 3);
    }
  },
  monitoring_panel(ctx, o, x, y, w, h) {
    glow(ctx, x + w / 2, y + h, w * 0.75, "rgba(40, 170, 230, 0.3)");
    box(ctx, x, y, w, h, { lift: h - 10, top: "#33405a", front: "#1a2233", edge: "#4d5f85" });
    const n = Math.max(1, Math.round(w / 66));
    const sw = (w - 8 - (n - 1) * 5) / n;
    for (let i = 0; i < n; i++) {
      const sx = x + 4 + i * (sw + 5);
      fillRounded(ctx, sx, y + 12, sw, h - 18, 3, "#07131d");
      ctx.strokeStyle = i % 3 === 1 ? "#ff7a45" : "#35d0ba";
      ctx.lineWidth = 2;
      ctx.beginPath();
      for (let k = 0; k <= 6; k++) {
        const px = sx + 5 + (k * (sw - 10)) / 6;
        const py = y + h / 2 + 3 + Math.sin(k * 1.9 + i * 2) * (h - 30) * 0.4;
        if (k === 0) ctx.moveTo(px, py);
        else ctx.lineTo(px, py);
      }
      ctx.stroke();
    }
  },
  cabinet(ctx, o, x, y, w, h) {
    box(ctx, x, y, w, h, { lift: h * 0.6, top: "#7d8798", front: "#565f70", edge: "#a5afc0" });
    ctx.fillStyle = "rgba(0, 0, 0, 0.35)";
    ctx.fillRect(x + 4, y + h * 0.68, w - 8, 2);
    ctx.fillStyle = "#c9d1de";
    ctx.fillRect(x + w / 2 - 8, y + h * 0.52, 16, 3);
    ctx.fillRect(x + w / 2 - 8, y + h * 0.82, 16, 3);
  },
  meeting_table(ctx, o, x, y, w, h) {
    box(ctx, x, y, w, h, {
      lift: 15,
      top: "#8a5b3b",
      front: "#53331f",
      edge: "#b07d54",
      radius: 22,
    });
    const n = Math.max(2, Math.floor(w / 130));
    for (let i = 0; i < n; i++) {
      const px = x + ((i + 0.5) * w) / n;
      ctx.fillStyle = "#e9e4d6";
      ctx.fillRect(px - 26, y + 16, 20, 14);
      fillRounded(ctx, px + 2, y + h / 2 - 12, 30, 20, 3, "#232a3a");
      ctx.fillStyle = "#6db7f2";
      ctx.fillRect(px + 5, y + h / 2 - 9, 24, 12);
    }
  },
  presentation_screen(ctx, o, x, y, w, h) {
    glow(ctx, x + w / 2, y + h + 10, w * 0.5, "rgba(140, 120, 255, 0.26)");
    fillRounded(ctx, x, y - 6, w, h + 8, 4, "#1a1e2b");
    ctx.fillStyle = "#e8e6f4";
    ctx.fillRect(x + 4, y - 2, w - 8, h);
    const bars = Math.floor((w - 40) / 16);
    for (let i = 0; i < bars; i++) {
      const bh = (h - 8) * (0.25 + ((i * 53) % 70) / 100);
      ctx.fillStyle = i === bars - 2 ? "#d3262c" : "#6a5bd0";
      ctx.fillRect(x + 14 + i * 16, y + h - 6 - bh, 9, bh);
    }
  },
  kitchen_counter: (ctx, o, x, y, w, h) => counter(ctx, x, y, w, h),
  kitchen_corner: (ctx, o, x, y, w, h) => counter(ctx, x, y, w, h),
  kitchen_sink(ctx, o, x, y, w, h) {
    counter(ctx, x, y, w, h);
    fillRounded(ctx, x + w * 0.2, y + 12, w * 0.6, h - 44, 6, "#8b969d");
    fillRounded(ctx, x + w * 0.2 + 4, y + 16, w * 0.6 - 8, h - 52, 5, "#5d6970");
    ctx.fillStyle = "#e8edf0";
    ctx.fillRect(x + w / 2 - 2, y + 4, 5, 18);
  },
  coffee_machine(ctx, o, x, y, w, h) {
    glow(ctx, x + w / 2, y + h * 0.7, 95, "rgba(255, 140, 50, 0.3)");
    box(ctx, x + 6, y + 4, w - 12, h - 8, {
      lift: h * 0.6,
      top: "#c33b2e",
      front: "#7d2019",
      edge: "#ff8a6e",
      radius: 6,
    });
    fillRounded(ctx, x + 16, y + h * 0.45, w - 32, h * 0.38, 4, "#1b1412");
    ctx.fillStyle = "#e9e4d6";
    ctx.fillRect(x + w / 2 - 8, y + h * 0.66, 16, 12);
    ctx.fillStyle = "#6b3a1a";
    ctx.fillRect(x + w / 2 - 1.5, y + h * 0.5, 3, 12);
    ctx.fillStyle = "#ffcf5a";
    for (let i = 0; i < 3; i++) ctx.fillRect(x + 20 + i * 9, y + h * 0.38, 5, 4);
  },
  fridge(ctx, o, x, y, w, h) {
    box(ctx, x, y, w, h, {
      lift: h * 0.7,
      top: "#eef1f2",
      front: "#c3ccd2",
      edge: "#ffffff",
      radius: 8,
    });
    ctx.fillStyle = "rgba(60, 72, 84, 0.5)";
    ctx.fillRect(x + 4, y + h * 0.56, w - 8, 2);
    ctx.fillStyle = "#7f8b95";
    ctx.fillRect(x + w - 18, y + h * 0.36, 5, 20);
    ctx.fillRect(x + w - 18, y + h * 0.62, 5, 24);
    ctx.fillStyle = "#f2c14e";
    ctx.fillRect(x + 18, y + h * 0.66, 16, 16);
    ctx.fillStyle = "#e9785c";
    ctx.fillRect(x + 40, y + h * 0.7, 14, 14);
  },
  plant_cactus(ctx, o, x, y, w, h) {
    const cx = x + w / 2;
    const cy = y + h / 2;
    const r = Math.min(w, h) * 0.42;
    ctx.fillStyle = "rgba(4, 6, 14, 0.3)";
    ctx.beginPath();
    ctx.arc(cx + 4, cy + 7, r * 0.8, 0, Math.PI * 2);
    ctx.fill();
    fillRounded(ctx, cx - r * 0.45, cy + r * 0.1, r * 0.9, r * 0.8, 4, "#b8603a");
    const leaves = 9;
    for (let i = 0; i < leaves; i++) {
      const a = (i / leaves) * Math.PI * 2 + 0.3;
      ctx.save();
      ctx.translate(cx, cy - r * 0.1);
      ctx.rotate(a);
      ctx.fillStyle = i % 2 ? "#3f8f50" : "#57b367";
      ctx.beginPath();
      ctx.moveTo(0, -r * 0.14);
      ctx.quadraticCurveTo(r * 0.6, -r * 0.42, r, 0);
      ctx.quadraticCurveTo(r * 0.6, r * 0.42, 0, r * 0.14);
      ctx.closePath();
      ctx.fill();
      ctx.restore();
    }
  },
  picture_frame(ctx, o, x, y, w, h) {
    const seed = hash(String(o.id || ""));
    fillRounded(ctx, x, y, w, h, 2, "#d9b36c");
    ctx.fillStyle = ["#355f7a", "#7a3550", "#4a6b3a", "#6a4a86"][seed % 4];
    ctx.fillRect(x + 4, y + 4, w - 8, h - 8);
    ctx.fillStyle = "rgba(255, 236, 190, 0.8)";
    ctx.fillRect(x + w * 0.3, y + h * 0.35, w * 0.4, h * 0.3);
  },
  rug(ctx, o, x, y, w, h) {
    const seed = hash(String(o.id || ""));
    const [base, line] = [
      ["#7a2f3b", "#e0a45c"],
      ["#2f5a73", "#9fd3d8"],
      ["#4d3a73", "#d6b8f0"],
    ][seed % 3];
    fillRounded(ctx, x, y, w, h, 6, base);
    ctx.strokeStyle = line;
    ctx.lineWidth = 3;
    rounded(ctx, x + 9, y + 9, w - 18, h - 18, 4);
    ctx.stroke();
    ctx.fillStyle = line;
    ctx.save();
    ctx.translate(x + w / 2, y + h / 2);
    ctx.rotate(Math.PI / 4);
    const d = Math.min(w, h) * 0.24;
    ctx.fillRect(-d / 2, -d / 2, d, d);
    ctx.restore();
  },
  crate(ctx, o, x, y, w, h) {
    box(ctx, x, y, w, h, {
      lift: h * 0.36,
      top: "#b98a4f",
      front: "#80592d",
      edge: "#dcb277",
      radius: 3,
    });
    ctx.strokeStyle = "rgba(60, 36, 12, 0.6)";
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.moveTo(x + 6, y + 6);
    ctx.lineTo(x + w - 6, y + h * 0.64 - 6);
    ctx.moveTo(x + w - 6, y + 6);
    ctx.lineTo(x + 6, y + h * 0.64 - 6);
    ctx.stroke();
    ctx.fillStyle = "rgba(20, 10, 0, 0.45)";
    ctx.fillRect(x + w * 0.25, y + h * 0.76, w * 0.5, 5);
  },
  old_workstation(ctx, o, x, y, w, h) {
    glow(ctx, x + w / 2, y + h * 0.6, 90, "rgba(90, 230, 110, 0.3)");
    box(ctx, x, y, w, h, { lift: 13, top: "#6d6a58", front: "#434134", edge: "#8d8a74" });
    fillRounded(ctx, x + w / 2 - 26, y - 8, 52, 38, 5, "#cbbf9c");
    ctx.strokeStyle = OUTLINE;
    ctx.lineWidth = 2;
    ctx.stroke();
    screen(ctx, x + w / 2 - 20, y - 3, 40, 26, "#6bf08a", 4);
    fillRounded(ctx, x + w / 2 - 24, y + 33, 48, 10, 2, "#b4a985");
  },
};

/** Kinds that lie flat or have a clear front and therefore really rotate. */
const ROTATES = new Set(["chair_desk", "chair_meeting", "keyboard", "picture_frame", "rug"]);

export function isFlat(kind) {
  return kind === "rug";
}

export function hasDrawing(kind) {
  return Object.prototype.hasOwnProperty.call(DRAW, kind);
}

/** Server-side footprint of an object: [x, y, w, h], top-left based. */
export function footprint(o) {
  const swap = o.rotation === 90 || o.rotation === 270;
  const w = (swap ? o.height : o.width) ?? 0;
  const h = (swap ? o.width : o.height) ?? 0;
  return [(o.x ?? 0) - w / 2, (o.y ?? 0) - h / 2, w, h];
}

export function drawObject(ctx, o) {
  const [x, y, w, h] = footprint(o);
  if (w <= 0 || h <= 0) return;
  const draw = hasDrawing(o.kind) ? DRAW[o.kind] : null;
  ctx.save();
  if (!draw) {
    // Unknown kind: neutral block with its name, so new registry entries show up.
    const hint = kindBrowser2d(o.kind);
    fillRounded(ctx, x, y, w, h, 4, hint?.fill ?? "#475569");
    ctx.strokeStyle = OUTLINE;
    ctx.lineWidth = 2;
    ctx.stroke();
    const label = hint ? hint.label : o.kind;
    if (label && Math.min(w, h) >= 30) {
      ctx.fillStyle = "rgba(255, 255, 255, 0.85)";
      ctx.font = '600 12px "Barlow", sans-serif';
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(label, x + w / 2, y + h / 2);
    }
  } else if (ROTATES.has(o.kind) && o.rotation) {
    ctx.translate(o.x, o.y);
    ctx.rotate((o.rotation * Math.PI) / 180);
    draw(ctx, o, -o.width / 2, -o.height / 2, o.width, o.height);
  } else {
    draw(ctx, o, x, y, w, h);
  }
  ctx.restore();
}
