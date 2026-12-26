// Smooths the 20 Hz snapshots: entities are drawn slightly in the past,
// between the two snapshots that surround the render time.

export const DEFAULT_DELAY_MS = 90;
// Anything faster than this per snapshot is a teleport (vent, meeting circle).
const TELEPORT_PX = 90;
const MAX_SNAPSHOTS = 12;

export class SnapshotBuffer {
  constructor(delayMs = DEFAULT_DELAY_MS) {
    this.delay = delayMs;
    this._snaps = [];
  }

  clear() {
    this._snaps = [];
  }

  push(players, now) {
    const byId = new Map();
    for (const p of players || []) byId.set(p.id, p);
    this._snaps.push({ t: now, byId });
    if (this._snaps.length > MAX_SNAPSHOTS) this._snaps.shift();
  }

  /**
   * Interpolated copies of the players in the newest snapshot, plus
   * `moveX`/`moveY` (px per second) for facing and walk animation. A player who
   * just left the newest snapshot is gone at once: the server says he is out of
   * sight. `ownId` is rendered with half the delay to keep steering tight.
   */
  sample(now, ownId = null) {
    const n = this._snaps.length;
    if (n === 0) return [];
    const latest = this._snaps[n - 1];
    const out = [];
    for (const [id, p] of latest.byId) {
      out.push(this._at(id, p, now - (id === ownId ? this.delay * 0.55 : this.delay)));
    }
    return out;
  }

  _at(id, latestPlayer, t) {
    const snaps = this._snaps;
    const still = (p) => ({ ...latestPlayer, x: p.x, y: p.y, moveX: 0, moveY: 0 });
    let after = latestPlayer;
    for (let i = snaps.length - 2; i >= 0; i--) {
      const a = snaps[i];
      const b = snaps[i + 1];
      const pa = a.byId.get(id);
      if (!pa) return still(after); // just came into sight
      const dx = after.x - pa.x;
      const dy = after.y - pa.y;
      if (dx * dx + dy * dy > TELEPORT_PX * TELEPORT_PX) return still(after);
      if (t >= a.t) {
        const span = Math.max(1, b.t - a.t);
        const k = Math.min(1, (t - a.t) / span);
        const settled = t > b.t + span * 1.5;
        return {
          ...latestPlayer,
          x: pa.x + dx * k,
          y: pa.y + dy * k,
          moveX: settled ? 0 : dx / 0.05,
          moveY: settled ? 0 : dy / 0.05,
        };
      }
      after = pa;
    }
    return still(after);
  }
}
