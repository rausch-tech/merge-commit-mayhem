# Architecture

High-Level-Overview von Merge Conflict Mayhem. Wenn du gerade neu im Repo bist und verstehen willst _wieso es so gebaut ist_, lies das hier zuerst.

---

## 1. Architektur-Nordstern

> **Python entscheidet. Der Client zeigt nur an.**

Drei harte Regeln:

1. **Backend ist autoritativ für allen State.** Keine Spiellogik im Client.
2. **WebSocket-Protokoll ist client-agnostisch.** Browser-JS und Godot/GDScript sprechen exakt das gleiche.
3. **Öffentlicher `game_state` enthält nie geheime Rollen.** Rollen kommen nur via privates `private_role`-Event.

Begründung: Es gibt zwei Clients, Godot (Hauptclient) und den leichten 2D-Client. Steckte Spiellogik im Frontend, müssten wir sie doppelt bauen, und beide liefen auseinander. Dazu kommt die Geheimhaltung: Was ein Spieler nicht sehen darf, schickt der Server gar nicht erst.

---

## 2. Komponenten

```text
┌────────────────────────────────────────────────────────────────────┐
│                        FastAPI Process                             │
│                                                                    │
│   ┌──────────────┐       ┌────────────────┐    ┌──────────────┐   │
│   │ /ws endpoint │ ◀───▶ │ ConnectionMgr  │    │ Tick Loop    │   │
│   │ websocket    │       │ (per-ws state) │    │ (asyncio,    │   │
│   │ handlers     │       │                │    │  20 Hz)      │   │
│   └──────┬───────┘       └────────┬───────┘    └───────┬──────┘   │
│          │                        │                    │          │
│          └─────────► GameRegistry ◀────────────────────┘          │
│                            │                                       │
│                       (room_code → GameRoom)                       │
│                            │                                       │
│                ┌───────────┴────────────┐                          │
│                ▼                        ▼                          │
│         ┌───────────┐            ┌───────────┐                     │
│         │ GameRoom  │     ...    │ GameRoom  │                     │
│         │  ABCD     │            │  XYZP     │                     │
│         │           │            │           │                     │
│         │ - phase   │            └───────────┘                     │
│         │ - players │                                              │
│         │ - tasks   │                                              │
│         │ - sabotag.│                                              │
│         │ - votes   │                                              │
│         │ - timer   │                                              │
│         └───────────┘                                              │
│                                                                    │
│   ┌────────────────────────────────────────────────────────────┐   │
│   │  Static-Files: /, /static/, /images/, /sounds/, /godot/    │   │
│   └────────────────────────────────────────────────────────────┘   │
└────────────────────────────────────────────────────────────────────┘
       ▲                                  ▲
       │ wss://...                        │ https://.../static/...
       │                                  │
   Browser-Client                    Godot-Client
   (Vanilla JS + Canvas)             (3D + GDScript)
```

Beide Clients sprechen das gleiche WebSocket-Protokoll. Der Godot-Client zieht die Kinds-Registry zur Laufzeit per HTTP vom Backend, die Map kommt mit `room_joined`. Ein Server bedient beide, auch gemischt in einem Raum.

---

## 3. Datenfluss pro Tick

20 Hz, also alle 50 ms (`app.main:_tick_loop`):

```text
for room in registry:
    room.tick(dt)
        PLAYING:
            bots.tick                    Bots setzen ihren input_state, wie Menschen
            movement.tick_movement       Eingabe, Tempo, Kollision, Map-Grenzen
            tasks.tick                   Fortschritt, Abschluss, Sperrzeiten
            sabotages.tick               Cooldowns, Panels
            meltdown.tick                Countdown, Hotfix-Punkte, nächster Raum in Lava
            social.tick                  Emotes und "busy" laufen ab
            movement.tick_takedown_cooldowns + tick_coffee_energy
            Restzeit, getrennte Spieler, Siegbedingungen
        MEETING:
            Restzeit, Bots (Chat und Stimmen), Auflösung wenn alle gestimmt haben
        VERDICT:
            5,5 s Pause, nur ihre eigene Uhr läuft
    game_state und private_state an jeden Menschen, einzeln gefiltert
    dann Ereignisse: Chat, Minispiel, Abstimmungsergebnis, Rundenende
```

