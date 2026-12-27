# AGENTS.md: Merge Conflict Mayhem

> Single source of truth for any AI agent (Claude Code, Cursor, Aider,
> Codex, Continue, Copilot agents …) working on this repo. Read this first.
> Claude Code users: `CLAUDE.md` ist nur ein Pointer auf diese Datei plus
> ein paar Claude-spezifische Erinnerungen.

---

## 0. TL;DR

- **Was:** Multiplayer-Social-Deduction-Spiel für Tech-Teams. Among-Us im
  Software-Büro. Release-Team gegen geheime Chaos-Agenten, höchstens 15 Min/Runde.
- **Stack (Backend):** Python 3.12 + FastAPI + Pydantic v2 + WebSockets ·
  `uv` als Python-Runner.
- **Hauptclient: Godot 4.6** in `godot-3d/`, als Web-Export unter `/godot/` ·
  3D-Render mit KayKit-Assets · fetcht Map + Kinds-Registry zur Laufzeit vom
  Backend. Neue Features und Optik landen zuerst hier.
- **Leichte 2D-Variante:** Vanilla HTML/CSS/JS + Canvas unter `/play` · keine
  Build-Pipeline · gleiches WebSocket-Protokoll · zieht bei Regeln und
  Bugfixes mit.
- **AI-Layer (Tier 3.9):** `app/game/llm.py` (Anthropic Haiku oder lokales
  OpenAI-kompatibles), `app/game/bots/` für Bots, die jede Rolle spielen (ohne LLM lauffähig),
  `app/game/ai_flavor.py` für LLM-styled Last-Words + Postmortem.
- **Architektur-Nordstern:** **Python entscheidet, der Client zeigt nur an.**
  Backend ist autoritativ für ALLEN State. Client sendet Inputs, rendert
  Snapshots. Wenn eine Idee Spiellogik in den Client drückt → zurück.
- **Öffentliche Adresse:** https://prod-is-lava.dev. Deploy bei jedem `main`-Push:
  GitHub Actions baut ein Docker-Image nach ghcr.io, Coolify zieht es.
  Version 2 ist dort seit dem 26.12.2026 live.
- **Repo:** https://github.com/rausch-tech/merge-commit-mayhem · `origin/main`.
- **Roadmap:** `docs/ROADMAP.md` ist DIE Wahrheit über Reihenfolge + Stand.

---

## 1. Repository Layout

