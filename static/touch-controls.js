// Virtual joystick for touch devices. It drives the same four axes as the
// keyboard and sends the same player_input message. The action buttons are the
// regular on-screen buttons, only styled larger.

const JOYSTICK_DEAD_ZONE = 0.22; // 0..1; below this the axis is considered idle

export class TouchControls {
  constructor(joystickEl, { onMove }) {
    this.joystickEl = joystickEl;
    this.knobEl = joystickEl.querySelector("#touch-joystick-knob");
    this.onMove = onMove;
    this.activeTouchId = null;
    this.axes = { up: false, down: false, left: false, right: false };

    const own = (e) => [...e.changedTouches].find((t) => t.identifier === this.activeTouchId);
    const listen = (type, fn) => joystickEl.addEventListener(type, fn, { passive: false });
    listen("touchstart", (e) => {
      if (this.activeTouchId !== null) return;
      const t = e.changedTouches[0];
      this.activeTouchId = t.identifier;
      this._steer(t.clientX, t.clientY);
      e.preventDefault();
    });
    listen("touchmove", (e) => {
      const t = own(e);
      if (!t) return;
      this._steer(t.clientX, t.clientY);
      e.preventDefault();
    });
    const release = (e) => {
      if (!own(e)) return;
      this.activeTouchId = null;
      this.knobEl.style.transform = "";
      this._emit({ up: false, down: false, left: false, right: false });
      e.preventDefault();
    };
    listen("touchend", release);
    listen("touchcancel", release);
  }

  _steer(touchX, touchY) {
    const rect = this.joystickEl.getBoundingClientRect();
    const r = rect.width / 2;
    let dx = (touchX - rect.left - r) / r;
    let dy = (touchY - rect.top - r) / r;
    const len = Math.hypot(dx, dy);
    if (len > 1) {
      dx /= len;
      dy /= len;
    }
    this.knobEl.style.transform = `translate(${dx * r * 0.65}px, ${dy * r * 0.65}px)`;
    // Diagonals only when both components are clearly meant.
    const zone = Math.max(JOYSTICK_DEAD_ZONE, Math.min(1, len) * 0.38);
    this._emit({ up: dy < -zone, down: dy > zone, left: dx < -zone, right: dx > zone });
  }

  _emit(next) {
    if (Object.keys(next).every((k) => next[k] === this.axes[k])) return;
    this.axes = next;
    this.onMove(next);
  }
}
