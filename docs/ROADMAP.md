# Merge Conflict Mayhem: Roadmap

> **Vision:** Ein Among-Us-artiges Social-Deduction-Game für Tech-Teams. Statt einer Raumstation: ein Software-Büro mitten im Release. Statt Crewmates und Imposter: Release-Team und Chaos-Agenten. Mit der Mechanik-Klarheit von Among Us und der Insider-Komik eines Engineering-Teams in der Krise.

Dieses Dokument ist der **eine** Plan. Es ist die Wahrheit über den Stand und die Reihenfolge. Andere Docs erklären Sub-Themen (Map-Schema, Contributing, Architektur), aber Roadmap und Status leben hier.

---

## Stand (Dezember 2026)

|              |                                                                                                                                             |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------------------- |
| **Repo**     | https://github.com/rausch-tech/merge-commit-mayhem (public seit 2026-05-15)                                                                 |
| **Version**  | 2 ("Prod ist Lava"), auf dem Branch `feat/prod-is-lava-2`, noch nicht veröffentlicht                                                        |
| **Adresse**  | https://prod-is-lava.dev, 3D-Client unter `/godot/`, 2D-Client unter `/play`. **Nicht erreichbar mit Version 2, bis der Umzug fertig ist.** |
| **Tests**    | rund 1000 Backend- und 180 Frontend-Tests grün, rund 95 % Coverage auf `app/game/`                                                          |
| **Stack**    | Python 3.12 + FastAPI + WebSockets, Godot 4.6 (WebGL 2), Vanilla JS + Canvas, Three.js nur im Editor                                        |
| **CI-Gates** | pytest + Coverage 88 %, ruff, mypy, prettier 3.3.3, vitest, godot-check, Web-Export, Docker-Image mit Smoke-Test                            |

**Was spielbar ist:** 4 bis 12 Spieler, Menschen und Bots gemischt, vier Maps, 5 + 3 Rollen, 8 Aufgaben mit Minispiel, 9 Sabotagen samt Kernschmelze, Sicht mit Wänden, Take-Down, Schächte, Meetings mit Chat, Geister, Endscreen mit Auszeichnungen. Eine Solo-Runde gegen Bots startet mit einem Klick.

**Was noch niemand geprüft hat:** eine Runde mit mehreren echten Menschen in Version 2, die Bildrate auf echter Grafikhardware und auf Handys, Safari und iOS, der Klang mit menschlichen Ohren, und wie viele Runden der Zielserver trägt (Entwicklerrechner: 25).

---

## Architektur (high-level)

> **Python entscheidet. Der Client zeigt nur an.**

- **Server** (FastAPI + WebSocket) ist autoritativ für **allen** State. 20-Hz-Tick-Loop berechnet Positionen, Task-Progress, Sabotage-Cooldowns, Win-Conditions.
- **Clients** (Godot als Hauptclient, 2D-Canvas als leichte Variante) senden nur Inputs und zeigen empfangene Snapshots. Keine Spiellogik im Frontend.
- **Map als JSON** in `maps/*.json`. Server lädt + validiert beim Start, schickt Karte beim Join an den Client. `maps/kinds.json` ist Single Source of Truth für MapObject-Kinds inklusive Asset-Pfaden pro Client. Mod-tauglich, Editor-fähig.
- **WS-Protokoll** ist client-agnostisch. Beide Clients spielen auf demselben Server, auch gemischt in einem Raum.
- **Neue Optik nur in Godot.** Der 2D-Client bleibt schlank, einen dritten Client gibt es nicht.

Detail siehe `docs/maps.md` (Map-Schema), `docs/PROTOCOL.md` (vollständiger WS-Vertrag) und `docs/ARCHITECTURE.md` (Backend-Innenleben).

---

## Roadmap

Tier 0 bis 4 und Version 2 sind gebaut. Tier 5 bis 7 sind die offenen Phasen.

### Gebaut: Version 2 "Prod ist Lava"

| Bereich     | Was geliefert wurde                                                                                                                                                       |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Regeln**  | Sicht mit Wänden, Kernschmelze, Chat und Emotes, Chaos-Agenten kennen sich, Kaffee und Cooldowns neu abgestimmt, Standard-Map `office_complex`                            |
| **Bots**    | beide Teams, eigenes Gedächtnis, Gespräche im Meeting, möbelbewusstes Laufen. Simuliert mit 6 Bots: im Schnitt 5,3 bis 6,6 Minuten, Chaos gewinnt 26 bis 57 % je nach Map |
| **Godot**   | neue Welt und neue Oberfläche, Musik und Sounds, Touch, kleinerer Export ohne Threads                                                                                     |
| **2D, Web** | neu gezeichneter 2D-Client, Startseite und Regelseite, Einladungslink                                                                                                     |
| **Betrieb** | ein Container, CI baut, testet und veröffentlicht das Image, Coolify zieht es. In Betrieb genommen ist das noch nicht                                                     |