Das Tick-Loop ist ein einziger asyncio-Task für alle Räume. Eine Exception in einem Raum hält die anderen nicht auf.

**Der Tick wartet auf nichts.**

- **Sockets:** Jede Verbindung hat ihre eigene Sendewarteschlange (`app/ws.py`). Kommt ein Client nicht hinterher, ersetzt der neueste Snapshot den wartenden. Nach 45 s ohne Abnahme oder 256 wartenden Frames trennt der Server.
- **Lobby:** `lobby_state` geht höchstens alle 0,2 s an einen Raum und enthält die 75 kB große Map nur, wenn ein Client sie noch nicht hat. Zwölf Leute, die sehr schnell klicken, hielten vorher alle Räume für 9 s an.
- **Fremde Last:** `app/limits.py` begrenzt Nachrichten, Verbindungen und Räume pro Adresse und misst, wie voll der Tick ist. Ist er zu voll, startet keine neue Runde.
- **LLM:** Aufrufe laufen in einem `ThreadPoolExecutor`, der Tick fragt nur `Future.done()`. Ein synchroner Aufruf hat im April 2026 einmal alle Räume für 3 s eingefroren.

### Wer sieht was

`controllers/perception.py` beantwortet, wen ein Spieler gerade sieht: Radius aus `balance.py`, Wände über `vision.can_see()`, Möbel verdecken nicht. Danach werden `players`, `bodies`, `roster` und die Aktivität an Aufgaben für jeden Empfänger gefiltert. Die Bots benutzen dieselbe Funktion.

`game_state` wird direkt aus dem Dict von `public_state_for()` kodiert. `GameStateMsg` beschreibt nur die Form und wird gegen das Dict getestet. Früher lief der State durch das Modell, und unbekannte Felder verschwanden dabei unbemerkt.

---

## 4. Map als Daten

Die Spielkarte ist **kein Code, sondern Daten** in `maps/*.json`. Standard ist `office_complex`, die anderen wählt der Host in der Lobby. Das ist ein bewusstes Design:

- **Single Source of Truth.** Server lädt + validiert mit Pydantic beim Start.
- **An den Client gespiegelt.** Server sendet die Map als Teil von `room_joined`. Client rendert daraus, hardcoded keine Räume oder Wände.
- **Editor-fähig.** Der Browser-Editor unter `/editor` erzeugt JSON direkt im Map-Schema. Auf dem Server speichern geht nur mit `MCM_EDITOR_SAVE=1`, also lokal; sonst antwortet der Endpunkt mit 403.
- **Mod-fähig.** Roadmap-Plan: Tasks/Sabotagen/Rollen analog zu `maps/kinds.json` aus JSON laden, sodass Nicht-Devs Inhalte beitragen können.

Wände stehen nicht im JSON. Der Server leitet sie aus den Raumkanten minus Türen ab (`compute_walls()`), beide Clients spiegeln den Algorithmus fürs Zeichnen (`static/map-geometry.js`, `godot-3d/scripts/fx/wall_geometry.gd`).

`app/game/map_layout.py` berechnet daraus einmal pro Map, was das Spiel sonst noch braucht: Sichtwände, begehbare Stellen neben Schreibtischen, Hotfix-Paare für die Kernschmelze, den Kreis im War Room. Diese Stellen gehen auf die Leitung, nicht die Möbelmitte.

Map-Schema-Detail siehe [`maps.md`](maps.md).

---

## 5. Backend-Layout

