# Deploy

Zieladresse: `https://prod-is-lava.dev`. **Der Umzug dorthin ist noch nicht abgeschlossen (Stand Dezember 2026):**
Push nach ghcr.io und Deploy über Coolify sind noch nie gelaufen, die Schritte unter "Coolify einrichten" stehen
aus. Bis dahin ist Version 2 öffentlich nicht erreichbar.

Ein Docker-Image enthält alles: FastAPI-Server, 2D-Browser-Client, Assets, Maps und den Godot-Web-Export
(Hauptclient unter `/godot/`). GitHub Actions baut und testet das Image und legt es in der GitHub Container
Registry ab. Coolify zieht das fertige Image und stellt es hinter seinen Reverse Proxy, der auch TLS übernimmt.

```text
Push auf main -> CI-Gates + Web-Export -> Image bauen + Smoke-Test -> ghcr.io -> Coolify zieht `latest`
```

## Pipeline

Definiert in `.github/workflows/ci.yml`:

| Job          | Läuft bei   | Was                                                                                           |
| ------------ | ----------- | --------------------------------------------------------------------------------------------- |
| `web-export` | Push und PR | baut `godot-3d/exports/` samt `.gz` und `.br` als Artifact                                    |
| `image`      | Push und PR | baut das Image, wartet auf den Healthcheck, lässt `scripts/deploy_smoke.py` dagegen laufen    |
| `publish`    | nur `main`  | schiebt genau das getestete Image nach ghcr.io, wenn alle Gates grün sind                     |
| `deploy`     | nur `main`  | ruft die Coolify-Deploy-API auf; ohne Secrets wird der Schritt mit einem Hinweis übersprungen |

Image: `ghcr.io/rausch-tech/merge-commit-mayhem`, Tags `latest` und die volle Commit-SHA.

| GitHub-Secret         | Wert                                                       |
| --------------------- | ---------------------------------------------------------- |
| `COOLIFY_WEBHOOK_URL` | Deploy-Webhook der Anwendung (in Coolify unter "Webhooks") |
| `COOLIFY_TOKEN`       | API-Token aus Coolify, nur mit Deploy-Recht                |

```bash
gh secret set COOLIFY_WEBHOOK_URL
gh secret set COOLIFY_TOKEN
```

Beide Befehle fragen den Wert ab, so landet er nicht in der Shell-History. Für ghcr.io ist kein eigenes Secret
nötig, der Job nutzt das `GITHUB_TOKEN` der Pipeline.

## Coolify einrichten (einmalig)

1. Neue Ressource vom Typ "Docker Image": `ghcr.io/rausch-tech/merge-commit-mayhem`, Tag `latest`.
2. Das Package ist nach dem ersten Push eventuell privat. Dann entweder in den Package-Einstellungen auf GitHub
   öffentlich stellen oder den Coolify-Host mit einem Token (`read:packages`) an ghcr.io anmelden.
3. Domain `https://prod-is-lava.dev`, Port `8000`. Der DNS-Eintrag der Domain muss auf den Coolify-Host zeigen,
   vorher bekommt der Proxy kein Zertifikat. WebSockets (`/ws`) brauchen keine Extra-Konfiguration.
4. Keinen Host-Port veröffentlichen. Der Container vertraut den `X-Forwarded-*`-Headern jedes Absenders und darf
   deshalb nur über den Proxy erreichbar sein.
5. Healthcheck: das Image bringt einen eigenen mit (`/healthz`). Den Healthcheck der Coolify-Oberfläche
   ausgeschaltet lassen, er braucht `curl` oder `wget`, und beides fehlt im Image absichtlich.
6. Genau eine Instanz, keine Replicas. Alle Räume leben im Speicher des einen Prozesses.
7. Umgebungsvariablen nach Bedarf setzen (nächster Abschnitt).
8. Webhook-URL und Token als GitHub-Secrets hinterlegen.

Ein Deploy startet den Server neu. **Laufende Runden gehen dabei verloren**, also nicht während eines
Playtests nach `main` pushen.

## Umgebungsvariablen

Alle optional. Das Spiel läuft ohne jede Konfiguration.