```
.
├── AGENTS.md                # diese Datei
├── CLAUDE.md                # Claude-Code-spezifische Notizen
├── CONTRIBUTING.md          # Onboarding für Menschen
├── README.md                # Repo-Quickstart
├── pyproject.toml           # uv + ruff + pytest config
├── package.json             # nur fuer Vitest/Prettier (kein npm-Build)
├── app/                     # Backend (FastAPI + asyncio)
│   ├── main.py              #   Routes + WS-Dispatcher + Tick-Loop
│   ├── protocol.py          #   Pydantic-Modelle für Wire-Format
│   ├── ws.py                #   ConnectionManager, eine Sendewarteschlange pro Verbindung
│   ├── static_files.py      #   vorkomprimierte Dateien (.br/.gz), ETag, Godot-Header
│   ├── limits.py            #   Grenzen pro Adresse, Tick-Auslastung
│   └── game/                #   Game-Logik (server-authoritative)
│       ├── game_room.py     #     Daten-Halter + Lifecycle, delegiert an Controller
│       ├── game_map.py      #     Map-Modell (Pydantic), Laden, compute_walls()
│       ├── runtime.py       #     Shared Dataclasses (TaskRuntime, Body, …)
│       ├── controllers/     #     Domain-Logik (1 Controller pro Bereich)
│       │   ├── tasks.py     #       Hold-E, Per-Tick-Progress, Rewards
│       │   ├── sabotages.py #       Trigger / Repair / Tick (Tier 2.7 Object-Binding)
│       │   ├── meeting.py   #       Emergency-Meetings, Voting, Take-Down, Body-Report
│       │   ├── meltdown.py  #       Kernschmelze: Countdown, Hotfix-Punkte, Lava
│       │   ├── perception.py #      wer sieht wen (Wire-Filter und Bots)
│       │   ├── social.py    #       Chat, Emotes, "busy"-Signal
│       │   ├── mini_game.py #       Mini-Game-Sessions + Pending-Events
│       │   └── movement.py  #       Per-Tick-Schritt + Kollision, Coffee-Decay, Vents
│       ├── balance.py       #     Balance-Konstanten (Sicht, Cooldowns, Kernschmelze)
│       ├── map_layout.py    #     abgeleitete Geometrie: begehbare Stellen, Hotfix-Paare
│       ├── vision.py        #     can_see(), reine Geometrie
│       ├── bots/            #     Bots für beide Teams
│       │   ├── manager.py   #       BotManager: Lifecycle, Tick, Stuck-Handling
│       │   ├── senses.py    #       einzige Quelle für Bot-Wissen
│       │   ├── memory.py    #       Sichtungen, Indizien, Verdacht
│       │   ├── release.py + chaos.py  # was ein Bot als Nächstes tut
│       │   ├── meeting_talk.py + phrases.py  # Chat und Abstimmung
│       │   ├── navigation.py #      Laufraster mit Möbeln, Distanzfelder
│       │   ├── state.py     #       Zustand und Temperament pro Bot
│       │   └── decision.py  #       optionaler LLM-Vorschlag "welche Aufgabe"
│       ├── llm.py           #     LLMClient Protocol + Anthropic + Local-OpenAI
│       ├── kinds_registry.py #    maps/kinds.json Single-Source-of-Truth
│       ├── metrics_export.py + metrics_aggregate.py  # JSONL pro Tag + /api/metrics
│       ├── models.py        #     Player (mit is_bot), Phase, InputState
│       ├── roles.py         #     RoleDefinition + assign() + Speed-Multipliers
│       ├── tasks.py         #     TaskDefinition + Konstanten
│       ├── sabotages.py     #     SabotageDefinition + Object-Type-Mapping
│       ├── ai_flavor.py     #     LLM-styled Last-Words + Postmortem
│       ├── voting.py        #     Tally + Skip-Resolution
│       ├── walls.py         #     Wand-Rechtecke + AABB-Kollision
│       ├── room_code.py     #     4-Buchstaben-Codes
│       └── minigames/       #     Plugin-Framework + 8 Mini-Games (alle Tasks)
├── static/                  # Browser-Frontend (vanilla, served by FastAPI)
│   ├── landing.html         #   /
│   ├── spielprinzip.html    #   /spielprinzip (lange Doku-Subpage)
│   ├── index.html           #   /play (eigentliches Spiel)
│   ├── editor/editor.html   #   /editor (Map-Editor mit 2D-Canvas + Three.js-3D-Vorschau)
│   ├── main.js              #   Game-Client-Entry
│   ├── render.js            #   Canvas-Renderer
│   ├── ws.js                #   WebSocket-Client
│   ├── hud.js · tasks.js · sabotages.js · meetings.js · endscreen.js · …
│   ├── session.js · mates.js #  Platz im Raum samt rejoinToken, Chaos-Partner
│   ├── role_intro.js        #   Role-Intro-Modal (Tier 3.5)
│   ├── kinds.js             #   Holt /api/kinds, Browser-Render-Metadaten pro Kind
│   ├── minigames/           #   Mini-Game-Plugins (1:1 zu Server-Plugins)
│   ├── images/screenshots/  #   Doku-Screenshots fuer /spielprinzip
│   └── styles.css · landing.css · spielprinzip.css
├── godot-3d/                # Godot 4.6 Client: der Hauptclient (Web-Export unter /godot/)
│   ├── project.godot        #   Renderer gl_compatibility (WebGL 2), Autoload Sfx
│   ├── scripts/             #   GDScripts (main, world, hud, map_builder, …)
│   │   ├── fx/              #     Welt: Wände, Licht, Sicht, Effekte
│   │   ├── ui/              #     Oberfläche: Lobby, HUD-Teile, Meeting, Ende
│   │   ├── audio/           #     Autoload Sfx + Musik
│   │   ├── kinds_loader.gd  #     Async HTTP-Fetch für /api/kinds
│   │   ├── ws_client.gd     #     WebSocketPeer-Wrapper, leitet HTTP-Base aus WS-URL ab
│   │   └── minigames/       #     alle 8 Mini-Games
│   ├── scenes/              #   .tscn-Files
│   ├── assets/              #   KayKit + Kenney CC0 (siehe ASSET_LICENSE.md)
│   └── maps/                #   Kopien für Demo-Szenen + Client-Test, nur kinds.json ist auch Offline-Fallback
├── tests/                   # pytest
│   └── conftest.py          #   snap_to_object_for_sabotage Helper
├── tests-frontend/          # vitest (happy-dom)
├── maps/                    # Map-JSONs (office_complex = Standard, default, small, datacenter)
│   └── kinds.json           #   Single Source of Truth für 25 MapObject-Kinds
├── docs/                    # Doku-Block (Single Source of Truth)
│   ├── ROADMAP.md           #   Tier 0–7 mit Status (LESEN!)
│   ├── ARCHITECTURE.md      #   Backend-High-Level + Performance + Frontend-Layout
│   ├── PROTOCOL.md          #   vollstaendiger WS-Vertrag
│   ├── DEV.md               #   Lokale Entwicklung, Worktrees, gh-CLI
│   ├── DEPLOY.md            #   Docker-Image + ghcr.io + Coolify + Umgebungsvariablen
│   ├── GAME_OVERVIEW.md     #   Shareable Markdown-Tour fürs Spiel
│   ├── GODOT_HANDOFF.md     #   Onboarding für den Godot-Client
│   ├── GODOT-DEV-WITH-CLAUDE.md  # Workflow-Quick-Ref für KI-Agenten am Godot-Client
│   ├── ASSET_SPEC.md        #   Asset-Pipeline-Konvention (Pivot/Polycount/Kinds)
│   ├── HOWTO-{ROLE,SABOTAGE,MINIGAME}.md  # Code-Walks für die häufigsten Erweiterungen
│   ├── maps.md · README.md
├── scripts/                 # deploy_smoke.py, godot-web-export.sh, godot-check.sh, simulate_rounds.py, generate_sfx.py, …
├── .worktrees/              # Git-Worktrees (in .gitignore)
└── merge_conflict_mayhem_project/  # historisches Design-Paket + externes Feedback
```

