// Minimal WebSocket wrapper with automatic reconnect. Restoring the seat in the
// room is the caller's job (rejoin in onOpen). The server is the source of truth.

const RECONNECT_DELAY_MS = 1500;

export class WsClient {
  constructor(url) {
    this.url = url;
    this.handlers = new Map(); // type -> fn(payload)
    this.socket = null;
    this._onOpen = null;
    this._onClose = null;
    this._stopped = false;
    this._join = null; // waits for the connection
  }

  on(type, fn) {
    this.handlers.set(type, fn);
  }

  onOpen(fn) {
    this._onOpen = fn;
  }

  onClose(fn) {
    this._onClose = fn;
  }

  connect() {
    const socket = new WebSocket(this.url);
    this.socket = socket;
    this.socket.addEventListener("open", () => {
      if (this._onOpen) this._onOpen();
      if (this._join) this.send("join_room", this._join);
      this._join = null;
    });
    this.socket.addEventListener("message", (event) => {
      let msg;
      try {
        msg = JSON.parse(event.data);
      } catch {
        return;
      }
      const handler = this.handlers.get(msg.type);
      if (handler) handler(msg.payload);
    });
    this.socket.addEventListener("close", (event) => {
      if (this.socket !== socket) return; // a join already opened the next one
      if (this._onClose) this._onClose(event?.code);
      if (!this._stopped) setTimeout(() => this.connect(), RECONNECT_DELAY_MS);
    });
  }

  /** The server ended this connection for good. Only the next join opens a new
   * one, everything else would fight over a seat or hammer a full server. */
  stop() {
    this._stopped = true;
  }

  send(type, payload) {
    if (!this.socket || this.socket.readyState !== WebSocket.OPEN) {
      if (type !== "join_room") return;
      this._join = payload;
      if (this._stopped) {
        this._stopped = false;
        this.connect();
      }
      return;
    }
    this.socket.send(JSON.stringify({ type, payload: payload ?? {} }));
  }
}
