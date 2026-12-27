# Godot-Client: Handoff

Onboarding für alle, die am 3D-Client unter `godot-3d/` arbeiten. Voraussetzung ist
Godot-4-Erfahrung, Vorwissen über das Spiel brauchst du keins.

- **Rolle:** Der Godot-Client ist der Hauptclient. Er wird als Web-Export unter `/godot/`
  ausgeliefert. Der 2D-Client unter `/play` ist die leichte Variante und zieht bei Regeln und
  Bugfixes mit.
- **Stand:** Dezember 2026, Version 2 ("Prod ist Lava"). Frühere Fassungen dieses Dokuments
  beschrieben den Spike vom April 2026; Lücken und Slice-Pläne daraus sind erledigt und stehen nur
  noch in der git-History.
- **Öffentliche Adresse:** `https://prod-is-lava.dev` (Betrieb: [`DEPLOY.md`](DEPLOY.md)).

Was diese Datei nicht wiederholt:

- [`AGENTS.md`](../AGENTS.md): Stack, Commands, CI-Gates, Konventionen
- [`PROTOCOL.md`](PROTOCOL.md): vollständiger WebSocket-Vertrag
- [`maps.md`](maps.md): Map-Schema und Kind-Katalog
- [`GAME_OVERVIEW.md`](GAME_OVERVIEW.md): Regeln und Balance
- [`GODOT-DEV-WITH-CLAUDE.md`](GODOT-DEV-WITH-CLAUDE.md): Rendern ohne Bildschirm, Iterations-Loop
- [`ASSET_SPEC.md`](ASSET_SPEC.md) und [`ASSET_LICENSE.md`](../ASSET_LICENSE.md): Assets

---

## 1. Architektur-Nordstern

> **Python entscheidet. Der Client zeigt nur an.**

- Der Server rechnet 20-mal pro Sekunde und ist für allen State autoritativ.
- Der Client sendet Eingaben und zeigt Snapshots, ohne eigene Spiellogik. Nur die eigene Figur bewegt er
  sofort: `fx/own_motion.gd` wiederholt dafür die Bewegungsregeln des Servers und gleicht mit
  `private_state.me` ab. Entscheidend bleibt der Server.
- `Proximity` rechnet zwar aus, welche Aktion gerade möglich ist, aber nur für Tasten-Hinweise und
  Buttons. Der Server prüft jede Aktion noch einmal.
- Geheimes kommt nur in `private_role` und `private_state`. `players` und `bodies` enthalten nur, was
  der eigene Spieler sehen kann. Fehlt jemand in `players`, ist er außer Sicht, nicht weg: Namen und
  öffentlich bekannter Status stehen in `roster`.

---

## 2. Projektstruktur

```text
godot-3d/
├── project.godot          Godot 4.6, Renderer "gl_compatibility" (WebGL 2), Autoload Sfx,
│                          globale Shader-Parameter g_focus, g_vis, g_mood, g_cut
├── export_presets.cfg     Web-Preset, ohne Thread-Support
├── web/shell.html         HTML-Hülle mit Ladebalken und WebGL-2-Hinweis
├── maps/                  Kopien von ../maps für Demo-Szenen und Client-Test, nur kinds.json
│                          ist auch Offline-Fallback
├── shaders/               Boden, Wände, Lava, Sichtmaske, Effekte
├── assets/                KayKit- und Kenney-Modelle, Audio, Fonts, UI-Icons
├── scenes/
│   ├── main.tscn          Einstieg: Startbildschirm und Lobby
│   ├── world.tscn         Spielwelt, entsteht beim Rundenstart
│   ├── hud.tscn · pause_menu.tscn · character.tscn
│   ├── demo_world.tscn · demo_world_followcam.tscn    Welt ohne Backend
│   └── ui_demo.tscn       alle Bildschirme mit Mock-Daten
├── tests/                 client_rules_test.gd, läuft in CI
└── scripts/
    ├── main.gd            Verbindung bis zum Rundenstart, Startbildschirm, Lobby
    ├── world.gd           verdrahtet Server-Nachrichten, HUD und Tasten
    ├── ws_client.gd       WebSocket-Wrapper
    ├── protocol.gd        Nachrichtentypen, Radien, server_to_world()
    ├── kinds_loader.gd    holt /api/kinds
    ├── input_sender.gd    WASD und Pfeile, höchstens 20 Hz
    ├── map_builder.gd     baut die Welt aus dem Map-JSON (delegiert an fx/)
    ├── character.gd       eine sichtbare Figur
    ├── hud.gd             Koordinator zwischen world.gd und scripts/ui/
    ├── mini_game_modal.gd Rahmen um das laufende Minispiel
    ├── pause_menu.gd
    ├── demo_world.gd      Skript beider Demo-Szenen
    ├── ui_demo.gd
    ├── fx/                Darstellung und Effekte der Welt
    ├── ui/                Teile der Oberfläche
    ├── audio/             Autoload Sfx, Musik-Mixer, Selbsttest
    └── minigames/         8 Minispiele, erben von MiniGameUi
```

