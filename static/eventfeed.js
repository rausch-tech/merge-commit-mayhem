// Latest events, newest at the bottom. Rebuilt only when the sequence number moves.

const SHOWN = 4;

export class EventFeed {
  constructor(rootEl) {
    this.root = rootEl;
    this.lastSeq = 0;
    this.renderedEmpty = false;
  }

  render(events) {
    if (!this.root) return;
    const list = events || [];

    if (list.length === 0) {
      if (this.lastSeq !== 0 || !this.renderedEmpty) {
        this._show([{ severity: "empty", message: "Noch nichts passiert." }]);
        this.renderedEmpty = true;
        this.lastSeq = 0;
      }
      return;
    }

    // Events arrive oldest -> newest. A smaller seq than last time means a new
    // round has started counting from 1 again.
    const maxSeq = list[list.length - 1].seq;
    if (maxSeq === this.lastSeq) return;
    this._show(list.slice(-SHOWN));
    this.lastSeq = maxSeq;
    this.renderedEmpty = false;
  }

  _show(rows) {
    const ul = document.createElement("ul");
    for (const e of rows) {
      const li = document.createElement("li");
      li.className = e.severity === "empty" ? "event-empty" : `event-row event-row-${e.severity}`;
      li.textContent = e.message;
      ul.appendChild(li);
    }
    this.root.replaceChildren(ul);
  }
}
