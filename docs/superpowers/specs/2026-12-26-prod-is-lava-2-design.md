# Prod is Lava 2 - Design und Vertrag

Stand: 2026-12-26. Auftrag von Sven: Spiel spielerisch und optisch deutlich aufbohren, danach auf dem
Coolify-Host neu live bringen. Dieses Dokument ist der gemeinsame Vertrag für alle parallelen Stränge.
Wire-Namen und Dateigrenzen hier sind verbindlich.

Status: umgesetzt und live seit 26.12.2026. Historischer Entwurf; aktuell gelten
[`docs/PROTOCOL.md`](../../PROTOCOL.md) und `app/game/balance.py`.

## Ausgangslage

- Fundament ist gut: autoritativer Server, Controller-Schnitt, viele Tests.
- Bug A: `GameStateMsg` verwirft `lightsOff`, `commsDown`, `sabotagePanels`, `vents`, `finalSummary`
  (`extra="ignore"`). Vents, Licht-Aus, Reparatur, Awards und Postmortem waren live nie sichtbar.
- Bug B: `private_state` geht nur an Chaos. Beim Release-Team steht der eigene Kaffee immer auf 100.
- Jeder sieht jeden durch alle Wände. Damit fehlt dem Social-Deduction-Spiel die Unsicherheit.
- Bots machen nur Tasks, auch als Chaos. Eine Solo-Runde hat keinen Gegner.
- Der Godot-Client ist funktional vollständig, wirkt aber karg: flaches Licht, leere Räume, Panels verdecken
  fast das halbe Bild, Kamera schneidet Wände an. Der 2D-Client ist Platzhalter-Optik.

## Ziele

1. Der erste Blick ins Spiel sagt sofort: Büro, Lava, Chaos. Keine Platzhalter mehr.
2. Eine Solo-Runde gegen Bots macht Spaß und startet mit einem Klick.
3. Wer was gesehen hat, ist die zentrale Frage in jedem Meeting.
4. Der Name des Spiels wird zur Mechanik.

Nicht-Ziele: Accounts, Skins, neue Maps, Umbau der Mini-Game-Regeln, 3D im 2D-Client.

## Ansätze für die Optik

- A: Canvas-2D aufhübschen. Billig, bleibt aber sichtbar 2D.
- B (von Sven gewählt): Godot-Client `godot-3d/` wird Hauptclient, als Web-Export unter `/godot/`. Nutzt, was
  schon da ist. Preis: größerer erster Download, deshalb vorkomprimiert ausliefern und schönen Ladebildschirm.
- C (verworfen): neuer Three.js-Client. Hätte 3D doppelt gebaut.

Der 2D-Client unter `/play` bleibt als leichte Variante und zieht bei Regeln und Bugfixes mit.
Einladungslink und Hauptbutton der Startseite führen auf `/godot/?room=CODE`.

## Wire-Vertrag

Alles camelCase. Architekturregel bleibt: Python entscheidet, der Client zeigt an.

### `game_state` (Ergänzungen)

| Feld             | Typ              | Bedeutung                                                                                                                                                                 |
| ---------------- | ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `lightsOff`      | bool             | wie im Dict, jetzt auch auf der Leitung                                                                                                                                   |
| `commsDown`      | bool             | dito                                                                                                                                                                      |
| `sabotagePanels` | list             | dito, `{sabotageId, x, y}`                                                                                                                                                |
| `vents`          | list             | dito, `{id, x, y, connectedTo}`                                                                                                                                           |
| `finalSummary`   | object oder null | dito                                                                                                                                                                      |
| `players`        | list             | PLAYING: für Lebende nur Spieler in Sicht (und man selbst). MEETING: alle Lebenden. Geister: alle                                                                         |
| `bodies`         | list             | für Lebende nur in Sicht, Geister sehen alle                                                                                                                              |
| `roster`         | list             | alle Teilnehmer `{id, name, color, isBot, isConnected, isAlive}`. `isAlive` ist der ÖFFENTLICH bekannte Stand: ein unentdeckter Toter steht für Lebende weiter auf `true` |
| `meltdown`       | object oder null | siehe unten                                                                                                                                                               |

