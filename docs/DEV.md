# Lokale Entwicklung

Alles was du brauchst, um lokal zu hacken, zu testen, und einen PR aufzumachen.

---

## 1. Voraussetzungen

| Tool            | Wie installieren                                                                      |
| --------------- | ------------------------------------------------------------------------------------- |
| **Python 3.12** | Wenn `uv` installiert ist, kümmert er sich darum: `uv python install 3.12`            |
| **uv**          | `curl -LsSf https://astral.sh/uv/install.sh \| sh` (siehe https://docs.astral.sh/uv/) |
| **Node.js 20+** | Für Frontend-Tests und Prettier. `nvm install 20` oder via Distro-Paket.              |
| **Git**         | sollte da sein                                                                        |

---

## 2. Erst-Setup

```bash
# Repo clonen
git clone git@github.com:rausch-tech/merge-commit-mayhem.git
cd merge-commit-mayhem

# Python-Deps installieren (inkl. Dev-Tools)
uv sync

# Pre-commit-Hooks aktivieren (einmalig)
uv run pre-commit install
```

Nach `uv sync` hast du eine `.venv/` mit Python 3.12 + allen Deps. Du musst die nie selbst aktivieren - `uv run` macht das automatisch.

---

## 3. Server starten

```bash
uv run uvicorn app.main:app --reload
```

Browser: http://localhost:8000

`--reload` heißt Server startet bei jeder Code-Änderung neu. Static-Files im Browser brauchen einen normalen Refresh (cache busting nicht nötig wenn Reload aktiv).

### Mehrere Spieler simulieren

Drei Browser-Tabs mit selber URL, unterschiedliche Namen, gleicher Raumcode (`ABCD`). Erster Tab ist Host, sieht „Runde starten".

### Solo testen

„Solo gegen Bots" auf dem Startbildschirm füllt den Raum und startet sofort. Mit dem Übungsmodus in der Lobby bist du sicher Chaos-Agent.

Den 3D-Client unter `/godot/` liefert der Server nur aus, wenn `scripts/godot-web-export.sh` gelaufen ist.

---

## 4. Tests

```bash
# Alle Backend-Tests
uv run pytest

# Mit Output bei Fail (-q ist quiet, -v ist verbose)
uv run pytest -v

# Nur ein File
uv run pytest tests/test_game_room.py

# Nur ein Test
uv run pytest tests/test_voting.py::test_majority_vote_eliminates_target -v

# Test bricht ab beim ersten Fail (-x)
uv run pytest -x
```

```bash
# Frontend-Tests
npx vitest run                  # alle einmal
npx vitest                      # watch mode
```

---

## 5. Lint + Format

```bash
# Python (Ruff)
uv run ruff check .              # Lint
uv run ruff check --fix .        # Lint + auto-fix
uv run ruff format .             # Format
uv run ruff format --check .     # Format-Check (CI-Style)

# JavaScript / Markdown (Prettier)
npx --yes prettier@3.3.3 --check 'static/**/*.{js,css,html}' '*.md' 'docs/**/*.md' 'CONTRIBUTING.md' 'README.md'
npx --yes prettier@3.3.3 --write 'static/**/*.{js,css,html}' '*.md' 'docs/**/*.md' 'CONTRIBUTING.md' 'README.md'

# Alles auf einmal (was CI auch macht):
uv run ruff check . && uv run ruff format --check . && uv run pytest -q && \
  npx --yes prettier@3.3.3 --check 'static/**/*.{js,css,html}' '*.md' 'docs/**/*.md' 'CONTRIBUTING.md' 'README.md'
```

Der Pre-commit-Hook (siehe Erst-Setup) macht Lint und Format automatisch bei jedem `git commit`, die Tests nicht.

---

## 6. Branching + Worktrees

### Branch-Konvention

| Prefix              | Wofür                                                                           |
| ------------------- | ------------------------------------------------------------------------------- |
| `slice/<kurztitel>` | Sprint-Schnitte aus der Roadmap (z.B. `slice/voting`, `slice/scrolling-camera`) |
| `feat/<kurz>`       | Einzelnes Feature, kleiner als ein Roadmap-Slice                                |
| `fix/<kurz>`        | Bugfix                                                                          |
| `docs/<kurz>`       | Reine Doku-Änderung                                                             |
| `chore/<kurz>`      | Tooling, CI, deps                                                               |

### Worktree-Workflow (empfohlen für Slices)

Statt auf `main` zu wechseln: separate Working-Directory pro Branch. So bleibt der Server lokal weiterlaufen, während du an einer anderen Stelle baust.

```bash
# Neuen Slice anfangen
git worktree add .worktrees/<branch-basename> -b slice/<kurztitel>
cd .worktrees/<branch-basename>

# Hacken, testen, committen
uv sync
uv run pytest
git add ... && git commit -m "..."

# Wenn fertig: in Hauptpfad mergen + worktree weg
cd <repo-root>
git merge --ff-only slice/<kurztitel>
git push origin main              # löst einen Deploy aus
git worktree remove .worktrees/<branch-basename>
git branch -d slice/<kurztitel>

# Optional: Tag
git tag -a slice/<kurztitel>-v1 -m "..."
git push origin slice/<kurztitel>-v1
```

`.worktrees/` ist per `.gitignore` ausgeschlossen.

---

## 7. Commit-Konventionen

[Conventional Commits](https://www.conventionalcommits.org/):

```text
<type>[optional scope]: <description>

[optional body]

[optional footer]
```

Beispiele:

```text
feat(game): add MEETING phase, voting, and elimination
fix(routing): mount static files under /static to stop websocket crash
docs: add Pre-Godot cleanup checklist
chore: scaffold uv project with fastapi and pytest
test: add websocket integration tests covering join/start/disconnect
refactor: extract game map to data file
```

Common types: `feat`, `fix`, `docs`, `chore`, `test`, `refactor`, `style`, `perf`, `build`, `ci`.

---

## 8. Pull-Request-Flow

1. Branch von `main`: `git checkout -b feat/dein-feature`
2. Hacken, testen, committen
3. Push: `git push -u origin feat/dein-feature`
4. PR aufmachen: `gh pr create --fill --base main`
5. CI muss grün sein (`gh pr checks <pr-number>` zum Verfolgen)
6. Review-Feedback einarbeiten (commits anhängen, kein force-push)
7. Merge erfolgt squash, damit `main`-History sauber bleibt

---

## 9. Häufige Aufgaben

### Neue Task implementieren

1. `app/game/tasks.py`: Definition zur `TASK_DEFINITIONS`-Liste hinzufügen
2. `maps/*.json`: Position in `taskAnchors` oder als MapObject setzen (Standard-Map ist `office_complex`)
3. `static/sprites.js`: Sprite-Mapping in `SPRITES` ergänzen (Atlas `static/images/2d/icons.webp`)
4. Test in `tests/test_tasks.py` (oder erweitern)

### Neue Sabotage implementieren

1. `app/game/sabotages.py`: `SabotageDefinition` zur Liste hinzufügen
2. `app/game/controllers/sabotages.py`: Effekt-Branch (ausführlich: [`HOWTO-SABOTAGE.md`](HOWTO-SABOTAGE.md))
3. `static/sprites.js`: Icon-Mapping (Atlas `static/images/2d/sabotages.webp`)
4. `static/sabotages.js:TITLE_LABELS`: Anzeige-Name
5. Test in `tests/test_sabotages.py`

### Neue Map

1. `maps/<name>.json` nach Schema in `docs/maps.md`
2. Validieren: `uv run python -c "from app.game.game_map import load_map; print(load_map('maps/<name>.json').name)"`
3. Map taucht automatisch im Lobby-Map-Dropdown auf (Editor unter `/editor` bietet auch eine GUI-basierte Variante)

### Neuen Test schreiben

```bash
# Ein neues File anlegen, das mit test_ anfängt:
touch tests/test_my_feature.py

# Inhalt:
# def test_my_feature_does_x():
#     assert ...

uv run pytest tests/test_my_feature.py -v
```

Pytest-Konventionen:

- File-Name: `test_*.py`
- Funktions-Name: `test_*`
- Tests sind unabhängig - keine Reihenfolge-Annahmen
- Keine Mocks für `GameRoom` - nutze die echte Klasse, ist günstig genug

---

## 10. Konfiguration

Alles optional, das Spiel läuft ohne jede Umgebungsvariable.

| Variable                      | Wirkung                                                                                            |
| ----------------------------- | -------------------------------------------------------------------------------------------------- |
| `ANTHROPIC_API_KEY`           | LLM für die Bots über die Anthropic-API                                                            |
| `ANTHROPIC_MODEL`             | anderes Modell als der Default in `app/game/llm.py`                                                |
| `LLM_LOCAL_BASE_URL`          | OpenAI-kompatibler Endpunkt, nur zusammen mit `LLM_LOCAL_MODEL` und ohne Anthropic-Key             |
| `LLM_LOCAL_MODEL`             | Modellname für den lokalen Endpunkt                                                                |
| `LLM_LOCAL_API_KEY`           | Key für den lokalen Endpunkt, falls nötig                                                          |
| `LLM_TIMEOUT_SEC`             | Timeout pro LLM-Aufruf                                                                             |
| `BOT_CHAT_BASE_URL`           | OpenAI-kompatibler Endpunkt für die Meeting-Sätze der Bots, nur mit `BOT_CHAT_MODEL`               |
| `BOT_CHAT_MODEL`              | Modellname dafür                                                                                   |
| `BOT_CHAT_API_KEY`            | Key dafür, falls nötig                                                                             |
| `BOT_CHAT_EXTRA_BODY`         | JSON-Objekt, das in jede Anfrage kommt, z. B. `{"chat_template_kwargs":{"enable_thinking":false}}` |
| `MCM_METRICS_DIR`             | schreibt pro Runde eine JSONL-Zeile in dieses Verzeichnis, Auswertung: `/api/metrics`              |
| `MCM_MAX_RUNNING_ROUNDS`      | so viele Runden laufen höchstens gleichzeitig, Standard 25                                         |
| `MCM_MAX_SOCKETS_PER_ADDRESS` | Verbindungen pro Client-Adresse, Standard 60                                                       |
| `MCM_MAX_ROOMS_PER_ADDRESS`   | offene Räume pro Client-Adresse, Standard 12                                                       |
| `MCM_EDITOR_SAVE`             | `1` erlaubt Speichern aus dem Editor auf den Server. Nur lokal, nie öffentlich setzen              |

Keys gehören in die Umgebung, nie ins Repo oder ins Image. `ANTHROPIC_*` und `LLM_*` betreffen nur die Aufgabenwahl der Bots.
Ohne sie oder bei Fehlern entscheidet die Heuristik.

`BOT_CHAT_*` ist davon unabhängig (`app/game/bots/chat_writer.py`): Ein kleines, schnelles Modell formuliert die Sätze
der Bots im Meeting. Es bekommt die Chatzeilen des laufenden Meetings samt Namen, nie Rollen oder Teams, und die Clients
zeigen dann einen Hinweis an. Eine Antwort muss in etwa 3 s da sein und dasselbe behaupten wie die Vorlage, sonst
schreibt der Bot die Vorlage. Grenzen für den ganzen Server: 3 Anfragen gleichzeitig, 40 pro Minute, nach 3 Fehlern in
Folge 60 s Pause.

---

## 11. Docker-Image bauen

```bash
scripts/godot-web-export.sh                   # nötig, exports/ ist gitignored
docker build -t mcm:local .
docker run -d --name mcm --read-only -p 127.0.0.1:8000:8000 mcm:local
UV_FROZEN=1 uv run --no-dev python scripts/deploy_smoke.py http://127.0.0.1:8000
docker rm -f mcm
```

- Alle Räume leben im Speicher eines Prozesses: genau eine Instanz, ein Neustart beendet laufende Runden.
- Der Container vertraut den `X-Forwarded-*`-Headern und gehört deshalb hinter einen Reverse Proxy, der sie selbst setzt.
- Das Image installiert exakt `uv.lock`. Nach Änderungen an `pyproject.toml` also `uv lock` ausführen und mit committen.

---

## 12. Stolperfallen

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
`Future.done()` geholt. Wenn jemand das wieder zurück baut, bedeuten
3 s Timeout wieder 3 s Stillstand für alle Spieler.

### `kinds.json` ist Source of Truth, NICHT die Demo-Kopien

`maps/kinds.json` (Backend) ist autoritativ. Godot-Client zieht via
`/api/kinds` zur Laufzeit (`KindsLoader`), Browser-Frontend dito via
`static/kinds.js`. Die Datei `godot-3d/maps/kinds.json` ist nur Offline-
Fallback (wenn Server nicht erreichbar). **Niemals** Kinds direkt in der
Demo-Kopie ändern - Drift garantiert.

---

## 13. Häufige Probleme

### „Address already in use" beim `uv run uvicorn`

Anderer uvicorn läuft noch. Stoppe ihn:

```bash
pkill -f "uvicorn.*app.main"
```

### `uv sync` schlägt fehl mit Network-Error

`uv` braucht PyPI. Wenn du hinter einem Proxy bist: `uv sync --index-url https://your-proxy/...`. Sonst: VPN aus, Coffee, retry.

### Tests hängen unendlich

Wahrscheinlich ein WebSocket-Test ohne `with TestClient(app) as client:` - siehe Architektur-Doc Abschnitt 8. Lifespan läuft nicht, Tick-Loop fehlt, Tests warten auf Messages die nie kommen. Fix: Test mit `with`-Statement umbauen.

### CI rot, lokal grün

99 % der Fälle: pre-commit nicht installiert lokal. `uv run pre-commit install`, danach laufen die Hooks bei jedem Commit. Oder: `uv run pre-commit run --all-files` einmal manuell.

---

## 14. Wo ist was

Quick-Reference: siehe Code-Layout in [`ARCHITECTURE.md`](ARCHITECTURE.md) Abschnitte 5 + 6.

Wenn du etwas suchst:

- **WebSocket-Frame-Schema:** [`PROTOCOL.md`](PROTOCOL.md)
- **Map-JSON-Schema:** [`maps.md`](maps.md)
- **Roadmap:** [`ROADMAP.md`](ROADMAP.md)
- **Was beitragen:** [`../CONTRIBUTING.md`](../CONTRIBUTING.md)

---

## 15. Häufige `gh` (GitHub CLI) Befehle

```bash
# CI-Status nach einem Push
gh run list --limit 5
gh run watch                    # live-tailen während Run läuft
gh run view --log-failed        # nur Fehler-Logs

# PRs
gh pr list
gh pr create --fill
gh pr view <num>
gh pr checkout <num>            # PR-Branch lokal auschecken

# Repo im Browser
gh browse                       # aktueller Branch
gh browse docs/ROADMAP.md       # bestimmte Datei
```
