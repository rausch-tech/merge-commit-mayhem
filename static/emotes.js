// Emote ids are part of the wire contract. The icons are plain 24x24 path data
// so canvas bubbles and DOM buttons share one drawing.

export const EMOTES = [
  {
    id: "thumbs_up",
    label: "Daumen hoch",
    color: "#7bd88f",
    path: "M2 11h4v10H2zM8 21V10.5L12.5 2c1.9.2 2.8 1.6 2.4 3.4L14 9h6.2c1.3 0 2.2 1.2 1.9 2.5l-1.8 7.6c-.3 1.1-1.2 1.9-2.4 1.9z",
  },
  {
    id: "thumbs_down",
    label: "Daumen runter",
    color: "#f26d5b",
    path: "M22 13h-4V3h4zM16 3v10.5L11.5 22c-1.9-.2-2.8-1.6-2.4-3.4L10 15H3.8c-1.3 0-2.2-1.2-1.9-2.5l1.8-7.6C4 3.8 4.9 3 6.1 3z",
  },
  {
    id: "sus",
    label: "Verdächtig",
    color: "#c9a3ff",
    path: "M12 5C6.5 5 2.6 9 1 12c1.6 3 5.5 7 11 7s9.4-4 11-7c-1.6-3-5.5-7-11-7zm0 11.5A4.5 4.5 0 1 1 12 7.5a4.5 4.5 0 0 1 0 9zM12 9.8a2.2 2.2 0 1 0 0 4.4 2.2 2.2 0 0 0 0-4.4z",
  },
  {
    id: "coffee",
    label: "Kaffee",
    color: "#e0a45c",
    path: "M3 8h14v2h2a3.5 3.5 0 0 1 0 7h-2.3A6 6 0 0 1 11 21H9a6 6 0 0 1-6-6zm14 4v3h2a1.5 1.5 0 0 0 0-3zM6 2h2v4H6zm5 0h2v4h-2z",
  },
  {
    id: "fire",
    label: "Es brennt",
    color: "#ff9a2e",
    path: "M12.5 1c.8 3.8 5.9 6.2 5.9 12.3A6.5 6.5 0 0 1 12 20.5 6.5 6.5 0 0 1 5.6 13.9c0-3 1.6-4.9 2.9-6.6.3 1.5.9 2.4 1.9 3C10.3 6.9 10.7 3.5 12.5 1zM12 12.5c-1.3 1.3-2.2 2.2-2.2 3.7a2.2 2.2 0 0 0 4.4 0c0-1.5-1.2-2.3-2.2-3.7z",
  },
  {
    id: "help",
    label: "Hilfe",
    color: "#6cc4ff",
    path: "M10 2h4l-.6 13h-2.8zM10 18h4v4h-4z",
  },
];

const BY_ID = new Map(EMOTES.map((e) => [e.id, e]));

export function emoteById(id) {
  return BY_ID.get(id) || null;
}

const SVG_NS = "http://www.w3.org/2000/svg";

export function emoteSvg(emote) {
  const svg = document.createElementNS(SVG_NS, "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  svg.setAttribute("aria-hidden", "true");
  const path = document.createElementNS(SVG_NS, "path");
  path.setAttribute("d", emote.path);
  path.setAttribute("fill", emote.color);
  path.setAttribute("fill-rule", "evenodd");
  svg.appendChild(path);
  return svg;
}

const _paths = new Map();

/** Draw an emote icon centred on (x, y). No-op where Path2D is missing. */
export function drawEmote(ctx, id, x, y, size) {
  const emote = BY_ID.get(id);
  if (!emote || typeof Path2D === "undefined") return;
  let path = _paths.get(id);
  if (!path) {
    path = new Path2D(emote.path);
    _paths.set(id, path);
  }
  ctx.save();
  ctx.translate(x - size / 2, y - size / 2);
  ctx.scale(size / 24, size / 24);
  ctx.fillStyle = emote.color;
  ctx.fill(path, "evenodd");
  ctx.restore();
}

/**
 * Row of six emote buttons. The digit on each button is its hotkey. On portrait
 * phones the row would cover the playfield, so CSS hides it behind `toggleEl`.
 */
export class EmoteBar {
  constructor(rootEl, onPick, toggleEl = null) {
    this.root = rootEl;
    this.toggle = toggleEl;
    toggleEl?.addEventListener("click", () => this.setOpen(!this.open));
    document.addEventListener("pointerdown", (e) => {
      if (this.open && !rootEl.contains(e.target) && !toggleEl?.contains(e.target)) {
        this.setOpen(false);
      }
    });
    this.buttons = EMOTES.map((emote, i) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "emote-btn";
      btn.title = `${emote.label} (${i + 1})`;
      btn.setAttribute("aria-label", emote.label);
      btn.appendChild(emoteSvg(emote));
      const key = document.createElement("kbd");
      key.textContent = String(i + 1);
      btn.appendChild(key);
      btn.addEventListener("click", () => {
        onPick(emote.id);
        this.setOpen(false);
      });
      rootEl.appendChild(btn);
      return btn;
    });
  }

  get open() {
    return this.root.classList.contains("open");
  }

  setOpen(open) {
    this.root.classList.toggle("open", open);
    this.toggle?.setAttribute("aria-expanded", String(open));
  }

  setVisible(visible) {
    this.root.classList.toggle("hidden", !visible);
    this.toggle?.classList.toggle("hidden", !visible);
    if (!visible) this.setOpen(false);
  }
}