Zusatzfelder je Spieler in `players`: `busy` (bool, arbeitet am Terminal, auch kurz nach dem Auslösen
einer Sabotage, damit beides gleich aussieht) und `emote` (id oder null).

`meltdown`: `{remainingSeconds, totalSeconds, points: [{id, x, y, room, latched, expiresIn}], floodedRooms: [roomId]}`

### `private_state`

Geht jeden Tick an ALLE menschlichen Spieler, nicht nur Chaos. Ergänzt um `visionRadius` (px, 0 bedeutet
unbegrenzt) und `inLava` (bool).

### Neue Nachrichten Client zu Server

- `send_chat {text}`: LOBBY, MEETING, ENDED. Maximal 200 Zeichen, getrimmt, höchstens eine Nachricht pro
  Sekunde. Tote schreiben nur an Tote, dafür auch in PLAYING. Fehler: `CHAT_NOT_ALLOWED`, `CHAT_RATE_LIMIT`.
- `send_emote {emote}`: PLAYING, lebend. Ids: `thumbs_up`, `thumbs_down`, `sus`, `coffee`, `fire`, `help`.
  2,5 s sichtbar.

### Neue Nachricht Server zu Client

- `chat_message {seq, playerId, name, color, text, isGhost, isBot}`

### HTTP

- `GET /healthz` liefert `{"status": "ok", "rooms": n}`.
- `GET /api/rooms/new` liefert `{"roomCode": "ABCD"}`, ein freier Code.
- Höchstens 200 Räume gleichzeitig, danach Fehler `SERVER_FULL` beim Join.

## Spielregeln

### Sicht (`app/game/vision.py`)

- Radius: Release 620 px, Chaos 780 px, Release bei Licht-Aus 220 px, Geister unbegrenzt.
- Wände blockieren die Sichtlinie, Möbel nicht. Leichte Toleranz an Ecken (mehrere Zielpunkte am Körper).
- Reine Funktion `can_see(viewer_xy, target_xy, radius, walls) -> bool`, auch von den Bots benutzt.

### Meetings

- Zu Beginn stehen alle Lebenden im Kreis im War Room. Alle Leichen verschwinden, Tote werden öffentlich.
- Nach dem Meeting und zum Rundenstart gilt mindestens 15 s Take-Down-Cooldown.
- Take-Down-Radius 64 px statt 40 px, sonst scheitert er an der Latenz.

### Kernschmelze: Sabotage `prod_meltdown` ("Prod ist Lava")

- Auslösen an `ci_console` oder `monitoring_panel`, alle drei Chaos-Rollen, Cooldown 120 s, zum
  Rundenstart 45 s gesperrt. Während sie läuft, keine zweite.
- 60 s Countdown. Läuft er ab, gewinnt Chaos ("Prod ist Lava.").
- Zwei Hotfix-Punkte: das am weitesten auseinanderliegende Paar getypter Task-Anker der Map. Kein
  Eingriff in die Map-Dateien.
- `repair_sabotage {sabotageId: "prod_meltdown"}` innerhalb 60 px hält einen Punkt 12 s lang. Gelöst, wenn
  beide gleichzeitig gehalten sind, und zwar von zwei verschiedenen Lebenden. Sind höchstens 3 Spieler am
  Leben, darf es dieselbe Person sein, und ihr Punkt verfällt nicht.
- Alle 10 s läuft ein weiterer Raum mit Lava voll. Nie betroffen: War Room und die Räume der beiden
  Punkte. In der Lava: Tempo mal 0,55, Kaffee minus 8 pro Sekunde. Nach der Lösung fließt alles ab.
- Emergency Meeting während der Schmelze ist gesperrt (`MELTDOWN_ACTIVE`). Ein Leichenfund beendet sie.

### Bots

- Chaos-Bots täuschen Arbeit vor, sabotieren am passenden Objekt, schalten Einzelne ohne Zeugen aus,
  flüchten auch per Vent und lösen gelegentlich die Kernschmelze aus. Vorgetäuschte Arbeit bringt
  keinen Release-Fortschritt.
- Release-Bots reparieren Sabotagen (sie teilen sich bei der Schmelze auf) und melden Leichen in Sicht.
- Jeder Bot führt Buch: wen er wann wo gesehen hat. Er weiß nur, was `can_see` hergibt.
- Im Meeting sagen Bots 1 bis 2 kurze Sätze (Alibi, Beobachtung, Verdacht) und stimmen nach Verdacht ab.
  Chaos-Bots lügen. Kein Bot kennt fremde Rollen, außer Chaos untereinander.