### `scripts/fx/`

| Bereich         | Dateien                                                                                                             | Aufgabe                                                                                     |
| --------------- | ------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| Statische Welt  | `world_root`, `slab`, `wall_geometry`, `wall_builder`, `prop_factory`, `pace`                                       | einmal pro Map: Platte über der Lava, Wände, Möbel                                          |
| Dekoration      | `room_theme`, `room_dresser`, `room_layers`, `poster_atlas`, `mesh_batch`, `rack_dresser`, `lettering`, `occupancy` | deterministisch und ohne Kollision; wenige Meshes pro Raum                                  |
| Licht, Material | `atmosphere`, `world_materials`, `shader_warmup`, `quality`, `perf_probe`                                           | Stimmung über `g_mood`, Qualitätsstufen 0 bis 2 begrenzen im Browser die Pixel der Leinwand |
| Sicht           | `vision_fog`                                                                                                        | Wandschatten als Maske, die alle Welt-Shader lesen                                          |
| Spieler         | `player_sync`, `snapshot_clock`, `own_motion`, `vent_check`, `figure_mesh`, `camera_rig`                            | Figuren ein- und ausblenden, Interpolation, Kamera                                          |
| Spielzustände   | `meltdown_fx`, `bodies_fx`, `burst_fx`, `spark_mesh`, `interactables`                                               | Kernschmelze, Leichen, Einmal-Effekte, Marker                                               |
| Overlay         | `world_overlay`, `world_overlay_view`, `name_plates`, `plate_atlas`, `emote_icons`                                  | Namensschilder, Emotes, Tasten-Hinweise und Randpfeile in Bildschirmkoordinaten             |
| Anbindung       | `proximity`, `task_link`, `reconnector`, `sfx_proxy`                                                                | Reichweiten, Aufgaben und Minispiele, Wiederverbinden, Audio-Aufrufe                        |

### `scripts/ui/`

`ui_theme.gd` legt das Aussehen fest, `ui_kit.gd` liefert kleine Fabrikfunktionen, `ui_text.gd` übersetzt
Ids in deutsche Texte. Kleine Bausteine sind `action_button`, `key_cap`, `meter_bar` und `portrait`. Darauf
bauen auf:

- **Vor der Runde:** `start_screen`, `lobby_screen`, `settings_panel`, `portrait_studio`, `lava_backdrop`
- **In der Runde:** `play_layer` (Layout für Desktop und Handy) mit `status_strip`, `role_card`,
  `coffee_gauge`, `task_list`, `minimap`, `action_cluster`, `context_prompt`, `sabotage_bar`,
  `alert_banner`, `emote_bar`, `roster_panel`, `toast_stack`, `touch_controls`, `hint_guide`
- **Meeting und Ende:** `role_reveal`, `meeting_screen`, `vote_card`, `vote_reveal`, `chat_panel`,
  `end_screen`, `screen_fx`, `done_stamp`
- **Technik:** `reconnect_overlay`, `loading_cover`, `web_bridge` (Adresszeile, Zwischenablage), `user_prefs`,
  `hud_cache`

---

## 3. Ablauf

1. `main.gd` verbindet, schickt `join_room` und zeigt die Lobby.
2. Beim Rundenstart instanziiert `main.gd` die `world.tscn` und übergibt den `WSClient`, die Map und die
   letzten Snapshots. `world.gd` hängt sich vor dem ersten `await` an `message_received`, damit während
   des Aufbaus nichts verloren geht.
3. `world.gd` verteilt Nachrichten an `PlayerSync`, `Interactables`, `BodiesFx`, `MeltdownFx` und das HUD.
   HUD-Signale und Tasten gehen als Nachrichten zurück.
4. Nach der Runde kehrt die Welt mit offener Verbindung zu `main.tscn` zurück, und die Lobby öffnet sich
   wieder.

### Tasten

E Aufgabe, F Reparatur und Hotfix, V/B/N Schacht-Ausgänge, Q Take-Down, R Leiche melden, M Meeting, G Fähigkeit,
T Geister-Chat, Tab Teilnehmerliste, 1 bis 6 Emotes, Esc Menü. Während einer Texteingabe, im Minispiel und
im Menü sind sie gesperrt.

### HUD-Schnittstelle