```text
app/
├── main.py                 FastAPI app, lifespan, /ws endpoint, all message handlers,
│                           /api/maps + /api/kinds + /api/metrics
├── protocol.py             Pydantic models for incoming/outgoing messages
├── ws.py                   ConnectionManager: Sessions, eine Sendewarteschlange pro Socket
├── static_files.py         vorkomprimierte Dateien (.br/.gz), ETag, COOP/COEP für /godot/
├── limits.py               Grenzen pro Adresse, Tick-Auslastung
└── game/
    ├── balance.py          Balance-Konstanten: Sicht, Cooldowns, Kernschmelze, Chat
    ├── map_layout.py       abgeleitete Geometrie pro Map, gecacht
    ├── vision.py           can_see(): Sichtlinie, reine Funktion
    ├── game_map.py         GameMap Pydantic + load_map + compute_walls + war-room helpers
    ├── game_room.py        Orchestrator: phase, players, lifecycle, tick(),
    │                       win-conditions, public-state serialisation
    ├── runtime.py          Shared dataclasses (TaskRuntime, SabotageRuntime,
    │                       Body, MiniGameSession) + GameRoomError
    ├── controllers/
    │   ├── tasks.py        TasksController - hold-E flow, per-tick progress,
    │   │                   rewards, personal-task allocation, coffee splash
    │   ├── sabotages.py    SabotagesController - trigger / repair / tick,
    │   │                   object-binding (typed anchors)
    │   ├── meeting.py      MeetingController - emergency meetings, voting,
    │   │                   take-downs, body reports, context snapshot
    │   ├── mini_game.py    MiniGameController - start / input / complete /
    │   │                   cancel + pending-events queue
    │   ├── movement.py     MovementController: per-tick step + collision,
    │   │                   coffee decay, current-speed-for, vent teleport
    │   ├── meltdown.py     Kernschmelze: Countdown, Hotfix-Punkte, geflutete Räume
    │   ├── perception.py   wer sieht wen, für Wire-Filter und Bots
    │   └── social.py       Chat, Emotes, "busy" am Terminal
    ├── bots/               Bots für beide Teams (Heuristik, LLM optional)
    │   ├── manager.py      BotManager: lifecycle, tick, stuck handling, LLM-Threads
    │   ├── senses.py       einzige Tür vom Spielzustand zu den Bot-Gehirnen
    │   ├── memory.py       Sichtungen und Indizien, die mit der Zeit verblassen
    │   ├── release.py      Arbeit, Pausen, Reparaturen, Meldungen
    │   ├── chaos.py        Tarnung, Jagd, Flucht, Sabotage
    │   ├── meeting_talk.py Chat lesen, antworten, abstimmen
    │   ├── phrases.py      deutsche Textvorlagen
    │   ├── navigation.py   Laufraster mit Möbeln, gecachte Distanzfelder
    │   ├── state.py        Ziel, Timer und Temperament pro Bot
    │   ├── decision.py     LLM schlägt die nächste Aufgabe vor (nur Release)
    │   └── chat_writer.py  LLM formuliert die Meeting-Sätze, Prüfung und Grenzen
    ├── llm.py              LLMClient Protocol + AnthropicClient + LocalOpenAIClient
    ├── kinds_registry.py   maps/kinds.json single source of truth + /api/kinds
    ├── metrics_export.py + metrics_aggregate.py  per-day JSONL + /api/metrics
    ├── ai_flavor.py        LLM-styled last words + postmortem template
    ├── minigames/          Per-task plugins (test_suite_repair, cable_pairing, …)
    ├── models.py           Phase enum + Player domain model (mit is_bot)
    ├── room_code.py        4-char ABCD generator (alphabet without I/O)
    ├── roles.py            5 release + 3 chaos roles + assign()
    ├── sabotages.py        SabotageDefinition + speed constants
    ├── tasks.py            TaskDefinition + interaction constants
    ├── voting.py           tally() + chaos-eliminated check (pure helpers)
    └── walls.py            wall-segment generators + axis-aligned collision
```

**Trennungs-Prinzip:** `game_room.py` ist der Daten- und Lifecycle-Halter; jeder Controller besitzt seine Domänen-Regeln und greift via `self._room.<feld>` auf den geteilten State zu. Hard-split in Slice 2 des v1-Hardening-Releases - vorher war alles als Methoden-Wand auf `GameRoom` (~2k LoC).

`game_room.py` kennt weiterhin keine FastAPI, keine WebSockets, keine JSON-Wire - nur `main.py` und `ws.py` kennen das Transport-Layer. Tests sprechen `room.apply_<x>(...)` direkt an, ohne `TestClient`.

