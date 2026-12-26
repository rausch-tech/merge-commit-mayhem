// The row of context buttons (task, repair, vent). Force-Reboot, report and
// meeting bring their own classes and sit in the same row.

import { MELTDOWN_ID } from "./proximity.js";

export class WorldActions {
  constructor({ taskBtn, repairBtn, ventBtn, task, repair, vent }) {
    this.taskBtn = taskBtn;
    this.repairBtn = repairBtn;
    this.ventBtn = ventBtn;
    // Pointer events give mouse and touch the same press-and-hold behaviour.
    taskBtn.addEventListener("pointerdown", (e) => {
      e.preventDefault();
      task.start();
    });
    for (const type of ["pointerup", "pointercancel", "pointerleave"]) {
      taskBtn.addEventListener(type, () => task.stop());
    }
    repairBtn.addEventListener("click", repair);
    ventBtn.addEventListener("click", vent);
  }

  update({ phase, tasks, renderer }) {
    const playing = phase === "playing";
    const task = playing ? tasks.find((t) => t.id === renderer.localPlayerInRange) : null;
    this._show(this.taskBtn, task && task.title);
    const repair = playing ? renderer.localPlayerNearPanel : null;
    this._show(
      this.repairBtn,
      repair &&
        (repair === MELTDOWN_ID ? this._hotfixText(renderer.localHotfixPoint) : "Reparieren")
    );
    this._show(this.ventBtn, playing && renderer.localPlayerNearVent && "Durch den Schacht");
  }

  _hotfixText(point) {
    return point?.latched ? "Hotfix verlängern" : "Hotfix halten";
  }

  _show(btn, text) {
    btn.classList.toggle("hidden", !text);
    if (!text) return;
    const label = btn.querySelector(".action-label");
    if (label.textContent !== text) label.textContent = text;
  }
}
