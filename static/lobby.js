// Start screen (solo, create, join) and the waiting room.

import { godotAvailable, inviteUrl, roomFromSearch } from "./client-links.js";
import { applySprite, characterIndexFor } from "./sprites.js";

const NAME_KEY = "mcm.name";
export const QUICKSTART_BOTS = 5;

const ROLE_SHORT = {
  developer: "Developer",
  devops_engineer: "DevOps",
  qa_lead: "QA Lead",
  scrum_master: "Scrum Master",
  caffeine_collector: "Caffeine Collector",
};

function readName() {
  try {
    return localStorage.getItem(NAME_KEY) || "";
  } catch {
    return "";
  }
}

function writeName(name) {
  try {
    localStorage.setItem(NAME_KEY, name);
  } catch {
    /* private mode: the name is just not remembered */
  }
}

/** Map files are named "office-complex"; show "Office Complex". */
function mapLabel(name) {
  return name.replace(/[-_]+/g, " ").replace(/(^|\s)\S/g, (c) => c.toUpperCase());
}

async function requestRoomCode() {
  const r = await fetch("/api/rooms/new");
  if (!r.ok) throw new Error(`rooms/new: ${r.status}`);
  const data = await r.json();
  if (!data.roomCode) throw new Error("rooms/new: no code");
  return data.roomCode;
}

export class LobbyView {
  constructor(rootEl, wsClient, { onError }) {
    this.root = rootEl;
    this.ws = wsClient;
    this.onError = onError;
    const $ = (id) => rootEl.querySelector(`#${id}`);
    this.start = $("lobby-start");
    this.waiting = $("lobby-waiting");
    this.nameInput = $("input-name");
    this.codeInput = $("input-room-code");
    this.soloBtn = $("btn-solo");
    this.createBtn = $("btn-create");
    this.joinBtn = $("btn-join");
    this.codeEl = $("lobby-room-code");
    this.playerList = $("lobby-player-list");
    this.countEl = $("lobby-count");
    this.hostTools = $("lobby-host");
    this.hint = $("lobby-hint");
    this.startBtn = $("btn-start");
    this.addBotBtn = $("btn-add-bot");
    this.copyBtn = $("btn-copy-invite");
    this.linkEl = $("invite-link");
    this.mapDropdown = $("map-dropdown");
    this.roleDropdown = $("role-dropdown");
    this.demoMode = $("demo-mode");
    this._quickStart = false;
    this._selectedMapId = "";
    this._isHost = false;

    this.nameInput.value = readName();
    const invited = roomFromSearch(location.search);
    if (invited) {
      this.codeInput.value = invited;
      this.root.classList.add("invited");
      this.joinBtn.textContent = `Raum ${invited} beitreten`;
    }

    this.soloBtn.addEventListener("click", () => this._newRoom(true));
    this.createBtn.addEventListener("click", () => this._newRoom(false));
    this.joinBtn.addEventListener("click", () => this._join());
    for (const el of [this.nameInput, this.codeInput]) {
      el.addEventListener("keydown", (e) => {
        if (e.key !== "Enter") return;
        if (this.codeInput.value.trim()) this._join();
        else if (el === this.nameInput) this._newRoom(true);
      });
    }
    this.codeInput.addEventListener("input", () => {
      this.codeInput.value = this.codeInput.value.toUpperCase();
      this.joinBtn.textContent = "Beitreten";
    });
    this.startBtn.addEventListener("click", () =>
      this.ws.send("start_game", { demo: !!this.demoMode.checked })
    );
    this.addBotBtn.addEventListener("click", () => this.ws.send("add_bot", {}));
    this.mapDropdown.addEventListener("change", () => {
      const mapId = this.mapDropdown.value;
      if (mapId && mapId !== this._selectedMapId) this.ws.send("select_map", { mapId });
    });
    this.roleDropdown.addEventListener("change", () =>
      this.ws.send("set_preferred_role", { role: this.roleDropdown.value || null })
    );
    this.copyBtn.addEventListener("click", () => this._copyInvite());
  }

  _name() {
    const name = this.nameInput.value.trim();
    if (!name) {
      this.onError("Trag zuerst deinen Namen ein.");
      this.nameInput.focus();
      return null;
    }
    writeName(name);
    return name;
  }

  _join() {
    const name = this._name();
    if (!name) return;
    const roomCode = this.codeInput.value.trim().toUpperCase();
    if (!roomCode) {
      this.onError("Trag den vierstelligen Raumcode ein.");
      this.codeInput.focus();
      return;
    }
    this._quickStart = false;
    this.ws.send("join_room", { roomCode, playerName: name });
  }