---

## 2. Tooling & Commands

**Verbindlich.** Nicht durch `pip`, `poetry`, `venv`, `npm install` etc. ersetzen.

```bash
# Run dev server (hot reload, Port 8000)
uv run uvicorn app.main:app --reload

# Backend tests
uv run pytest
uv run pytest tests/test_sabotages.py     # einzelne Datei
uv run pytest -k "personal_task"          # by name match

# Frontend tests
npx vitest run                            # happy-dom
npx vitest                                # watch mode

# Lint + Format (Backend)
uv run ruff check .
uv run ruff check . --fix
uv run ruff format .
uv run ruff format --check .

# Lint + Format (Frontend): VERSION GENAU SO PINNEN, CI nutzt 3.3.3
npx --yes prettier@3.3.3 --check 'static/**/*.{js,css,html}' '*.md' 'docs/**/*.md' 'CONTRIBUTING.md' 'README.md'
npx --yes prettier@3.3.3 --write  'static/**/*.{js,css,html}' '*.md' 'docs/**/*.md' 'CONTRIBUTING.md' 'README.md'

# Balance: Runden nur mit Bots simulieren
uv run python scripts/simulate_rounds.py --players 6 --rounds 60

# Performance baseline
uv run python scripts/perf_baseline.py

# Image lokal bauen (Smoke-Test und Deploy: docs/DEPLOY.md)
scripts/godot-web-export.sh && docker build -t mcm:local .

# Godot-Client (Tier 4)
scripts/godot-check.sh                    # lädt alle Skripte und Szenen (auch in CI)
godot --headless --path godot-3d --import # Asset-Import nach Pull

# Headless-Render einer Demo-Szene (für Visual-Tests)
xvfb-run --auto-servernum --server-args="-screen 0 1280x720x24" \
  godot --path godot-3d --rendering-driver opengl3 \
  --scene res://scenes/demo_world_followcam.tscn \
  --write-movie /tmp/godot-shots/frame.png \
  --quit-after 60 --fixed-fps 20
# Frame ansehen: Read /tmp/godot-shots/frame00000050.png
# Vollständiger Workflow-Guide: docs/GODOT-DEV-WITH-CLAUDE.md
```

**Stand der Tests** (Dezember 2026): rund 1000 Backend- und 180 Frontend-Tests, alle
grün. Macht dein Patch welche rot, fix sie im selben Commit.

---

## 3. CI Gates (`.github/workflows/`)

Diese Jobs laufen auf jedem Push/PR, Publish und Deploy nur auf `main`:

1. **`pytest (+ coverage gate)`**: `uv run pytest -q --cov=app/game --cov-fail-under=88`.
   Muss grün sein. Aktueller Stand rund 95 % auf `app/game/`, 88 % als CI-Floor.
2. **`vitest`**: `npx vitest run`. Muss grün sein.
3. **`ruff (lint + format)`**: `uv run ruff check .` + `uv run ruff format --check .`.
4. **`mypy`**: `uv run mypy`. Läuft gegen `app/` (siehe `[tool.mypy]` in
   `pyproject.toml`). Moderate Konfiguration: `strict_optional`,
   `warn_unreachable`, `warn_unused_ignores`. Mini-Game-Plugins sind dict-shape-
   heavy und haben einen eigenen Override mit gelockerten Codes.
5. **`prettier`**: `npx --yes prettier@3.3.3 ...`. **Version-Pin ist kritisch** -
   eine neuere Version formatiert Markdown-Tabellen anders als 3.3.3. Lokal
   wenn du Prettier hast, immer mit `prettier@3.3.3` aufrufen, sonst CI rot.
6. **`godot web-export`**: `scripts/godot-check.sh` lädt headless alle GDScripts und
   Szenen und schlägt fehl, wenn eins nicht lädt. Danach laufen die Client-Regeln
   (`godot-3d/tests/client_rules_test.gd`). Zum Schluss baut der Job den Web-Export und
   legt ihn als Artifact für das Docker-Image ab.
7. **`docker image (build + smoke test)`**: baut das Image samt Web-Export und
   lässt `scripts/deploy_smoke.py` gegen den laufenden Container laufen.
8. **`push image to ghcr.io`** und **`deploy via Coolify`**: nur auf
   `main`-Push, _nachdem_ alle anderen Gates grün sind. Der Deploy braucht die
   GitHub-Secrets `COOLIFY_WEBHOOK_URL` und `COOLIFY_TOKEN`, sonst wird er mit
   Hinweis übersprungen.

Der Deploy läuft automatisch nach jedem grünen `main`-Push (Details:
`docs/DEPLOY.md`). Jeder Deploy startet den Server neu und beendet laufende Runden.

---

## 4. Architecture-Cheat-Sheet

### Server-authoritative Pattern

- **Alles** läuft serverseitig: Movement, Task-Progress, Coffee-Decay,
  Sabotage-Cooldowns, Win-Conditions, Voting, Mini-Game-State.
- Client schickt `player_input`, `task_hold_start`, `trigger_sabotage`,
  `cast_vote`, `mini_game_input` etc. → Server validiert → Server tickt → Server
  broadcastet `game_state`.
