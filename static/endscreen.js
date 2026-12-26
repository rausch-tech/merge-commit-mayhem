import { applySprite, characterIndexFor } from "./sprites.js";

const ROLE_LABELS = {
  developer: "Developer",
  devops_engineer: "DevOps Engineer",
  qa_lead: "QA Lead",
  scrum_master: "Scrum Master",
  caffeine_collector: "Caffeine Collector",
  vibe_coder: "Vibe Coder",
  rogue_consultant: "Rogue Consultant",
  shadow_admin: "Shadow Admin",
};
const TEAM_LABELS = {
  release_team: "Release-Team",
  chaos_agents: "Chaos",
};
const WINNER_BANNERS = {
  release_team: "Release-Team gewinnt",
  chaos_agents: "Chaos-Agenten gewinnen",
};

const count = (n, one, many) => `${n} ${n === 1 ? one : many}`;

/** Same line as in the 3D client. */
function numbersLine(s) {
  return (
    `Release ${s.releaseProgress ?? 0} %, Pipeline ${s.pipelineStability ?? 0} %, ` +
    `Incidents ${s.incidents ?? 0}. ` +
    [
      count(s.sabotagesTriggered ?? 0, "Sabotage", "Sabotagen"),
      count(s.repairsCompleted ?? 0, "Reparatur", "Reparaturen"),
      count(s.kills ?? 0, "Force-Reboot", "Force-Reboots"),
    ].join(", ") +
    "."
  );
}

/** The postmortem is light markdown (headings, list items, emphasis). */
function postmortemNodes(markdown) {
  return markdown
    .split("\n")
    .map((line) => line.trim())
    .filter(Boolean)
    .map((line) => {
      const [, mark = "", body] = line.match(/^(#{1,6}\s+|[-*]\s+)?(.*)$/);
      const el = document.createElement(mark.startsWith("#") ? "strong" : mark ? "li" : "p");
      el.textContent = body.replace(/(\*\*|__|\*|`)(.+?)\1/g, "$2");
      return el;
    });
}

export class EndscreenOverlay {
  constructor(rootEl, wsClient) {
    this.root = rootEl;
    this.ws = wsClient;
    this.bannerEl = rootEl.querySelector("#endscreen-banner");
    this.reasonEl = rootEl.querySelector("#endscreen-reason");
    this.numbersEl = rootEl.querySelector("#endscreen-numbers");
    this.playersEl = rootEl.querySelector("#endscreen-players");
    this.resetBtn = rootEl.querySelector("#endscreen-reset");
    this.awardsBlock = rootEl.querySelector("#endscreen-awards-block");
    this.awardsList = rootEl.querySelector("#endscreen-awards");
    this.postmortemBlock = rootEl.querySelector("#endscreen-postmortem-block");
    this.postmortemEl = rootEl.querySelector("#endscreen-postmortem");
    this.waitEl = rootEl.querySelector("#endscreen-wait");
    this.resetBtn.addEventListener("click", () => {
      this.ws.send("return_to_lobby", {});
    });
  }

  /** Enrich the endscreen with numbers, awards + AI postmortem from the
   * server-side final_summary blob. Idempotent, passing null clears them. */
  applyFinalSummary(summary) {
    this.numbersEl?.classList.toggle("hidden", !summary);
    if (summary && this.numbersEl) this.numbersEl.textContent = numbersLine(summary);
    if (!summary) {
      this.awardsBlock?.classList.add("hidden");
      this.postmortemBlock?.classList.add("hidden");
      return;
    }
    const awards = summary.awards || [];
    if (awards.length > 0 && this.awardsBlock) {
      this.awardsList.replaceChildren(
        ...awards.map((a) => {
          const li = document.createElement("li");
          const title = document.createElement("strong");
          title.textContent = a.title;
          const text = document.createElement("span");
          text.textContent = `${a.playerName}: ${a.reason}`;
          li.append(title, text);
          return li;
        })
      );
      this.awardsBlock.classList.remove("hidden");
    } else {
      this.awardsBlock?.classList.add("hidden");
    }
    if (summary.postmortem && this.postmortemBlock) {
      this.postmortemEl.replaceChildren(...postmortemNodes(summary.postmortem));
      this.postmortemBlock.classList.remove("hidden");
    } else {
      this.postmortemBlock?.classList.add("hidden");
    }
  }

  /** `roster` supplies the player colours the end payload does not carry. */
  show(payload, isHost, roster = []) {
    const colors = new Map(roster.map((p) => [p.id, p.color]));
    const winner = payload.winner;
    this.bannerEl.textContent = WINNER_BANNERS[winner] || winner;
    this.bannerEl.dataset.team = winner;
    this.reasonEl.textContent = payload.reason || "";
    this.playersEl.replaceChildren();
    for (const p of payload.players || []) {
      const row = document.createElement("li");
      row.className = `endscreen-row endscreen-row-${p.team}`;
      const color = p.color || colors.get(p.id);
      const face = document.createElement("div");
      face.className = "portrait";
      if (color) {
        face.style.setProperty("--player", color);
        applySprite(face, `character_${characterIndexFor(color)}`);
      }
      const badge = document.createElement("div");
      badge.className = "role-badge";
      if (p.role) applySprite(badge, `role_${p.role}`);
      const left = document.createElement("div");
      left.className = "endscreen-name";
      left.textContent = p.name;
      const role = document.createElement("div");
      role.className = "endscreen-role";
      role.textContent = `${ROLE_LABELS[p.role] || p.role}, ${TEAM_LABELS[p.team] || p.team}`;
      const stats = document.createElement("div");
      stats.className = "endscreen-stats";
      const done = [count(p.completedTasks, "Aufgabe", "Aufgaben")];
      if (p.team === "chaos_agents")
        done.push(count(p.triggeredSabotages, "Sabotage", "Sabotagen"));
      if (p.isAlive === false) done.push("raus");
      stats.textContent = done.join(", ");
      row.append(face, badge, left, role, stats);
      this.playersEl.appendChild(row);
    }
    this.setHost(isHost);
    this.root.classList.remove("hidden");
  }

  /** The host can leave while everybody still reads the summary. */
  setHost(isHost) {
    this.resetBtn.classList.toggle("hidden", !isHost);
    this.waitEl?.classList.toggle("hidden", isHost);
  }

  hide() {
    this.root.classList.add("hidden");
  }
}
