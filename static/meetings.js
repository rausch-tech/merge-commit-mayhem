import { applySprite, characterIndexFor } from "./sprites.js";

const SKIP_TEXT = "Niemanden rauswerfen";

/**
 * Meeting overlay: shown while the room is in MEETING phase. Lets the local
 * player cast a vote or skip.
 *
 * update() takes the `meeting` payload plus the roster (all participants with
 * their publicly known isAlive), never the vision filtered player list.
 */
export class MeetingOverlay {
  constructor(rootEl, wsClient) {
    this.root = rootEl;
    this.ws = wsClient;
    this.titleEl = rootEl.querySelector("#meeting-title");
    this.countdownEl = rootEl.querySelector("#meeting-countdown");
    this.voteListEl = rootEl.querySelector("#meeting-vote-list");
    this.skipBtn = rootEl.querySelector("#meeting-skip-btn");
    this.statusEl = rootEl.querySelector("#meeting-status");
    this.contextBlock = rootEl.querySelector("#meeting-context");
    this.contextReporter = rootEl.querySelector("#meeting-context-reporter");
    this.contextBody = rootEl.querySelector("#meeting-context-body");
    this.contextEventList = rootEl.querySelector("#meeting-context-event-list");

    // Stable per-player row state. We rebuild only when the roster actually
    // changes; every other update patches text + disabled in place. Wiping the
    // DOM each tick (server runs at 20 Hz) was racing the ~100-300 ms touch
    // click dispatch and silently swallowing votes on phones.
    this._rows = new Map(); // playerId -> { btn, voted }
    this._signature = null;
    this._eventSignature = null;
    this._locked = false;

    this.skipBtn.addEventListener("click", () => {
      if (this._locked) return;
      this.ws.send("skip_vote", {});
    });
  }

  hide() {
    this.root.classList.add("hidden");
    this._locked = false;
    this._signature = null;
    this._eventSignature = null;
  }

  /** Called on every game_state. A null `meeting` hides the overlay. */
  update({ meeting, players, ownPlayerId, mates = [] }) {
    if (!meeting) {
      this.hide();
      return;
    }
    this.root.classList.remove("hidden");

    this.titleEl.textContent = meeting.title || "Emergency Meeting";
    const sec = Math.max(0, Math.floor(meeting.remainingSeconds || 0));
    this.countdownEl.textContent = `${sec} s`;
    this.countdownEl.classList.toggle("urgent", sec <= 10);
    this._renderContext(meeting.context);

    const everyone = players || [];
    const alive = everyone.filter((p) => p.isAlive !== false);
    const me = everyone.find((p) => p.id === ownPlayerId);
    const alreadyVoted = new Set(meeting.alreadyVoted || []);
    const localHasVoted = alreadyVoted.has(ownPlayerId);
    const isGhost = !!me && me.isAlive === false;
    this._locked = localHasVoted || isGhost;

    const signature = everyone
      .map((p) => `${p.id}:${p.name}:${p.color}:${p.isAlive !== false}:${mates.includes(p.id)}`)
      .join("|");
    if (signature !== this._signature) {
      this._buildRows(everyone, ownPlayerId, mates);
      this._signature = signature;
    }

    const votes = meeting.votesCount || {};
    for (const p of alive) {
      const entry = this._rows.get(p.id);
      if (!entry) continue;
      const count = votes[p.id] || 0;
      const wantedText = count > 0 ? `Rauswerfen (${count})` : "Rauswerfen";
      if (entry.btn.textContent !== wantedText) entry.btn.textContent = wantedText;
      if (entry.btn.disabled !== this._locked) entry.btn.disabled = this._locked;
      entry.voted.classList.toggle("hidden", !alreadyVoted.has(p.id));
    }

    const skipCount = votes[""] || 0;
    const skipText = skipCount > 0 ? `${SKIP_TEXT} (${skipCount})` : SKIP_TEXT;
    if (this.skipBtn.textContent !== skipText) this.skipBtn.textContent = skipText;
    if (this.skipBtn.disabled !== this._locked) this.skipBtn.disabled = this._locked;

    const progress = `${alreadyVoted.size} von ${alive.length} haben abgestimmt.`;
    const statusText = isGhost
      ? `Geister stimmen nicht ab. ${progress}`
      : localHasVoted
        ? `Deine Stimme zählt. ${progress}`
        : progress;
    if (this.statusEl.textContent !== statusText) this.statusEl.textContent = statusText;
  }

  _renderContext(ctx) {
    if (!this.contextBlock) return;
    this.contextBlock.classList.toggle("hidden", !ctx);
    if (!ctx) return;
    this.contextReporter.textContent = `Gemeldet von ${ctx.reporterName || "?"}`;
    if (ctx.body) {
      this.contextBody.textContent = `${ctx.body.victimName} lag hier: ${ctx.body.room}`;
    }
    this.contextBody.classList.toggle("hidden", !ctx.body);
    const events = (ctx.recentEvents || []).slice(-6);
    const signature = events.map((e) => e.seq).join(",");
    if (signature === this._eventSignature) return;
    this._eventSignature = signature;
    this.contextEventList.replaceChildren(
      ...events.map((e) => {
        const li = document.createElement("li");
        li.textContent = e.message;
        return li;
      })
    );
  }