- Clients interpolieren zwischen Snapshots. Nur der Godot-Client bewegt die eigene
  Figur sofort (`fx/own_motion.gd`) und gleicht sie mit `private_state.me` ab;
  entscheidend bleibt der Server.
- Tick-Frequenz: **20 Hz** (50 ms). Messwerte: `docs/ARCHITECTURE.md`.
- Der Tick wartet nie auf einen Socket: langsame Clients überspringen Snapshots.

### WebSocket-Wire-Format

- JSON, **camelCase** auf der Wire. Pydantic mappt snake_case ↔ camelCase via
  `alias_generator=to_camel`.
- Frame: `{ "type": "<msg_type>", "payload": { ... } }`.
- Validierung: Pydantic `_IncomingEnvelope` mit Discriminator. Unbekannte Typen
  → `error`-Frame mit `BAD_MESSAGE`.
- **Per-Viewer-Broadcasts** (`public_state_for(viewer_id)`):
  - Lebende bekommen in `players` und `bodies` nur, was in Sicht ist (Radius und
    Wände). Im Meeting alle Lebenden, Geister sehen alles.
  - `roster` nennt alle Teilnehmer. `isAlive` ist dort der öffentlich bekannte
    Stand: Eine unentdeckte Leiche steht weiter auf `true`.
  - **`private_role` und `private_state`** gehen NUR an den Owner - leaken
    sonst Rollen. NEVER public-broadcast. `private_state` geht jeden Tick an alle
    Menschen; `chaosMates` darin ist für das Release-Team immer leer.
- **Rejoin:** `room_joined` liefert ein geheimes `rejoinToken`, `rejoin` muss es
  mitschicken. Falsches oder fehlendes Token gibt denselben Fehler wie ein
  unbekannter Spieler. Nie in öffentliche Frames oder Logs schreiben. Mit dem
  richtigen Token übernimmt die neue Verbindung den Platz (alte: Close 4001).
- **`lobby_state.map` fehlt**, wenn der Client die Map schon hat.

### Map-Datenmodell

- Maps liegen als JSON unter `maps/*.json`, Pydantic validiert beim Server-
  Start. Standard-Map: `maps/office_complex.json` (6400×3800 px, 13 Räume).
- Rooms · Doors (Wände leitet der Server aus Räumen und Türen ab) · SpawnPoints ·
  TaskAnchors (mit `objectType` für Tier 2.7) · SabotagePanels · Vents · `warRoomId`.
- Editor unter `/editor` produziert dasselbe JSON-Schema (siehe `docs/maps.md`).

### Mini-Game-Framework (Tier 3 + 3.7)

- Plugin-Pattern: `init_state(seed)` · `handle_input(state, action, params)` ·
  `is_complete(state)` · `public_view(state)`. Server-side
  `app/game/minigames/`, Client-side `static/minigames/`, Godot-side
  `godot-3d/scripts/minigames/`. **Alle drei müssen übereinstimmen** - der
  Server ist Master, Client darf nicht „cheaten".
- Mechanik-Patterns: Sequencing, Pairing, Timing, Filter-by-Criterion,
  Subset-by-Constraint, Spot-the-Bug, Stability-Balance, Click-to-Cycle-Sort.
- **Alle 8 Tasks haben Mini-Games** seit Tier 3.7.

### AI-NPCs / LLM-Layer (Tier 3.9)

- **`app/game/llm.py`**: `LLMClient` Protocol mit zwei Implementierungen:
  - `AnthropicClient` (Default, wenn `ANTHROPIC_API_KEY` gesetzt): Claude Haiku.
  - `LocalOpenAIClient` (wenn `LLM_LOCAL_BASE_URL` + `LLM_LOCAL_MODEL` gesetzt) -
    z. B. Ollama/Gemma 4. Auswahl per Env-Vars in dieser Reihenfolge.
  - 3 s Timeout, urllib statt SDK, alle Exceptions zu `None` geschluckt.
- **`app/game/bots/`**: spielen beide Teams, komplett heuristisch.
  - Bots wissen nur, was `senses.py` hergibt, also das, was ein Mensch an ihrer
    Stelle sähe. `tests/test_bots_knowledge.py` wacht darüber.
  - Release-Bots arbeiten, reparieren, melden und teilen sich bei der Schmelze auf.
    Chaos-Bots täuschen Arbeit vor, sabotieren und schlagen ohne Zeugen zu.
  - Im Meeting schreiben sie höchstens zwei Sätze und stimmen nach Verdacht ab.
  - `decision.py`: Ein LLM darf nur die nächste Aufgabe eines Release-Bots
    vorschlagen. Alles andere bleibt Heuristik.
  - Balance nach Änderungen mit `scripts/simulate_rounds.py` nachmessen.
- **WS-Actions:** `add_bot` / `remove_bot` (host-only, lobby-only).
  Wire-Field `Player.isBot=true` zeigt Bots im Frontend.
- **Wichtig:** LLM-Call läuft im `ThreadPoolExecutor`, blockiert NIE den
  asyncio-Tick. `maybe_consult_llm` submitted Future → fällt heuristisch
  durch → reapt Result beim nächsten Call. Vorher-Bug: 3 s urllib-Timeout
  fror den Tick für ALLE Räume ein. Siehe Tier 3.9.2.1 in der Roadmap.

---

## 5. Game-Mechanics-Cheat-Sheet