**Wenn du Domain-Logik anfasst:** finde den richtigen Controller über die Methode (z.B. `apply_sabotage` → `SabotagesController.trigger`). `GameRoom` selbst behält dünne Delegator-Methoden für die WS-API; das ist die Stabilitäts-Garantie für den Wire-Vertrag.

**HOWTO-Guides** für die häufigsten Erweiterungen:

- [`HOWTO-SABOTAGE.md`](HOWTO-SABOTAGE.md): neue Sabotage hinzufügen
- [`HOWTO-MINIGAME.md`](HOWTO-MINIGAME.md): neues Mini-Game-Plugin
- [`HOWTO-ROLE.md`](HOWTO-ROLE.md): neue Rolle definieren

---

## 6. Clients

### 6.1 Godot (`godot-3d/`, Hauptclient)

Struktur und Regeln stehen in [`GODOT_HANDOFF.md`](GODOT_HANDOFF.md). Kurz: `main.gd` führt durch Start und Lobby, `world.gd` verdrahtet Server-Nachrichten, Tasten und HUD. Darstellung und Effekte liegen in `scripts/fx/`, die Oberfläche in `scripts/ui/`, Ton in `scripts/audio/`. Ausgeliefert wird er als Web-Export unter `/godot/`.

### 6.2 2D-Client und Webseiten (`static/`)

```text
static/
├── landing.html · landing.js · landing.css    /  (mit kleiner Kernschmelze-Demo)
├── spielprinzip.html · .css                   /spielprinzip, alle Regeln
├── index.html · styles.css                    /play
├── editor/                                    /editor (2D-Canvas + Three.js-Vorschau)
│   └── save-error.js                          Speichern auf dem Server, lesbare Fehler
│
├── main.js              Einstieg: State und Verteilung der Server-Nachrichten
├── ws.js                WebSocket mit automatischem Neuverbinden
├── session.js           Raum, Spieler-Id und rejoinToken dieses Tabs
├── client-links.js      gibt es /godot/? Einladungslink, ?room=CODE
├── lobby.js             Startbildschirm, Solo-Schnellstart, Warteraum
├── errors.js            deutscher Text pro Fehlercode
│
├── render.js            Kamera, Spieler, Overlays
├── static-layer.js      Boden, Wände, Möbel, einmal gezeichnet und gecacht
├── furniture.js         Zeichnungen pro Möbel-Kind
├── map-geometry.js      Wände aus Räumen und Türen
├── interpolation.js     Puffer zwischen den Snapshots
├── vision.js            Sichtpolygon für den Nebel
├── lava.js              geflutete Räume
├── sprites.js · kinds.js
│
├── input.js · touch-controls.js    Tastatur, Joystick
├── proximity.js · actions.js       was ist in Reichweite, passende Buttons
├── takedown.js · report.js · sabotages.js
├── hud.js · tasks.js · eventfeed.js · alerts.js · emotes.js · chat.js
├── mates.js             Chaos-Partner benennen
├── role_intro.js · meetings.js · endscreen.js · menu.js · audio.js
└── minigames/           ein Plugin pro Aufgabe, Gegenstück zum Server
```

Jede Klasse gehört zu einem Stück Oberfläche und reagiert auf Snapshots. Namen und Chat anderer Spieler werden nur als Text gesetzt, nie als HTML. Schriften liegen im Repo, die Seiten laden nichts von Dritten.

---

## 7. Wieso Vanilla JS und nicht React/Vue/...?

Bewusste Entscheidung:

- **Der 2D-Client ist die leichte Variante.** Optik und neue Ideen landen im Godot-Client.
- **Keine Build-Pipeline.** `uvicorn` liefert die Dateien direkt aus, Browser-Refresh genügt.
- **Lesbar von außen.** Wer den Code zum ersten Mal sieht, braucht keine Framework-Kenntnisse.

---

## 8. Test-Strategie