  _buildRows(everyone, ownPlayerId, mates) {
    this._rows = new Map();
    // The dead stay listed at the end: who is missing is part of the debate.
    const sorted = [...everyone].sort((a, b) => (a.isAlive === false) - (b.isAlive === false));
    this.voteListEl.replaceChildren(
      ...sorted.map((p) => this._row(p, ownPlayerId, mates.includes(p.id)))
    );
  }

  _row(p, ownPlayerId, isMate) {
    const dead = p.isAlive === false;
    const li = document.createElement("li");
    li.className = dead ? "meeting-dead-row" : "meeting-vote-row";
    li.style.setProperty("--player", p.color);
    const face = document.createElement("span");
    face.className = "portrait";
    applySprite(face, `character_${characterIndexFor(p.color)}`);
    const name = document.createElement("span");
    name.className = "meeting-vote-name";
    name.textContent = p.id === ownPlayerId ? `${p.name} (du)` : p.name;
    if (isMate) {
      const tag = document.createElement("span");
      tag.className = "meeting-mate-tag";
      tag.textContent = "Chaos, wie du";
      name.append(" ", tag);
    }
    li.append(face, name);
    if (dead) {
      const gone = document.createElement("span");
      gone.className = "meeting-dead-tag";
      gone.textContent = "raus";
      li.appendChild(gone);
      return li;
    }
    const voted = document.createElement("span");
    voted.className = "meeting-voted hidden";
    voted.textContent = "hat gewählt";
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "meeting-vote-btn";
    btn.addEventListener("click", () => {
      if (this._locked) return;
      this.ws.send("cast_vote", { targetPlayerId: p.id });
    });
    li.append(voted, btn);
    this._rows.set(p.id, { btn, voted });
    return li;
  }
}

export class VotingResultToast {
  constructor(rootEl) {
    this.root = rootEl;
    this.textEl = rootEl.querySelector("#voting-result-text");
    this._timeoutId = null;
  }

  show(payload) {
    let text;
    if (payload.removedPlayerId) {
      const verdict = payload.wasChaosAgent ? "ein Chaos-Agent" : "kein Chaos-Agent";
      text = `${payload.removedPlayerName || "Jemand"} fliegt raus und war ${verdict}.`;
    } else if (payload.tie) {
      text = "Stimmengleichheit. Niemand fliegt raus.";
    } else if (payload.skipped) {
      text = "Die Mehrheit will niemanden rauswerfen.";
    } else {
      text = "Niemand fliegt raus.";
    }
    this.root.classList.toggle("caught-chaos", !!payload.wasChaosAgent);
    const verdict = document.createElement("div");
    verdict.textContent = text;
    this.textEl.replaceChildren(verdict);
    // The server omits lastWords on skip/tie.
    if (payload.lastWords && payload.removedPlayerId) {
      const quote = document.createElement("div");
      quote.className = "voting-result-lastwords";
      quote.textContent = `\u201e${payload.lastWords}\u201c`;
      this.textEl.appendChild(quote);
    }
    this.root.classList.remove("hidden");
    if (this._timeoutId) clearTimeout(this._timeoutId);
    this._timeoutId = setTimeout(() => {
      this.root.classList.add("hidden");
      this._timeoutId = null;
    }, 5000);
  }
}

/**
 * Shown while a living player stands in the war room during PLAYING and still
 * has his meeting. The meltdown blocks it (server: MELTDOWN_ACTIVE).
 */
export class EmergencyMeetingBtn {
  constructor(btnEl, wsClient) {
    this.btn = btnEl;
    this.label = btnEl.querySelector(".action-label") || btnEl;
    this.ws = wsClient;
    this._meetingAvailable = true; // the server has the last word
    this.btn.addEventListener("click", () => this.trigger());
  }

  trigger() {
    if (this.btn.classList.contains("hidden") || this.btn.disabled) return false;
    this.ws.send("call_emergency_meeting", {});
    return true;
  }

  /** The server said the meeting is spent. Hide until reset. */
  markMeetingUsed() {
    this._meetingAvailable = false;
    this.btn.classList.add("hidden");
  }

  /** Reset on lobby_state (new round). */
  reset() {
    this._meetingAvailable = true;
  }

  update({ phase, players, ownPlayerId, warRoomBounds, meltdownActive = false }) {
    const me = (players || []).find((p) => p.id === ownPlayerId);
    const visible =
      this._meetingAvailable &&
      phase === "playing" &&
      !!warRoomBounds &&
      !!me &&
      me.isAlive !== false &&
      me.x >= warRoomBounds.xMin &&
      me.x <= warRoomBounds.xMax &&
      me.y >= warRoomBounds.yMin &&
      me.y <= warRoomBounds.yMax;
    this.btn.classList.toggle("hidden", !visible);
    this.btn.disabled = meltdownActive;
    this.label.textContent = meltdownActive
      ? "Meeting gesperrt, erst der Hotfix"
      : "Meeting einberufen";
  }
}
