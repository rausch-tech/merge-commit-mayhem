// Sprite atlases under static/images/2d: downscaled, tightly packed versions of
// the sheets in /images (same art, a tenth of the download).

const ICONS = { sheet: "/static/images/2d/icons.webp", cols: 4, rows: 3 };
const SABOTAGES = { sheet: "/static/images/2d/sabotages.webp", cols: 5, rows: 2 };
const BADGES = { sheet: "/static/images/2d/badges.webp", cols: 5, rows: 2 };
const CHARACTERS = { sheet: "/static/images/2d/characters.webp", cols: 5, rows: 2 };

const at = (atlas, col, row) => ({ ...atlas, col, row });

export const SPRITES = {
  task_fix_unit_tests: at(ICONS, 0, 0),
  task_review_pr: at(ICONS, 1, 0),
  task_refill_coffee: at(ICONS, 2, 0),
  task_calm_legacy_service: at(ICONS, 3, 0),
  task_repair_deployment: at(ICONS, 0, 1),
  task_write_release_notes: at(ICONS, 2, 1),
  task_reduce_scope: at(ICONS, 3, 1),
  task_analyze_logs: at(ICONS, 0, 2),

  sabotage_ci_cd_red: at(SABOTAGES, 0, 0),
  sabotage_coffee_outage: at(SABOTAGES, 1, 0),
  sabotage_mandatory_meeting: at(SABOTAGES, 2, 0),
  sabotage_merge_conflict_storm: at(SABOTAGES, 3, 0),
  sabotage_fake_customer_request: at(SABOTAGES, 4, 0),
  sabotage_flaky_tests: at(SABOTAGES, 1, 1),
  sabotage_comms_outage: at(SABOTAGES, 3, 1),
  sabotage_lights_out: at(ICONS, 1, 1),
  sabotage_prod_meltdown: at(ICONS, 2, 2),

  role_developer: at(BADGES, 0, 0),
  role_devops_engineer: at(BADGES, 1, 0),
  role_vibe_coder: at(BADGES, 4, 0),
  role_rogue_consultant: at(BADGES, 0, 1),
  role_shadow_admin: at(BADGES, 1, 1),
  role_scrum_master: at(BADGES, 2, 1),
  role_caffeine_collector: at(BADGES, 3, 1),
  role_qa_lead: at(BADGES, 4, 1),
};

export const CHARACTER_COUNT = CHARACTERS.cols * CHARACTERS.rows;
for (let i = 0; i < CHARACTER_COUNT; i++) {
  SPRITES[`character_${i}`] = at(CHARACTERS, i % CHARACTERS.cols, Math.floor(i / CHARACTERS.cols));
}

// Mirrors _COLOR_PALETTE in app/game/game_room.py. The figure follows from the
// colour alone, so it never hints at a role.
export const PALETTE = [
  "#4ade80",
  "#3b82f6",
  "#fb923c",
  "#a855f7",
  "#fde047",
  "#ec4899",
  "#67e8f9",
  "#f8fafc",
  "#a8763e",
  "#65a30d",
  "#94a3b8",
  "#f9a8d4",
];

export function characterIndexFor(color) {
  const i = PALETTE.indexOf(color);
  return i < 0 ? 0 : i % CHARACTER_COUNT;
}

/**
 * Compute CSS background-image properties for a sprite key.
 * Apply by setting `el.style.backgroundImage = ...`, etc.
 */
export function spriteCss(key) {
  const s = SPRITES[key];
  if (!s) return null;
  const posX = s.cols > 1 ? (s.col / (s.cols - 1)) * 100 : 0;
  const posY = s.rows > 1 ? (s.row / (s.rows - 1)) * 100 : 0;
  return {
    backgroundImage: `url(${s.sheet})`,
    backgroundSize: `${s.cols * 100}% ${s.rows * 100}%`,
    backgroundPosition: `${posX}% ${posY}%`,
    backgroundRepeat: "no-repeat",
  };
}

/** Apply spriteCss to an element, mutating its style. */
export function applySprite(el, key) {
  const css = spriteCss(key);
  if (!css || !el) return;
  Object.assign(el.style, css);
}

// --- canvas variant (for render.js) ---

const _imageCache = new Map();

export function loadSheet(url) {
  let img = _imageCache.get(url);
  if (!img) {
    img = new Image();
    img.src = url;
    _imageCache.set(url, img);
  }
  return img;
}

export function preloadGameSheets() {
  for (const atlas of [ICONS, CHARACTERS]) loadSheet(atlas.sheet);
}

/** {img, sx, sy, sw, sh} once the sheet is loaded, else null. */
export function spriteSource(key) {
  const s = SPRITES[key];
  if (!s) return null;
  const img = loadSheet(s.sheet);
  if (!img.complete || !img.naturalWidth) return null;
  const sw = img.naturalWidth / s.cols;
  const sh = img.naturalHeight / s.rows;
  return { img, sx: s.col * sw, sy: s.row * sh, sw, sh };
}

/**
 * Draw a sprite centred on (x, y). Returns false while the sheet is loading so
 * the caller can render a fallback.
 */
export function drawSprite(ctx, key, x, y, w, h) {
  const s = spriteSource(key);
  if (!s) return false;
  ctx.drawImage(s.img, s.sx, s.sy, s.sw, s.sh, x - w / 2, y - h / 2, w, h);
  return true;
}