`world.gd` schiebt State über Methoden hinein (`apply_game_state`, `add_chat_message`, `set_map_data`,
`set_local_position`, `set_proximity_actions`, `show_error`, `hide_endscreen` und weitere) und hört auf
Signale (`chat_sent`, `emote_sent`, `repair_pressed`, `sabotage_pressed`, `vote_pressed`, `takedown_pressed`
und weitere). Nichts im HUD redet selbst mit dem Server.

Licht aus stellt die Welt selbst dar. Das HUD legt dafür keine dunkle Fläche darüber.

### Audio

Einziger Zugang ist das Autoload `Sfx`: `play(name)`, `play_at(name, position)`, `set_music_state(state)`,
`set_volume(bus, 0..1)`. Unbekannte Namen sind ein No-op. Dateien und Lautstärken stehen in
`audio/sound_bank.gd`, erzeugt werden die eigenen Sounds von `scripts/generate_sfx.py`. Im Browser bleibt es
bis zum ersten Klick oder Tastendruck still; der gewünschte Musikzustand wird gemerkt.

---

## 4. Koordinaten, Tick und Verbindung

- **Welt:** Server-Koordinaten sind Pixel, Ursprung oben links, y nach unten. `Protocol.WORLD_SCALE = 0.01`.
  Server (x, y) wird zu Godot (x \* 0.01, 0, y \* 0.01). Immer über `Protocol.server_to_world()` gehen, nie
  selbst multiplizieren.
- **Größe:** Standard-Map `office_complex` mit 6400 x 3800 px, also 64 x 38 Einheiten.
- **Interpolation:** `SnapshotClock` spielt die anderen Spieler leicht verzögert ab, je nach Leitung 100 bis
  350 ms, und gleicht Netz-Schwankungen durch minimal schnelleres oder langsameres Abspielen aus. Bei
  Teleports wird gesprungen. Andere Spieler nie über den letzten Snapshot hinaus rechnen. Die eigene Figur
  läuft über `OwnMotion`.
- **Reichweiten:** stehen in `protocol.gd` und spiegeln den Server. Dort sind Aufgaben, Panels, Schächte und
  Sabotage-Objekte bis 70 px erreichbar, Hotfix und Leichen bis 60, Take-Down bis 64. Der Client darf enger
  sein, nie weiter.
- **Positionen:** Aufgaben, Panels, Schächte und Hotfix-Punkte aus `game_state` sind begehbare Stellen neben
  dem Möbel. Die Map-Daten sind nur der Fallback.

### Wiederverbinden

Der Server hält den Platz 30 Sekunden frei, in jeder Phase. `room_joined` liefert neben `playerId` ein geheimes
`rejoinToken`, das nur dieser Client bekommt. `rejoin` braucht `roomCode`, `playerId` und `rejoinToken`; fehlt
das Token oder ist es falsch, kommt derselbe Fehler wie bei einem unbekannten Spieler
(`REJOIN_NOT_AVAILABLE`). `fx/reconnector.gd` versucht es bis zu achtmal. Token nie loggen oder anzeigen.

### Kaffee und Chaos-Partner

- `private_state` kommt jeden Tick an jeden: eigener Kaffee, Cooldowns, `visionRadius`, `inLava`.
- `private_state.chaosMates` nennt Chaos-Agenten die Ids der anderen Chaos-Agenten. Für das Release-Team ist
  die Liste immer leer. Anzeigen nur für Chaos: Rollenkarte, Teilnehmerliste, Akzent am Namensschild.

### camelCase

Auf der Leitung steht camelCase. `dict["coffee_energy"]` scheitert still, richtig ist `coffeeEnergy`.

---

## 5. Map

Die Map kommt mit `room_joined` und `lobby_state` vom Server. Wände stehen nicht im JSON: Sie entstehen aus
den Raumkanten minus `doors`. `fx/wall_geometry.gd` spiegelt dafür `compute_walls()` aus
`app/game/game_map.py`. Wer die eine Seite ändert, muss die andere nachziehen (und
`static/map-geometry.js`).

`mapObjects` rendert `fx/prop_factory.gd`. Welches Modell zu welchem Kind gehört, steht in `maps/kinds.json`,
das der Client über `/api/kinds` lädt. `rotation` 90 und 270 vertauschen Breite und Tiefe der
Kollisionsfläche.

`godot-3d/maps/*.json` sind Kopien. Nach einer Änderung an `maps/` mitkopieren, sonst arbeiten Demo-Szenen und
`tests/client_rules_test.gd` mit einem alten Stand. Nur `kinds.json` ist auch der Offline-Fallback.

