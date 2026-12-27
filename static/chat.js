// One chat panel for lobby, meeting, end screen and the ghosts. The element
// moves into the slot of the current screen, so its history survives.

const MAX_LINES = 120;
const SEND_LOCK_MS = 1000; // the server accepts one message per second

/** Where the chat lives right now, or null when chatting is not allowed. */
export function chatSlotFor(phase, amDead) {
  if (phase === "lobby") return "lobby";
  if (phase === "meeting") return "meeting";
  if (phase === "ended") return "ended";
  if ((phase === "playing" || phase === "verdict") && amDead) return "ghost";
  return null;
}

export class ChatPanel {
  constructor(rootEl, wsClient) {
    this.root = rootEl;
    this.ws = wsClient;
    this.log = rootEl.querySelector("#chat-log");
    this.form = rootEl.querySelector("#chat-form");
    this.input = rootEl.querySelector("#chat-input");
    this.sendBtn = rootEl.querySelector("#chat-send");
    this.modelNote = rootEl.querySelector("#chat-model-note");
    this._slot = undefined;
    this._lastSeq = 0;
    this.form.addEventListener("submit", (e) => {
      e.preventDefault();
      this._submit();
    });
    this.input.addEventListener("keydown", (e) => {
      // Keep Escape local: it leaves the field, it does not open the menu.
      if (e.key !== "Escape") return;
      e.stopPropagation();
      this.input.blur();
    });
  }

  _submit() {
    const text = this.input.value.trim();
    if (!text || this.sendBtn.disabled) return;
    this.ws.send("send_chat", { text: text.slice(0, 200) });
    this.input.value = "";
    this.sendBtn.disabled = true;
    setTimeout(() => {
      this.sendBtn.disabled = false;
    }, SEND_LOCK_MS);
  }

  /** Move to the slot of the current phase. Cheap to call on every tick. */
  place(phase, amDead) {
    const slot = chatSlotFor(phase, amDead);
    const key = `${slot}|${amDead}`;
    if (key === this._slot) return;
    this._slot = key;
    const target = slot && document.querySelector(`[data-chat-slot="${slot}"]`);
    this.root.classList.toggle("hidden", !target);
    if (!target) {
      this.input.blur();
      return;
    }
    target.appendChild(this.root);
    const ghost = amDead && slot !== "ended";
    this.root.classList.toggle("chat-ghost", ghost);
    this.input.placeholder = ghost ? "Nur Geister lesen mit" : "Nachricht schreiben";
    this._scroll();
  }

  /** Tell players that a language model reads the meeting chat. */
  setModelNote(on) {
    this.modelNote.classList.toggle("hidden", !on);
  }

  focus() {
    if (this.root.classList.contains("hidden")) return false;
    this.input.focus();
    return true;
  }

  /** Returns false for a message that is here already. */
  add(msg, ownPlayerId = null) {
    if (typeof msg.seq === "number") {
      if (msg.seq <= this._lastSeq) return false;
      this._lastSeq = msg.seq;
    }
    const li = document.createElement("li");
    li.className = "chat-line";
    li.classList.toggle("chat-line-ghost", !!msg.isGhost);
    li.classList.toggle("chat-line-own", msg.playerId === ownPlayerId);
    const name = document.createElement("span");
    name.className = "chat-name";
    name.style.color = msg.color || "";
    name.textContent = msg.name || "?";
    const text = document.createElement("span");
    text.className = "chat-text";
    text.textContent = msg.text || "";
    li.append(name, text);
    this.log.appendChild(li);
    while (this.log.children.length > MAX_LINES) this.log.firstChild.remove();
    this._scroll();
    return true;
  }

  clear() {
    this.log.replaceChildren();
    this._lastSeq = 0;
  }

  _scroll() {
    this.log.scrollTop = this.log.scrollHeight;
  }
}