### Phasen

`LOBBY → PLAYING → MEETING → VERDICT → PLAYING → … → ENDED → LOBBY` (via Host).

### Rollen (Tier 3.5)

**Release-Team (5):** Developer, DevOps Engineer, QA Lead, Scrum Master,
Caffeine Collector. Jede mit `strength_categories`, `weak_categories`,
Coffee-Profil und meist einer aktiven Fähigkeit (1×/Runde).

**Chaos-Agenten (3):** Vibe Coder (AI/Code), Rogue Consultant (Process/Scope),
Shadow Admin (Infra). Unterscheiden sich nur in `available_sabotages`.

**Singleton-Caps:** DevOps, QA, Scrum Master, Caffeine Collector - max. 1×
pro Runde. Lobby-Wunschrolle wird best-effort respektiert; Chaos-Wunsch
wird silently ignoriert (Geheimhaltung).

### Persönliche Tasks (Tier 3.5)

- Jeder Spieler kriegt **3 Tasks** beim Rundenstart in `assigned_task_ids`.
- Release: 2 strength-passend + 1 random. Chaos: 3 plausible Fake-Tasks.
- Server validiert NICHT, ob du nur eigene Tasks machst - andere Tasks gehen
  auch, nur langsamer (kein Hard Sackgassen-Lock).

### Coffee-Energy (Tier 3.5)

- Jeder Spieler hat eigene `coffee_energy` (0..max). Ohne Nachschub reicht sie von
  voll bis leer rund 4 Minuten, geteilt durch `role.coffee_decay_modifier`. In der
  Lava kommen 8 pro Sekunde dazu.
- < 15 → Speed-Penalty + Movement-Slowdown. ≥ 80 → Task-Bonus.
- Refill: `refill_coffee`-Task (eigene + Splash für Nachbarn) · Coffee-Run-
  Ability (Caffeine Collector) · `coffee_outage`-Sabotage begrenzt alle auf 40 % ihrer Max-Energy.
- Globaler `coffee_level` ist davon unabhängig - Team-Indicator + Sabotage-
  Trigger für Slack-Down-blockiert-State.

### Sabotagen (Tier 2.7 rework)

9 Sabotagen, jede mit `trigger_object_types`-Tuple. Chaos triggert nur an
einem Task-Anchor mit passendem `object_type` (70 px Radius). Same Anchor wie
Release-Task → Beobachter sehen nur „X arbeitet am Terminal", nicht ob das
Repair, Task oder Sabotage ist.

| Sabotage              | Object-Type                          | Trigger-Ort (`default`)              |
| --------------------- | ------------------------------------ | ------------------------------------ |
| ci_cd_red             | `ci_console`                         | Server Room (an `repair_deployment`) |
| flaky_tests           | `qa_terminal`                        | Open Space (an `fix_unit_tests`)     |
| merge_conflict_storm  | `git_terminal`                       | Open Space (an `review_pr`)          |
| coffee_outage         | `coffee_machine`                     | Kitchen (an `refill_coffee`)         |
| mandatory_meeting     | `meeting_screen`                     | Meeting Room (an `reduce_scope`)     |
| fake_customer_request | `release_console` / `meeting_screen` | Meeting Room                         |
| lights_out            | `monitoring_panel`                   | Server Room (an `analyze_logs`)      |
| comms_outage          | `monitoring_panel` / `ci_console`    | Server Room                          |
| prod_meltdown         | `ci_console` / `monitoring_panel`    | Server Room                          |

`lights_out` und `comms_outage` haben zusätzlich Repair-Panels (70 px).

**Kernschmelze (`prod_meltdown`):** alle Chaos-Rollen, 45 s Sperre zum Start,
Cooldown 120 s. 60 s Countdown, danach gewinnt Chaos. Zwei Hotfix-Punkte müssen
gleichzeitig von zwei Lebenden gehalten sein (12 s pro Druck auf F; bei höchstens
drei Lebenden reicht einer). Alle 10 s läuft ein Raum mit Lava voll.

### Force-Reboot, Vents, Bodies, Voting

- **Force-Reboot:** Chaos in 64 px, nicht durch Wände. Target `is_alive=false`,
  Body bleibt, Cooldown 25 s, zum Rundenstart und nach Meetings mindestens 15 s.
  Es gibt keine Sicherheitszone, auch der War Room schützt nicht.
- **Vents:** Chaos-only Teleport, V-Taste cycelt Verbindungen. 70 px Reach.
- **Body-Discovery:** Lebender in 60 px → Report-Button → Meeting.
- **Meeting:** 60 s, alle Lebenden stehen im War Room, Reporter + Body-Ort + letzte 6 Events im Context-Block.
  Eine Stimme pro Lebendem (re-vote überschreibt). Skip möglich. Geister voten
  nicht.

### Endscreen (Tier 3.7)

`final_summary` mit `perPlayer` (Tasks, Sabotagen, Coffee-Final, Ability-
Used, Alive), `awards` (Pipeline Whisperer, Vibe of the Round, Held der
Kaffeemaschine, Most Suspicious Innocent), `postmortem` (LLM-styled Text aus
`ai_flavor.generate_postmortem`).

---

## 6. Conventions (verbindlich)

### Sprache