| Schicht                                 | Tool                            | Coverage-Stand                                              |
| --------------------------------------- | ------------------------------- | ----------------------------------------------------------- |
| Domain (`app/game/*`)                   | pytest                          | rund 95 % auf `app/game/`, 88 % als CI-Gate-Floor           |
| Protokoll (`app/protocol.py`)           | pytest                          | Schemas, dazu jedes Feld über einen echten WebSocket        |
| Transport (`app/ws.py` + `app/main.py`) | pytest mit FastAPI `TestClient` | End-to-End-Flows (lobby join, start, voting, add_bot, etc.) |
| Frontend (`static/*.js`)                | vitest + happy-dom              | rund 180 Tests (Regeln der Anzeige, Editor, Mini-Games)     |
| Godot-Scripts (`godot-3d/scripts/*`)    | headless laden (CI-gate)        | prüft via `scripts/godot-check.sh`, ob jedes Skript lädt    |

Kritische Test-Patterns:

- **Lifespan-aware Tests.** Wenn ein Test den Tick-Loop erwartet, muss er `with TestClient(app) as client:` nutzen - sonst läuft die Lifespan nicht und der Tick-Task existiert nicht.
- **Bots wissen nichts Geheimes.** Zwei Räume mit gleichem Seed unterscheiden sich nur in etwas Unsichtbarem, der Bot muss sich gleich verhalten (`tests/test_bots_knowledge.py`).
- **Balance** misst `scripts/simulate_rounds.py` über viele Runden nur mit Bots.
- **Deterministische rng.** Rollen-Verteilung nimmt optionalen `rng=random.Random(seed)` für reproduzierbare Tests.

---

## 9. Deploy-Pfad

GitHub Actions baut ein Docker-Image mit Server, 2D-Client und Godot-Export, testet den laufenden Container und rollt es bei jedem Push auf `main` aus. Bauen und Konfigurieren: [`DEV.md`](DEV.md). Genau ein Prozess, weil alle Räume im Speicher leben.

---

## 10. Offene Architektur-Fragen

1. **JSON-Config für Tasks/Sabotagen/Rollen.** `kinds.json` ist das erste Beispiel. Tasks, Sabotagen und Rollen analog auszulagern macht Beiträge ohne Code möglich.
2. **Mehr als ein Prozess.** Räume leben im Speicher eines Prozesses. Das reicht, bis die Zahl gleichzeitiger Runden es widerlegt, und kostet bei jedem Deploy die laufenden Runden.
3. **Snapshot-Größe.** Jeder Client bekommt 20-mal pro Sekunde den vollen Stand, unkomprimiert rund 140 kB/s. Deltas wären möglich, sind aber bisher nicht nötig.

Reihenfolge siehe [`ROADMAP.md`](ROADMAP.md).

---

## 11. Performance (Stand Dezember 2026)

Kosten eines Ticks mit 12 menschlichen Zuschauern, einschließlich Sichtfilter und Serialisierung, auf einer stark ausgelasteten Entwicklungsmaschine:

| Wert             | Ergebnis         | Budget |
| ---------------- | ---------------- | ------ |
| Minimum          | 1,1 bis 1,4 ms   | 50 ms  |
| Median           | 2 bis 3,5 ms     | 50 ms  |
| p99              | 3,3 bis 6,8 ms   | 50 ms  |
| 11 Bots, Schnitt | 0,23 bis 0,28 ms | 50 ms  |

Unter noch höherer Last stieg das p99 bis 14 ms. **Mehrere Runden:** 25 gleichzeitige Runden mit je einem Menschen und fünf Bots auf `office_complex` brauchten 38 von 50 ms pro Tick, der Abstand der Snapshots blieb bei p95 55 ms. Deshalb laufen höchstens 25 Runden (`MCM_MAX_RUNNING_ROUNDS`), offene Räume sind bis zu 200 erlaubt. Auf dem Zielhost ist das nicht gemessen, `GET /healthz` zeigt dort `tickMs`.

Nicht abgedeckt: echte Netzlatenz, Proxy, Bildrate der Clients.

Das synthetische Skript misst Tick und Payload ohne Netzwerk:

```bash
uv run python scripts/perf_baseline.py --players 12 --seconds 20
```