Regel für Dekoration (`room_dresser.gd`): Nichts darf wie ein Hindernis aussehen, das keines ist. Flach auf
dem Boden, an der Wand oder als kleine Pflanze in der Ecke.

---

## 6. Lokales Setup

```bash
uv sync
uv run uvicorn app.main:app --reload            # Backend, Port 8000
godot --headless --path godot-3d --import       # nach Clone oder Asset-Änderung
godot --editor godot-3d                         # F5 startet main.tscn
```

**Windows mit WSL2:** Backend in WSL, Editor unter Windows, Projekt über den UNC-Pfad
`\\wsl.localhost\<DISTRO>\home\<user>\<repo>\godot-3d\project.godot` öffnen. Als Server
`ws://127.0.0.1:8000/ws` nehmen, nicht `localhost`: Windows versucht sonst zuerst IPv6 und wartet lange auf
den Timeout.

### Ohne Backend ansehen

`demo_world_followcam.tscn` (Spielkamera) und `demo_world.tscn` (Aufsicht) füttern die echte `world.gd` mit
nachgebauten Snapshots. Umgebungsvariablen wählen die Situation, dokumentiert am Anfang von
`scripts/demo_world.gd`:

```bash
DEMO_MAP=office_complex DEMO_STATE=meltdown,bodies \
  godot --path godot-3d --rendering-driver opengl3 \
  --scene res://scenes/demo_world_followcam.tscn
```

Die Oberfläche zeigt `scenes/ui_demo.tscn`. `UI_DEMO` wählt den Bildschirm, mit `UI_SHOTS=/verzeichnis`
speichert die Szene pro Bildschirm ein PNG und beendet sich.

---

## 7. Prüfen und ausliefern

- **Skripte und Szenen laden:** `scripts/godot-check.sh`, auch in CI (`.github/workflows/ci.yml`, Job `web-export`).
  Er schlägt inzwischen wirklich fehl, wenn ein Skript nicht lädt; bis Dezember 2026 meldete er immer Erfolg.
- **Client-Regeln:** `godot --headless --path godot-3d --script res://tests/client_rules_test.gd`, auch in CI
- **Audio:** `godot --headless --path godot-3d res://scripts/audio/sfx_selftest.tscn`
- **Web-Export:** `scripts/godot-web-export.sh` baut nach `godot-3d/exports/` (gitignored) samt `.gz` und
  `.br`. `--serve` startet danach das Backend, dann `http://localhost:8000/godot/`.
- **CI:** baut den Export, packt ihn ins Docker-Image und testet den laufenden Container.

Der Export läuft ohne Threads und braucht deshalb keine COOP/COEP-Header. Der Server schickt sie für
`/godot/` trotzdem, das stört nicht.

**Renderer:** Nur `gl_compatibility` läuft im Web. Immer mit `--rendering-driver opengl3` prüfen, sonst sieht
man etwas, das es im Browser nicht gibt.

---

## 8. Stolperfallen

- **`godot --check-only` auf einzelne Dateien kennt keine Autoloads** und meldet bei Skripten mit `Sfx`
  Scheinfehler. Deshalb lädt `scripts/godot-check.sh` das ganze Projekt.
- **Kenney-Animationen loopen nicht von selbst.** `loop_mode` beim Laden auf `LOOP_LINEAR` setzen, sonst
  friert die Figur nach einem Durchlauf ein.
- **Neue `class_name` oder geänderte Signaturen:** Im Editor "Reload Current Project", per Kommandozeile
  einmal `--import`. Der Klassen-Cache ist hartnäckig.
- **Meshes nicht von der GPU zurücklesen.** Das hat den Weltaufbau im Browser auf 8 bis 14 Sekunden gebracht.
  Möbel laufen deshalb als `MultiMesh`.
- **Shader beim Laden vorwärmen** (`shader_warmup.gd`). WebGL kompiliert sonst beim ersten Einsatz, also
  genau dann, wenn die Kernschmelze beginnt.
- **Browser-Tab im Hintergrund:** `ws_client.gd` verarbeitet nach einer Pause nur den neuesten Snapshot. Läuft
  der Empfangspuffer über, verbindet der Client neu, statt still Nachrichten zu verlieren.
- **HUD-Ebenen:** Namensschilder und Hinweise liegen auf Ebene 0, das HUD darüber.

---

## 9. Offen

- Bildrate auf Handys ist nicht gemessen, auf Laptops fehlt eine neue Messung nach der letzten Optimierung.
- Safari und iOS sind ungetestet.
- Eine Runde mit mehreren Menschen im 3D-Client steht aus.

Reihenfolge und Prioritäten stehen in [`ROADMAP.md`](ROADMAP.md). Fragen gerne als GitHub-Issue mit Label
`godot`.