  async _newRoom(quickStart) {
    const name = this._name();
    if (!name || this._busy) return;
    this._busy = true;
    try {
      const roomCode = await requestRoomCode();
      this._quickStart = quickStart;
      this.ws.send("join_room", { roomCode, playerName: name });
    } catch {
      this.onError("Der Server gibt gerade keinen Raum her. Versuch es gleich noch einmal.");
    } finally {
      this._busy = false;
    }
  }

  /** Own join was accepted. A solo quick start fills up with bots and goes. */
  onJoined({ roomCode, isHost }) {
    this._isHost = isHost;
    this.codeEl.textContent = roomCode;
    this.showWaiting();
    const url = new URL(location.href);
    url.searchParams.set("room", roomCode);
    history.replaceState(null, "", url);
    this._invite = null;
    godotAvailable().then((has3d) => {
      this._invite = inviteUrl(location.origin, roomCode, has3d);
      this.linkEl.textContent = this._invite.replace(/^https?:\/\//, "");
    });
    if (this._quickStart && isHost) {
      for (let i = 0; i < QUICKSTART_BOTS; i++) this.ws.send("add_bot", {});
      this.ws.send("start_game", { demo: false });
    }
    this._quickStart = false;
  }

  async _copyInvite() {
    if (!this._invite) return;
    try {
      await navigator.clipboard.writeText(this._invite);
      this.copyBtn.textContent = "Kopiert";
    } catch {
      // No clipboard permission: select the visible link for a manual copy.
      const range = document.createRange();
      range.selectNodeContents(this.linkEl);
      const sel = getSelection();
      sel.removeAllRanges();
      sel.addRange(range);
      this.copyBtn.textContent = "Markiert, jetzt Strg+C";
    }
    setTimeout(() => {
      this.copyBtn.textContent = "Einladungslink kopieren";
    }, 2500);
  }

  showStart() {
    this.start.classList.remove("hidden");
    this.waiting.classList.add("hidden");
    this.root.classList.remove("invited");
    this.joinBtn.textContent = "Beitreten";
    const url = new URL(location.href);
    url.searchParams.delete("room");
    history.replaceState(null, "", url);
  }

  showWaiting() {
    this.start.classList.add("hidden");
    this.waiting.classList.remove("hidden");
  }

  render({ players, isHost, availableMaps, selectedMapId }) {
    this._isHost = isHost;
    this._selectedMapId = selectedMapId;
    this.playerList.replaceChildren(...players.map((p) => this._playerRow(p)));
    this.countEl.textContent = `${players.length} von 12`;
    this.hostTools.classList.toggle("hidden", !isHost);
    this.startBtn.classList.toggle("hidden", !isHost);
    this.addBotBtn.disabled = players.length >= 12;
    const missing = 4 - players.length;
    this.hint.textContent = !isHost
      ? "Der Host startet die Runde."
      : missing > 0
        ? `Noch ${missing} Spieler oder Bots bis zum Start.`
        : "";
    this._renderMaps(availableMaps);
  }

  _playerRow(p) {
    const li = document.createElement("li");
    li.className = "lobby-player";
    const face = document.createElement("span");
    face.className = "portrait";
    face.style.setProperty("--player", p.color);
    applySprite(face, `character_${characterIndexFor(p.color)}`);
    const name = document.createElement("span");
    name.className = "lobby-player-name";
    name.textContent = p.name;
    const tags = [];
    if (p.isConnected === false) tags.push("offline");
    li.classList.toggle("offline", p.isConnected === false);
    if (p.isHost) tags.push("Host");
    if (p.isBot) tags.push("Bot");
    if (p.preferredRole) tags.push(`will ${ROLE_SHORT[p.preferredRole] || p.preferredRole}`);
    const meta = document.createElement("span");
    meta.className = "lobby-player-meta";
    meta.textContent = tags.join(", ");
    li.append(face, name, meta);
    if (p.isBot && this._isHost) {
      const kick = document.createElement("button");
      kick.type = "button";
      kick.className = "btn-quiet";
      kick.textContent = "Entfernen";
      kick.addEventListener("click", () => this.ws.send("remove_bot", { botId: p.id }));
      li.appendChild(kick);
    }
    return li;
  }

  _renderMaps(maps) {
    const signature = maps.map((m) => `${m.id}:${m.name}`).join("|");
    if (this.mapDropdown.dataset.signature !== signature) {
      this.mapDropdown.replaceChildren(
        ...maps.map((m) => {
          const opt = document.createElement("option");
          opt.value = m.id;
          opt.textContent = mapLabel(m.name);
          return opt;
        })
      );
      this.mapDropdown.dataset.signature = signature;
    }
    if (this._selectedMapId) this.mapDropdown.value = this._selectedMapId;
  }
}
