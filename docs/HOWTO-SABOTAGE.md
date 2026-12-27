# HOWTO: Eine neue Sabotage hinzufügen

Step-by-step für den Fall, dass du eine 10. Sabotage ergänzen willst (nach den 9 existierenden). Der Server-Code, der Map-Editor und der Browser-Client müssen alle mitziehen.

> **Architektur-Erinnerung:** Backend ist autoritativ. Wenn du eine neue Sabotage baust, schreibt sich der Effekt in `SabotagesController.trigger`, nicht im Frontend. Das Frontend zeigt nur den Button + Cooldown.

---

## 1. Definition in `app/game/sabotages.py`

Add a `SabotageDefinition` to `SABOTAGE_DEFINITIONS`:

```python
SabotageDefinition(
    id="rubber_duck_panic",  # Wire-Identifier, snake_case
    title="Rubber-Duck-Panic",  # Anzeigename im HUD
    cooldown_seconds=80.0,
    incidents_increase=15,  # optional, +n Incidents on trigger
    trigger_object_types=("dev_chair",),  # object-binding: an welchen MapObject-Typen triggerbar
    object_hint="Schreibtisch im Open Space",
)
```

Pflichtfelder: `id`, `title`, `cooldown_seconds`. Alles andere hat Defaults.

**Convention:** `trigger_object_types` ist Pflicht in der Praxis - ohne wird die Sabotage nur auf Maps ohne typed-anchors (legacy-Pfad) triggerbar. Heißt: **immer setzen**, sonst kommt sie auf den mitgelieferten Maps nicht zur Geltung.

## 2. Effekt in `app/game/controllers/sabotages.py`

In `SabotagesController.trigger()`:

- füge einen `elif sabotage_id == "rubber_duck_panic":` Block in den **Effekt-Switch** ein. Lies/schreibe Room-State über `room.<feldname>` (z.B. `room.pipeline_stability`, `room.coffee_level`, `room.lights_off`).
- füge einen `elif`-Block in den **Event-Switch** ein, der die Eventfeed-Zeile emittiert: `room._emit_event("warn", "Dev starrt eine Quietsche-Ente an. Niemand denkt mehr.")`.

Wenn die Sabotage einen **Repair-Pfad** braucht (wie `lights_out` und `comms_outage`), ergänze:

- den `elif` in `SabotagesController.repair()`,
- entweder ein `SabotagePanel` ODER ein `MapObject` mit `sabotageRepairId` in der Map (siehe `docs/maps.md`). Fehlt beides, wählt der Server eine Ersatzstelle (`app/game/map_layout.py`),
- den active-Flag-Block in `SabotagesController.tick()`.

Wenn die Sabotage nur einmalig wirkt (wie `merge_conflict_storm`), ist nichts davon nötig.

## 3. Map-Anchor (MapObject mit `objectType`)

Empfohlen: in `maps/office_complex.json` (Standard-Map) und den anderen Maps einen `MapObject` mit `objectType: "<dein_neuer_type>"` ergänzen - z.B. ein `desk` mit `objectType: "dev_chair"`. Der Server iteriert sowohl `taskAnchors` als auch `mapObjects` für das Object-Binding, beides funktioniert.

Legacy-Pfad: `taskAnchor`-Eintrag mit `objectType` setzen (für Maps ohne MapObjects).

Die aktuell genutzten `objectType`-Werte stehen in [`PROTOCOL.md`](PROTOCOL.md) (`tasks[i].objectType`), die Asset-Zuordnung in [`maps.md`](maps.md).

## 4. Frontend-Button

`static/sabotages.js` rendert die Buttons aus dem Server-state (`game_state.sabotages[]`). **Keine Änderung nötig** - wenn der Server eine neue ID liefert, wird sie automatisch gerendert. Anzeigename und Icon ergänzt du in `static/sabotages.js` (`TITLE_LABELS`) und `static/sprites.js`, für den Godot-Client in `godot-3d/scripts/ui/ui_text.gd`.

## 5. Tests

Pflicht: Ein neuer Test in `tests/test_sabotages.py`, der:

1. Den Chaos-Spieler an den richtigen Anchor snappt: `snap_to_object_for_sabotage(room, chaos_id, "rubber_duck_panic")`.
2. `room.apply_sabotage(chaos_id, "rubber_duck_panic")` aufruft.
3. Den erwarteten Effekt prüft (z.B. `room.incidents == 15`).

**Common gotcha:** Ohne `snap_to_object_for_sabotage` kommt `NOT_NEAR_OBJECT` - Object-Binding gilt für alle typed-anchor-Maps.

## 6. CI-Gate-Run

```bash
uv run pytest -k sabotage              # neuer Test grün?
uv run ruff check . && uv run ruff format --check .
```

Wenn das durchläuft, ist die Sabotage live nach Merge auf `main`.

---

## Wo nichts geändert werden muss

- `app/protocol.py`: Sabotagen sind generisch (id + cooldown + active-Flag). Keine neuen Pydantic-Models nötig.
- `app/game/game_room.py`: der Cleanup-Slice hat alle Sabotage-Logik in den Controller verschoben. Falls du was in `game_room.py` editieren willst, nochmal überlegen ob es nicht in `controllers/sabotages.py` gehört.
- `static/render.js` und `godot-3d/scripts/fx/` - die bekannten Effekte (Licht aus, Slack-Down, Kernschmelze) sind fertig. Eine neue Sabotage ohne neuen Render-Effekt braucht nichts.

---

## Beispiel-Diff (8.5 LoC im Schnitt)

Ein typischer "neue-Sabotage"-PR berührt:

- `app/game/sabotages.py`: +9 LoC (eine `SabotageDefinition`)
- `app/game/controllers/sabotages.py`: +4 LoC (Effekt + Event-emit)
- `maps/*.json`: +1 LoC pro Map (oder 0 wenn bestehender object_type)
- `tests/test_sabotages.py`: +15 LoC (ein Test)

Total ~30 Zeilen. Wenn dein Diff größer ist, hast du wahrscheinlich Spiellogik in den Client gedrückt - zurück zum Backend.