| Variable                      | Wirkung                                                                                |
| ----------------------------- | -------------------------------------------------------------------------------------- |
| `ANTHROPIC_API_KEY`           | aktiviert LLM-Texte über die Anthropic-API                                             |
| `ANTHROPIC_MODEL`             | anderes Modell als der Default in `app/game/llm.py`                                    |
| `LLM_LOCAL_BASE_URL`          | OpenAI-kompatibler Endpunkt, nur zusammen mit `LLM_LOCAL_MODEL` und ohne Anthropic-Key |
| `LLM_LOCAL_MODEL`             | Modellname für den lokalen Endpunkt                                                    |
| `LLM_LOCAL_API_KEY`           | Key für den lokalen Endpunkt, falls nötig                                              |
| `LLM_TIMEOUT_SEC`             | Timeout pro LLM-Aufruf                                                                 |
| `MCM_METRICS_DIR`             | schreibt pro Runde eine JSONL-Zeile in dieses Verzeichnis, Auswertung: `/api/metrics`  |
| `MCM_MAX_RUNNING_ROUNDS`      | so viele Runden laufen höchstens gleichzeitig, Standard 25                             |
| `MCM_MAX_SOCKETS_PER_ADDRESS` | Verbindungen pro Client-Adresse, Standard 60                                           |
| `MCM_MAX_ROOMS_PER_ADDRESS`   | offene Räume pro Client-Adresse, Standard 12                                           |
| `MCM_EDITOR_SAVE`             | `1` erlaubt Speichern aus dem Editor auf den Server. Nur lokal, nie öffentlich setzen  |

Secrets gehören in die Coolify-Oberfläche, nie ins Repo oder ins Image. Macht der LLM-Provider Probleme:
Variable entfernen und neu starten. Bots und Texte fallen dann auf Heuristik und Vorlagen zurück.

Für Metriken ein Volume auf `/data` legen und `MCM_METRICS_DIR=/data/metrics` setzen. Der Prozess läuft als UID
10001; ein Bind-Mount muss dieser UID gehören, ein benanntes Volume passt von allein.

## Maps sind im Container schreibgeschützt

Der Anwendungscode und `maps/` gehören root, der Server läuft ohne Root-Rechte. `PUT /api/maps/{id}` (Speichern
aus dem Editor direkt auf den Server) antwortet dort mit 403, solange `MCM_EDITOR_SAVE` nicht gesetzt ist. Das ist
gewollt, denn der Endpunkt hat keine Anmeldung. Maps im Editor als JSON herunterladen und committen.

## Image lokal bauen und testen

```bash
scripts/godot-web-export.sh                   # nötig, exports/ ist gitignored
docker build -t mcm:local .
docker run -d --name mcm --read-only -p 127.0.0.1:8000:8000 mcm:local
UV_FROZEN=1 uv run --no-dev python scripts/deploy_smoke.py http://127.0.0.1:8000
docker rm -f mcm
```

Ohne Godot-Export bricht der Image-Build ab. Liegt ein Export ohne komprimierte Dateien vor, ergänzt sie
`scripts/godot-web-export.sh --compress-only` (für `.br` muss `brotli` installiert sein; die höchste Stufe
braucht für die WASM-Datei einige Minuten).

Der Smoke-Test läuft auch gegen den Live-Server und legt dort nur kurz einen Raum an:

```bash
UV_FROZEN=1 uv run --no-dev python scripts/deploy_smoke.py https://prod-is-lava.dev
```

## Betrieb

- **Logs:** in Coolify unter "Logs". Einzelne HTTP-Zugriffe schreibt der Server nicht mit.
- **Status:** `curl https://prod-is-lava.dev/healthz` zeigt Räume, laufende Runden und die Last. Von `tickMs` stehen
  50 ms zur Verfügung. Ab 40 ms im Schnitt nimmt der Server keine neuen Runden mehr an (`acceptsRounds: false`,
  Meldung `SERVER_BUSY`), damit die laufenden nicht in Zeitlupe geraten.
- **Wie viele Runden?** Auf einem Entwicklerrechner brauchten 25 Bot-Runden (je 1 Mensch, 5 Bots) 38 ms pro Tick.
  Auf dem Zielhost einmal nachmessen und `MCM_MAX_RUNNING_ROUNDS` anpassen.
- **Limits pro Adresse** zählen die Adresse aus `X-Forwarded-For`, bei IPv6 das /64-Netz. Der Proxy muss den Header
  selbst setzen und darf keinen vom Client durchreichen (Traefik macht das so). Ein Büro hinter einer Adresse teilt
  sich die Limits, für große Abende die Variablen erhöhen.
- **Rollback:** in Coolify den Image-Tag von `latest` auf die SHA des letzten guten Commits stellen und neu
  deployen. Nach dem Fix auf `main` wieder auf `latest` zurück.
- **Python-Abhängigkeiten:** das Image installiert exakt `uv.lock`. Updates kommen also erst an, wenn die
  Lock-Datei committet ist. Die CI installiert mit `uv sync --locked`: Passt `uv.lock` nicht zu `pyproject.toml`,
  ist sie rot. Dann `uv lock` ausführen, Tests laufen lassen, committen.