Design und Vertrag: [`superpowers/specs/2026-12-26-prod-is-lava-2-design.md`](superpowers/specs/2026-12-26-prod-is-lava-2-design.md).

### Done (Tier 0–4)

<details>
<summary><b>Tier 0–4 abgeschlossen.</b> Vom Foundation-Cleanup bis zum vollständigen Godot-3D-Client mit Feature-Parität. Click to expand für die per-Tier-Highlights.</summary>

| Tier                         | Was wurde geliefert                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| ---------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **0** Foundation Cleanup     | Lint+CI+Test-Gates, Doku-Block (`PROTOCOL.md`, `ARCHITECTURE.md`, `DEPLOY.md`, `DEV.md`), Deploy-Script, Reconnect (30 s grace), Auto-Deploy auf EC2.                                                                                                                                                                                                                                                                                                  |
| **1** Core-Mechaniken        | Map 4800×3200, Eventfeed, Incidents-Stat, 4 zusätzliche Tasks, 3 zusätzliche Sabotagen, 4–12 Spieler mit Multi-Chaos, Map-Editor (Phase 1), Multi-Map-Support, In-Game-ESC-Menü.                                                                                                                                                                                                                                                                       |
| **2** Among-Us-Features      | Take-Down (Force-Reboot), Body-Discovery+Report, Vents, Lights-Sabotage mit Vignette, Comms-Sabotage, Spectator-Mode, **Sabotage-Object-Binding** (jede Sabotage an Task-Anchor mit passendem `objectType`).                                                                                                                                                                                                                                           |
| **3** Mini-Games             | Mini-Game-Framework (Server-authoritative), 6 von 8 Tasks mit eigenen Plugins (Sequencing/Pairing/Timing/Filter/Subset, Test-Suite/Cables/Coffee/Logs/Scope).                                                                                                                                                                                                                                                                                          |
| **3.5** Persona-Layer        | 5 Release + 3 Chaos Rollen mit Stärken/Schwächen-Multipliern, Coffee-Energy pro Spieler mit Decay/Penalty/Bonus, persönliche Task-Backlogs (3 pro Spieler), aktive Abilities 1×/Runde, Role-Intro-Modal, Lobby-Rollen-Wunsch.                                                                                                                                                                                                                          |
| **3.6** Meeting + AI-Flavor  | Meeting-Kontext (Reporter, Body, RecentEvents), Object-Bound-Sabotage als Tier-2.7-rework (statt dedizierter Console), AI-Flavor-Pools für Eventfeed + Last-Words.                                                                                                                                                                                                                                                                                     |
| **3.7** Endscreen + Metriken | Endscreen-Story mit Awards + Per-Player-Stats, AI-Postmortem-Generator, restliche 3 Mini-Games (Diff-Review, Stability-Balance, Release-Notes), JSONL-Metrik-Export via `/api/metrics`.                                                                                                                                                                                                                                                                |
| **3.8** Map-Toolchain        | Browser-Editor mit 2D + Three.js-3D-Vorschau Side-by-Side, Server-Save-API, prozedurale Floor-Texturen, Door-Frames, **`maps/kinds.json` als Single Source of Truth** für MapObject-Kinds (alle 4 Konsumenten lesen dynamisch), zwei populierte Maps (office_complex 390 Objekte, datacenter 147), `ASSET_SPEC.md`.                                                                                                                                    |
| **3.9** AI-Integration       | LLM-Provider-Abstraction (Anthropic Cloud + Local OpenAI-kompatibel), AI-NPC-Bots als Lobby-Filler (Heuristik + LLM-Intent, ThreadPoolExecutor für non-blocking Calls), `LLMClient` Protocol mit 3 s Timeout und Fallback auf Heuristik.                                                                                                                                                                                                               |
| **4** Godot-3D-Client        | Vollständige Feature-Parität zum Browser-Client: Lobby (Map-Auswahl, Rollen-Präferenz, AI-NPC-Buttons), Map-Render mit KayKit-Meshes (25/25 Kinds), Character-Movement mit Lerp 35 + Snap-on-Pushback, alle 8 Mini-Games, Sabotage-Buttons, Meeting+Voting, Endscreen, Among-Us-Mechaniken (Vents, Take-Down, Body-Report, Lights/Comms-VFX, Spectator), Auto-Reconnect, Polish (Camera-Shake, Phase-Banner, Confetti). Web-Export live auf `/godot/`. |

**Bleibt offen aus Tier 3.9/4** (low-priority backlog, kein Blocker):