- **Kommunikation Deutsch**, knapp. Multiple-Choice-Fragen wenn das die
  Antwort beschleunigt.
- **Code-Comments + Docstrings Englisch** (Codebase ist gemischt - neue
  Dateien folgen dem Stil drumherum).

### Branches & Commits

- **Branches:** `slice/<kurz>` für Roadmap-Slices, `feat/<kurz>` für Features,
  `fix/<kurz>` für Bugfixes. `main` ist Live-Branch (auto-deploy).
- **Worktrees** unter `.worktrees/<branch-basename>/` - per `.gitignore`
  ausgeschlossen.
- **Commit-Style:** Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`,
  `test:`, `refactor:`). Body per Heredoc: `git commit -m "$(cat <<'EOF' …)"`.
- **Co-author-Trailer:** Bei AI-generierten Commits  
  `Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>`  
  am Ende des Commit-Bodies.

### Push & Deploy

- **Niemals ungefragt pushen.** Auch nicht bei zuvor klar erteilter
  Zustimmung für andere Actions. Push ist Deploy → Live-Effekt → User
  bestätigt jedes Mal.
- Direkt auf `main` committen ist OK für Doku/Polish; größere Slices kriegen
  einen eigenen Branch + PR.

### Style-Regeln

- **Keine Emojis** in Code, Doku oder Commit-Messages, ausser explizit
  angefragt.
- **Keine neuen Markdown-Files** ohne expliziten Auftrag (kein
  spontanes `NOTES.md` etc.).
- **Default-write no comments**. Comments nur wenn das WHY non-obvious ist
  (Hidden Constraint, Workaround, surprise factor) - nicht für WHAT.
- **Existing files editen** statt neue zu erstellen.

### Testing

- **Test-Dateien für jedes neue Verhalten.** Wenn du Server-Logik anfasst,
  muss ein pytest-Test rein. Frontend-Visuals sind grenzwertig - Smoke-Coverage
  reicht oft.
- **Failing-Test-First** ist ideal aber nicht vorgeschrieben.
- **`tests/conftest.py`** hat `snap_to_object_for_sabotage(room, pid, sab_id)` -
  benutze das in jedem Test, der `apply_sabotage` aufruft, sonst NOT_NEAR_OBJECT.

---

## 7. Common Gotchas (gelernt durch Schmerz)

### `prettier@3.3.3` ist gepinnt

Lokal frisches `npx prettier` zieht eine neuere Version → reformat-diff bei Markdown-Tabellen
→ CI rot. **Immer mit `--yes prettier@3.3.3` aufrufen** (siehe Commands oben).

### `coffee_level` (global) vs. `coffee_energy` (per-Player)

Beide existieren parallel. `coffee_level` ist Team-Stat (HUD-Pille „Coffee
100 %", Slack-Down-Block-Trigger). `coffee_energy` ist per-Spieler (HUD-Pille
„Du 87", Speed-Modifier-Driver). Verwechseln → falscher Effekt.

### `private_role` / `private_state` LEAKEN sonst

Diese zwei Frame-Typen gehen NUR an den Owner. Jeder Code-Pfad, der `await
manager.broadcast(...)` mit RoleInfo aufruft, ist ein Bug. Es gibt
`manager.send_to_player(room, pid, ...)` für per-Owner-Sends.

### Sabotage-Console wurde **verworfen**

Tier 2.7 hatte erst dedizierte `SabotageConsole`-Anchors auf der Map. Verworfen
(too obvious - wer davorsteht, ist sofort verdächtig). **Aktuelles Modell:**
`object_type` auf Task-Anchors, Sabotage-Definition listet
`trigger_object_types`-Tuple. Code-Spuren der alten Console sind alle weg -
keine Rückfälle bauen.

### Test-Cascade beim Sabotage-Trigger

Vor Tier 2.7 waren `apply_sabotage`-Tests location-agnostisch. Jetzt müssen
sie den Chaos-Spieler an den passenden Anchor snappen. Helper:
`snap_to_object_for_sabotage(room, chaos_id, "ci_cd_red")`. Wer das vergisst
→ 33 Tests fallen kaskadiert mit `NOT_NEAR_OBJECT`. Nicht den Helper
auf-locken - wir wollen den Gate-Test grün halten.

### Map ohne `objectType` → Legacy-Path

Backwards-compat: Maps mit _zero_ typed Anchors fallen zur „from-anywhere"-
Sabotage zurück. Editor-Maps (im Browser gebaut) brechen also nicht.
`has_typed_anchors()` in `app/game/controllers/sabotages.py` ist die Gate-Funktion.

### Movement-Speed-Multiplier ist nur Penalty

`movement_speed_multiplier(role, coffee)` gibt **1.0 bei voller Coffee** zurück -
kein Movement-Bonus. Sonst kippten alle Speed-Tests. Task-Speed darf
boost-en (`task_speed_multiplier`), Movement nicht.

### `coffeeEnergy` ist Float, `coffee_level` ist Int

Pydantic-Modelle entsprechend. `Player.coffee_energy: float`, room-level
`coffee_level: int`. Beim Mischen passieren sonst Type-Errors in Tests.

### Mehrere Mini-Game-Sessions pro Spieler verboten

`active_mini_games[player_id]` ist `dict[str, MiniGameSession]` mit Single-
Owner. Wer ein zweites startet → `MINI_GAME_ALREADY_ACTIVE`-Error. Ist
Absicht - die Modal-UI wäre sonst overlapped.

### Bots: Stuck-Handling behalten

`bots/navigation.py` plant auf einem Raster mit Wänden und Möbeln, Bots laufen
also um Tische herum. **`_check_stuck` bleibt trotzdem drin:** Kommt ein Bot
1,2 s nicht vom Fleck, verwirft er sein Ziel und meidet die Aufgabe eine Weile.
Wer den Bot-Code anfasst: nicht ausbauen, es ist das Netz für alles, was das
Raster nicht vorhersieht.

### Bots dürfen nicht schummeln

Bot-Gehirne lesen nie Team, Rolle, Position oder `is_alive` anderer Spieler aus dem
Room, sondern fragen `senses.py`. Für den öffentlichen Stand gibt es
`room.is_known_alive(pid)`.

### Aufgaben-Belohnung nicht im Client ausrechnen

`TASK_RESPAWN_COOLDOWN` ist 20 s, und der Release-Fortschritt pro Aufgabe sinkt mit
der Teamgröße (`release_gain()` in `controllers/tasks.py`). Der Wert aus der
`TaskDefinition` ist nur die Obergrenze.

### LLM-Call MUSS im Thread-Pool bleiben

`urllib.urlopen` ist sync - direkter Call aus dem `_tick_loop` blockiert
ALLE Räume gleichzeitig. Aktuell läuft jeder LLM-Call via
`BotManager.llm_executor.submit(...)`, das Result wird non-blocking per
`Future.done()` geholt. Wenn jemand das wieder zurück baut, wiederholt sich
der Live-Incident vom 2026-04-28: 3 s Anthropic-Timeout = 3 s Tick-Freeze
für alle Spieler.

### `kinds.json` ist Source of Truth, NICHT die Demo-Kopien

`maps/kinds.json` (Backend) ist autoritativ. Godot-Client zieht via
`/api/kinds` zur Laufzeit (`KindsLoader`), Browser-Frontend dito via
`static/kinds.js`. Die Datei `godot-3d/maps/kinds.json` ist nur Offline-
Fallback (wenn Server nicht erreichbar). **Niemals** Kinds direkt in der
Demo-Kopie ändern - Drift garantiert.

---

## 8. WebSocket-Protocol-Quick-Ref

Vollständige Spec in `docs/PROTOCOL.md`. Hier das Wesentliche zum schnell-
Andocken:

### Incoming (Client → Server)

`join_room` · `rejoin` · `start_game` · `player_input` · `task_hold_start` ·
`task_hold_stop` · `trigger_sabotage` · `repair_sabotage` · `use_vent` ·
`trigger_takedown` · `report_body` · `call_emergency_meeting` · `cast_vote` ·
`skip_vote` · `select_map` · `return_to_lobby` · `leave_room` · `abort_round` ·
`mini_game_input` · `set_preferred_role` · `use_ability` ·
`send_chat` · `send_emote` ·
`add_bot` · `remove_bot` (host-only)

### Outgoing (Server → Client)

`room_joined` · `lobby_state` · `private_role` (Owner-only) · `private_state`
(Owner-only, jeden Tick) · `game_state` (per-Viewer-filtered) · `voting_result`
· `game_ended` · `mini_game_started` (Owner-only) · `mini_game_state` (Owner-
only) · `mini_game_completed` (Owner-only) ·
`chat_message` · `error`

### Wichtige Felder im `game_state.payload`

- `phase` (`lobby`/`playing`/`meeting`/`verdict`/`ended`)
- `players[]`, `bodies[]`: nur was der Empfänger sieht. `roster[]`: alle, mit Namen
- `meltdown` (Countdown, Hotfix-Punkte, geflutete Räume) oder `null`
- `tasks[]` mit `objectType`, `category`
- `sabotages[]` mit `triggerObjectTypes`, `triggerAnchors`, `objectHint`
- `meeting.context` (Reporter, Body, Recent-Events) während MEETING
- `finalSummary` (Per-Player-Stats, Awards, Postmortem) während ENDED
- `voting_result.lastWords` (AI-flavored Eliminations-Zitat, team-spezifischer Pool)

### Error-Codes (subset)

`NOT_HOST` · `WRONG_PHASE` · `NOT_ENOUGH_PLAYERS` · `NOT_CHAOS_AGENT` ·
`NOT_NEAR_OBJECT` · `NOT_IN_WAR_ROOM` · `COMMS_DOWN` · `SABOTAGE_ON_COOLDOWN` ·
`PLAYER_ELIMINATED` · `NO_ABILITY` · `ABILITY_ALREADY_USED` ·
`MINI_GAME_ALREADY_ACTIVE` · `MELTDOWN_ACTIVE` · `CHAT_RATE_LIMIT` ·
`REJOIN_NOT_AVAILABLE` · `SEAT_TAKEN_OVER` · `PLAYER_OFFLINE` · `SERVER_BUSY` ·
`SERVER_FULL` · `BAD_MESSAGE`

---

## 9. Workflow für neue Slices

1. **Roadmap lesen** (`docs/ROADMAP.md`). Welcher Slice ist next? Nichts
   eigenmächtig vorziehen.
2. **Branch:** `git checkout -b slice/<kurztitel>` (oder `feat/`).
3. **Worktree** unter `.worktrees/<branch>/` wenn parallel zu anderem Slice
   gearbeitet wird.
4. **Spec/Plan** nur für Slices > 1 Tag Aufwand. Kleinere → direkt los.
5. **Implementieren.** TDD wenn sinnvoll. Tests grün halten oder fixen.
6. **Lint + Format** lokal: `uv run ruff check . && uv run ruff format .` +
   `npx --yes prettier@3.3.3 --write …`.
7. **Tests:** `uv run pytest && npx vitest run`.
8. **Commit** mit conventional Prefix + Co-Author-Trailer wenn AI-generiert.
9. **Pause vor Push.** User fragen: "OK zum Push und Live-Deploy?".
10. **Nach Merge auf main:** `scripts/deploy_smoke.py` gegen die öffentliche Adresse.
    Roadmap-Eintrag updaten (`✅ done`).

---

## 10. Doku-Index: wo was steht

| Datei                                    | Was drin steht                                                |
| ---------------------------------------- | ------------------------------------------------------------- |
| `AGENTS.md`                              | DIESE DATEI - Agent-Onboarding (Single Source of Truth)       |
| `CLAUDE.md`                              | Pointer auf AGENTS + Claude-spezifische Erinnerungen          |
| `README.md` (root)                       | Repo-Quickstart für Menschen                                  |
| `CONTRIBUTING.md` (root)                 | Wie ein Mensch mitcodet                                       |
| `docs/ROADMAP.md`                        | Tier 0–7 mit Status, Slice-IDs, Stand                         |
| `docs/ARCHITECTURE.md`                   | Backend + Frontend-Layout, Tick-Loop, Performance             |
| `docs/PROTOCOL.md`                       | Vollständiger WebSocket-Vertrag                               |
| `docs/maps.md`                           | Map-JSON-Schema + MapObject-Kinds                             |
| `docs/DEV.md`                            | Lokale Entwicklung, Worktrees, gh-CLI                         |
| `docs/DEPLOY.md`                         | Docker-Image, CI-Pipeline, Coolify, Umgebungsvariablen        |
| `docs/GAME_OVERVIEW.md`                  | Shareable Markdown-Tour des Spiels                            |
| `docs/GODOT_HANDOFF.md`                  | Onboarding für den Godot-Client                               |
| `docs/GODOT-DEV-WITH-CLAUDE.md`          | Workflow-Quick-Ref für KI-Agenten am Godot-Client             |
| `docs/ASSET_SPEC.md`                     | Asset-Pipeline-Konvention (Pivot/Polycount/Kinds-Workflow)    |
| `docs/HOWTO-{ROLE,SABOTAGE,MINIGAME}.md` | Code-Walks für die häufigsten Erweiterungen                   |
| `static/spielprinzip.html`               | Web-Variante der Game-Tour mit Screenshots                    |
| `merge_conflict_mayhem_project/`         | Historisches Design-Paket + externes Feedback - nicht aktuell |

---

## 11. Anti-Patterns (don't)

- **Spiellogik in den Client legen.** Wenn der Renderer entscheidet ob ein
  Take-Down erlaubt ist → Bug. Server gates everything.
- **Globalen Game-State im Client mutieren.** `state.players` ist read-only
  Snapshot. Bei Bedarf Server-Action senden.
- **Public-broadcast von `private_role`/`private_state`.** Leak.
- **Map-Anchors hardcoden.** Positions kommen IMMER aus `maps/*.json` via
  `task_position_map`. Editor muss den Code mitführen können.
- **Feature-Flags / Backwards-Compat-Shims für eigenes Code-Aging.** Wenn ein
  Field unused ist, weg damit. Keine `// removed`-Comments hinterlassen.
- **Specs/Plans für triviale Slices schreiben.** Roadmap reicht; Spec/Plan
  nur > 1 Tag Aufwand und nur in `docs/superpowers/specs/` (vom Brainstorming-
  Skill produziert).
- **Eigenmächtig pushen.** Auch nicht bei vorheriger Zustimmung. Jedes Push =
  jedes Mal nachfragen.
- **`pip` / `poetry` / venv.** Wir benutzen `uv`. Punkt.
- **Emojis im Output / Code / Doku.** Ausser explizit angefragt.

---

## 12. Quick-Sanity-Check beim Onboarden

Wenn du diesen Repo zum ersten Mal anfasst, lauf:

```bash
uv run pytest                # alles grün?
npx vitest run               # alles grün?
uv run ruff check .          # All checks passed?
uv run mypy app/             # Success?
npx --yes prettier@3.3.3 --check 'static/**/*.{js,css,html}' '*.md' 'docs/**/*.md' 'CONTRIBUTING.md' 'README.md'
                             # All matched files use Prettier code style?
```

Wenn alle fünf grün sind, bist du synchron. Sonst - _das_ zuerst fixen, nicht
einen Patch oben drauf.

---

**Stand: Dezember 2026.** Version 2 ("Prod ist Lava"): Sicht mit Wänden, Kernschmelze,
Bots für beide Teams, neuer Godot-Client, Deploy als Container. Was als Nächstes kommt,
steht in `docs/ROADMAP.md`.