- Zielwerte, per Simulation belegt: Runde mit 6 Bots im Schnitt 5 bis 9 Minuten, Chaos gewinnt 35 bis 60 %.

## Godot-Vertrag

Zielrenderer ist Compatibility (WebGL 2), denn nur der läuft im Web-Export. Geprüft wird mit
`--rendering-driver opengl3`.

### Welt und HUD

`world.gd` verdrahtet HUD und Netzwerk wie bisher über Signale (`has_signal`) und Methoden (`has_method`).
Bestehende Namen bleiben. Neu am HUD (`hud.gd`):

- Signale: `chat_sent(text)`, `emote_sent(emote)`, `repair_pressed(sabotage_id)`, `meeting_call_pressed()`
- Methoden: `add_chat_message(payload)`, `set_map_data(map_data)` (Raumtitel, Minimap),
  `set_local_position(x_px, y_px)` (Minimap, jeden Frame), `is_text_input_active() -> bool` (sperrt Tasten)
- `set_proximity_actions(actions)` bekommt zusätzlich `repair` (sabotage_id oder "") und `meeting` (bool)
- `apply_game_state` liest `meltdown`, `roster`, `lightsOff`, `commsDown` selbst

`world.gd` besitzt die Tasten in der Welt: E Task, F Reparatur, V Vent, Q Take-Down, R Leiche melden,
M Meeting, 1 bis 6 Emotes. Das HUD zeigt sie nur an und bietet Klick und Touch.

### Audio

Autoload `Sfx` (`scripts/audio/sfx.gd`): `Sfx.play(name)`, `Sfx.play_at(name, position)`,
`Sfx.set_music_state(state)`, `Sfx.set_volume(bus, linear)`. Namen: `task_done`, `sabotage`, `meltdown_start`,
`meltdown_tick`, `meltdown_resolved`, `takedown`, `body_found`, `meeting`, `vote`, `chat`, `emote`, `win`,
`lose`, `role_reveal`, `vent`, `repair`, `footstep`, `ui_click`. Zustände: `lobby`, `playing`, `meltdown`,
`meeting`, `ended`. Unbekannte Namen sind ein No-op.

## Dateigrenzen

| Strang      | Besitzt                                                                                                                                                                                                        |
| ----------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Server      | `app/` außer `app/game/bots/`, zugehörige `tests/`, `docs/PROTOCOL.md`                                                                                                                                         |
| Welt        | `godot-3d/scripts/` `world.gd`, `map_builder.gd`, `character.gd`, `protocol.gd`, `input_sender.gd`, `demo_*`, neu `fx/`; `shaders/`, `scenes/` außer HUD und Menüs, `project.godot`, neue Modelle in `assets/` |
| Godot-UI    | `main.gd`, `hud.gd`, `pause_menu.gd`, `mini_game_modal.gd`, `minigames/`, neu `ui/`, `scenes/hud`, `main`, `pause_menu`, `ws_client.gd`, Fonts, `export_presets.cfg`, Web-Shell                                |
| Godot-Audio | `scripts/audio/`, `assets/audio/`, Abschnitt `[autoload]` in `project.godot`                                                                                                                                   |
| 2D und Web  | `static/`, `tests-frontend/`                                                                                                                                                                                   |
| Betrieb     | `Dockerfile`, `.dockerignore`, `.github/workflows/`, `scripts/deploy*`, `scripts/godot-web-export.sh`, `docs/DEPLOY.md`                                                                                        |
| Bots        | `app/game/bots/`, `tests/test_bots*`, `scripts/simulate_rounds.py`, Balance-Konstanten                                                                                                                         |

## Betrieb

Ein Container (Python 3.12, uv, uvicorn auf Port 8000, ein Prozess, weil die Räume im Speicher leben) samt
Godot-Web-Export. GitHub Actions baut Export und Image und legt es in der GitHub Container Registry ab,
Coolify zieht das fertige Image. Healthcheck auf `/healthz`. Der EC2-Deploy entfällt.