- AI-Postmortem mit echtem LLM (statt Templates), AI-Game-Master / Live-Commentary, AI-Meeting-Summary
- DevOps-Theme-Spezial-Meshes als Flavor-Layer über die KayKit-Defaults

</details>

### Tier 5: Polish + Distribution

**Ziel:** „echt fertig"-Niveau. Was zwischen Beta und „würde ich öffentlich zeigen" liegt.

| #   | Was                                                                                                                               | Aufwand / Stand                                                |
| --- | --------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------- |
| 5.1 | **BGM**: kuratierte Tracks, Mute-Toggle, Volume-Slider                                                                            | gebaut (Godot), Klang noch nicht von Menschen abgenommen       |
| 5.2 | **Mobile-Layout** (Tablet 1024px) + Touch-Controls (virtual joystick)                                                             | gebaut, auf echten Geräten ungetestet                          |
| 5.3 | **Account-System** (light) - Profil mit Skin-Auswahl, Win-Stats                                                                   | 3–5 Tage                                                       |
| 5.4 | **Custom Skins**: neben Color auch Hat-/Pet-Variationen, kosmetisch                                                               | 2–3 Tage                                                       |
| 5.5 | **Bessere Animationen**: Reaction-Idles, Walking-Wackel, Death-Pose                                                               | ongoing                                                        |
| 5.6 | **Lobby-Link-Sharing**: URL mit Raumcode, evtl. QR                                                                                | gebaut (Link, ohne QR)                                         |
| 5.7 | **Better Error-Handling**: Toast-System mit Severity-Levels                                                                       | 0.5 Tag                                                        |
| 5.8 | **Settings-Menü**: Sound, Sprache, Tastenkonfiguration                                                                            | Ton, Grafik, Vollbild gebaut (Godot); Sprache und Tasten offen |
| 5.9 | **Endscreen-Awards**: „Held der Kaffeemaschine", „Pipeline Whisperer", „Most Suspicious Innocent", basierend auf Per-Player-Stats | gebaut                                                         |

**Done-Kriterium:** Spielt sich auf Desktop + Tablet flüssig. Sieht poliert aus. Es gibt Wiederspielwert (Awards, Skins, Stats).

### Tier 6: Community + Mod-Support

**Ziel:** Anderer Devs in deinem Team können Inhalte beitragen ohne Code-Touch.

**Pattern (geblueprintet durch Tier 3.8.7):** JSON unter `maps/<thing>.json` als single source of truth → Pydantic-Registry-Modul (`app/game/<thing>_registry.py`) mit fail-loud loader → `GET /api/<thing>` Endpoint → Pydantic-field_validator gegen Registry + Frontend liest dynamisch. Tests lesen die produktive JSON von disk + seed via `_seedFromRegistryForTests`. Drift-resistant per Konstruktion.

| #   | Was                                                                                                                                                                                                                                            | Aufwand  |
| --- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------- |
| 6.1 | **Tasks aus JSON** (`maps/tasks.json` o.ä.) - Reward-Werte, Räume, Dauern, Mini-Game-Bindung. Folgt dem 3.8.7-Pattern.                                                                                                                         | 1 Tag    |
| 6.2 | **Sabotagen aus JSON** (`maps/sabotages.json`) - Cooldown, Effekte, allowed_trigger_object_types. Folgt dem 3.8.7-Pattern.                                                                                                                     | 1 Tag    |
| 6.3 | **Rollen aus JSON** (`maps/roles.json`) - Team, Description, available_sabotages, Spezial-Fähigkeiten, Stärken/Schwächen-Kategorien. Folgt dem 3.8.7-Pattern.                                                                                  | 1.5 Tage |
| 6.4 | **Eventtexte aus JSON** (`event_texts.json`) - Pool pro Event-Typ, zufällig                                                                                                                                                                    | 0.5 Tag  |
| 6.5 | **Map-Editor Phase 2**: durch Tier 3.8 vorgezogen: Live-Preview (Server-Save → sofort spielbar), Validation-Strip, 3D-Vorschau                                                                                                                 | done     |
| 6.6 | **Map-Browser**: `GET /api/maps` + Editor-Modal listet alle Karten + lädt direkt; Hot-Reload via Registry-Reload nach Save                                                                                                                     | done     |
| 6.7 | **Erweiterte Rollen**: Data Wizard, Consultant, Shadow Admin, Incident Commander, Caffeine Collector, Bug Squasher, Legacy Oracle, Scrum Master mit Spezial-Fähigkeiten (Auto-Fix Bot, Distract, Speed Boost, Coffee Run, Scan Logs, Rollback) | 2 Wochen |
| 6.8 | **Insider-Gags + Memes**: kuratiert von Sven + Team, im Pool                                                                                                                                                                                   | ongoing  |

