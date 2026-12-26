# Merge Conflict Mayhem

<p align="center">
  <img src="images/cover.png" alt="Merge Conflict Mayhem - Lunch Break Edition" width="420">
</p>

<p align="center">
  <a href="https://github.com/rausch-tech/merge-commit-mayhem/actions/workflows/ci.yml"><img src="https://github.com/rausch-tech/merge-commit-mayhem/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/rausch-tech/merge-commit-mayhem?color=blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/python-3.12-blue?logo=python&logoColor=white" alt="Python 3.12">
  <img src="https://img.shields.io/badge/godot-4.6-478CBF?logo=godotengine&logoColor=white" alt="Godot 4.6">
  <a href="https://prod-is-lava.dev"><img src="https://img.shields.io/badge/web-prod--is--lava.dev-orange" alt="prod-is-lava.dev"></a>
</p>

Ein Among-Us-artiges Social-Deduction-Game für Tech-Teams. Statt Raumstation: ein Software-Büro mitten im Release. Statt Crewmates und Imposter: Release-Team und Chaos-Agenten. Mit der Mechanik-Klarheit von Among Us und der Insider-Komik eines Engineering-Teams in der Krise.

## Jetzt spielen

Am schnellsten lokal, siehe Schnellstart. Die öffentliche Adresse ist **https://prod-is-lava.dev**. Sie zieht gerade auf einen neuen Host um; bis das abgeschlossen ist, ist Version 2 dort nicht erreichbar.

- **3D-Client (Hauptclient):** `/godot/`, gebaut mit Godot, läuft im Browser.
- **Leichte 2D-Version:** `/play`, sofort geladen, auch auf dem Handy.

Beide spielen auf demselben Server, auch gemischt in einem Raum. Ein Klick auf „Solo gegen Bots" startet eine Runde allein: Die Bots arbeiten, reden im Meeting mit und können selbst Chaos-Agent sein. Eine Runde mit mehreren echten Spielern steht für Version 2 noch aus, der Stand steht in [`docs/ROADMAP.md`](docs/ROADMAP.md).

## Schnellstart

Voraussetzungen: Python 3.12 und [`uv`](https://docs.astral.sh/uv/).

```bash
git clone git@github.com:rausch-tech/merge-commit-mayhem.git
cd merge-commit-mayhem
uv sync
uv run uvicorn app.main:app --reload
```

Danach http://localhost:8000 im Browser öffnen. Den 3D-Client unter `/godot/` gibt es erst nach einem Web-Export (`scripts/godot-web-export.sh`, braucht Godot 4.6); ohne ihn führen die Links zur 2D-Version.

### Alleine testen

„Solo gegen Bots" füllt den Raum mit fünf Bots und startet sofort. Wer die Chaos-Seite üben will, hakt in der Lobby den Übungsmodus an und ist dann sicher Chaos-Agent.

### Mit anderen testen

Raum erstellen und den Einladungslink verschicken, oder mehrere Tabs mit demselben Raumcode öffnen. Ab vier Spielern geht es los, Bots zählen mit. Der erste Spieler ist Host und startet die Runde.

## Tests

```bash
uv run pytest          # Backend, Coverage-Gate 88 % auf app/game/ in CI
npx vitest run         # Frontend und Map-Editor
scripts/godot-check.sh # prüft, ob alle GDScripts laden
```

## Stack

| Layer         | Tech                                                   |
| ------------- | ------------------------------------------------------ |
| Backend       | Python 3.12, FastAPI, Pydantic v2, asyncio, WebSockets |
| 3D-Client     | Godot 4.6, GDScript, WebGL 2, KayKit-Assets (CC0)      |
| 2D-Client     | Vanilla JS + Canvas                                    |
| Maps + Assets | JSON + GLTF, alle als Daten im Repo                    |
| Bots          | Heuristik, optional mit LLM für die Aufgabenwahl       |
| Deploy        | Docker-Image via GitHub Actions + ghcr.io, Coolify     |

## Architektur (kurz)

- **Backend autoritativ:** FastAPI + WebSockets. Server hält allen Spielzustand, rechnet Positionen, verteilt Rollen, prüft Win-Conditions.
- **Sicht ist Server-Sache:** Wer außer Sicht ist, steht gar nicht erst im Snapshot. Mitlesen im Browser bringt nichts.
- **3D-Client (`godot-3d/`):** Godot 4.6, holt Map + Kinds-Registry zur Laufzeit vom Backend.
- **2D-Client (`static/`):** Vanilla JS + Canvas, keine Build-Pipeline. Keine Spiellogik im Browser.
- **Map als Daten:** `maps/*.json` ist Single Source of Truth für Räume, Türen, Spawns, Task-Anker, Möbel. Vom Server validiert + an Client geschickt. `maps/kinds.json` ist die zentrale Registry für MapObject-Typen (Desk, Server-Rack, …) inklusive Asset-Pfade pro Client.
- **Wire-Format:** JSON über WebSocket, camelCase, client-agnostisch. Browser- und Godot-Client teilen sich denselben Server.

## Mehr Doku

- [`docs/ROADMAP.md`](docs/ROADMAP.md): der Plan: Vision, Stand, was als Nächstes kommt
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md): Backend-Innenleben, Tick-Loop, Controller-Layout
- [`docs/PROTOCOL.md`](docs/PROTOCOL.md): vollständiger WebSocket-Vertrag
- [`docs/maps.md`](docs/maps.md): Map-JSON-Schema + MapObject-Kinds
- [`docs/GODOT_HANDOFF.md`](docs/GODOT_HANDOFF.md): Onboarding für Godot-Entwickler:innen
- [`CONTRIBUTING.md`](CONTRIBUTING.md): wie du beitragen kannst
- [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md): Verhaltensregeln im Projekt
- [`SECURITY.md`](SECURITY.md): Sicherheitslücken privat melden

## Lizenz

The source code of this project is licensed under the MIT License - see
[`LICENSE`](LICENSE).

Game assets, including logos, artwork, sprites, audio, and branding materials,
are licensed separately. See [`ASSET_LICENSE.md`](ASSET_LICENSE.md) for the
asset terms and `sounds/CREDITS.md` / `images/README.md` for third-party
attributions.