**Done-Kriterium:** Person ohne Code-Wissen kann eine neue Sabotage via Pull-Request beitragen. `docs/CONTRIBUTING.md` reicht aus dafür.

### Tier 7: Live-Service-Phase

**Ziel:** Das Game lebt. Wir oder Community erweitern es regelmäßig.

| #   | Was                                                                                 |
| --- | ----------------------------------------------------------------------------------- |
| 7.1 | **Stable Releases + Versioning**: Server hat Version, Client checkt Kompatibilität  |
| 7.2 | **Statistik-Backend**: Per-Player-Stats persistieren, Win-Rate, Lieblings-Rolle     |
| 7.3 | **Saisons / Events**: temporäre Maps, Theme-Roll-outs (Halloween, Christmas-Office) |
| 7.4 | **Translation-Support**: i18n für Eventtexte, UI                                    |
| 7.5 | **Public Release**: falls gewünscht: Itch-Page, Discord, etc.                       |

Diese Tier ist absichtlich vage - was hier passiert hängt davon ab wie das Game vom Team angenommen wird.

---

## Was als nächstes konkret zu tun ist

**Direkt als nächstes, in dieser Reihenfolge:**

1. **Umzug abschließen:** Coolify einrichten, DNS umstellen, Secrets setzen, Smoke-Test gegen die öffentliche Adresse. Schritte in [`DEPLOY.md`](DEPLOY.md).
2. **Runde mit echten Menschen** im Godot-Client: Balance, Verständlichkeit, Fehler. Bisher kennt Version 2 nur Tests, Simulationen und Bots.
3. **Auf echter Hardware messen:** Bildrate am Laptop und auf dem Handy, Safari, Ton. Außerdem, wie viele Räume ein Server trägt.
4. **Nachziehen, was dabei auffällt.** Erst danach neue Inhalte.

**Nächste Idee:** eine neue Karte, frei angelehnt an ein echtes Büro. Sie soll sich vertraut anfühlen, aber erfunden sein: Grundriss und Räume werden nur nachempfunden. Pläne, Fotos, Adressen und Details des Vorbilds gehören nicht in dieses öffentliche Repo.

**Jederzeit möglich:**

- **Karte `small` für große Runden:** Mit vier Aufgaben zieht sie sich ab acht Spielern.
- **"Reproduce Bug" des QA Leads:** wiederholt bisher nur die letzten drei Ereignisse.
- **DevOps-Spezial-Meshes** als Ergänzung zu den KayKit-Modellen.
- **LLM-Backlog:** Postmortem mit echtem Modell, Live-Kommentar.

**Anschließend:** Rest von Tier 5, dann Tier 6 und 7.

---

## Wie wir entscheiden

- **Slices** sind die Arbeitseinheit. Jede Slice hat ihren eigenen Branch (`slice/<kurztitel>`), Tests und einen Deploy nach dem Merge.
- **Specs/Plans** schreiben wir nur für nicht-triviale Slices (>1 Tag Aufwand). Kleinere Slices fließen direkt in den Implementer-Prompt ein.
- **Live-Tests** validieren Tier-Übergänge - bevor wir ein Tier fertig erklären, mit echten Spielern testen.

---

## Verwandte Docs

- [`docs/maps.md`](maps.md): Map-JSON-Schema (Referenz für Map-Bauer)
- [`docs/PROTOCOL.md`](PROTOCOL.md): vollständiger WS-Vertrag
- [`docs/ARCHITECTURE.md`](ARCHITECTURE.md): High-Level-Overview
- [`docs/DEPLOY.md`](DEPLOY.md): Docker-Image, CI-Pipeline, Coolify
- [`docs/DEV.md`](DEV.md): lokale Entwicklung
- [`docs/GAME_OVERVIEW.md`](GAME_OVERVIEW.md): Spielmechanik, Rollen, Win-Conditions
- [`docs/GODOT_HANDOFF.md`](GODOT_HANDOFF.md): Godot-Client: Aufbau, Stolperfallen, Setup
- [`docs/HOWTO-SABOTAGE.md`](HOWTO-SABOTAGE.md), [`HOWTO-MINIGAME.md`](HOWTO-MINIGAME.md), [`HOWTO-ROLE.md`](HOWTO-ROLE.md) - Contributing-Guides für neue Inhalte
- [`AGENTS.md`](../AGENTS.md): Repo-weiter Onboarding-Guide für AI-Agents (Stack, Commands, Conventions)
- `merge_conflict_mayhem_project/`: ursprüngliches Design-Paket von Sven, behalten als historische Inspirations-Quelle (Roadmap ersetzt es)
