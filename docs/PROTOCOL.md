# WebSocket Protocol

Single Source of Truth für das Netzwerk-Protokoll zwischen MCM-Server und Clients. Browser- und Godot-Client sprechen exakt das gleiche Protokoll. Stand: 2026-12-26, "Prod is Lava 2".

**Endpoint:** `wss://<host>/ws` (live: `wss://prod-is-lava.dev/ws`)
**Format:** UTF-8 JSON, ein Frame = eine Message.
**Konvention:** Wire-Format ist **camelCase**. Server validiert mit Pydantic; unbekannte Typen oder fehlerhafte Payloads werfen `ValidationError` und der Server schickt einen `error`-Frame zurück.
**Authoritative source:** `app/protocol.py` (Pydantic-Modelle) plus `app/game/game_room.py::_public_state_base` und `public_state_for` (Sichtfilter). Wenn dieses Doc widerspricht, hat der Code recht, und dann ist dieses Doc zu aktualisieren.
**Architekturregel:** Der Server entscheidet, der Client zeigt an. Was ein Spieler nicht wissen darf, steht gar nicht erst im Frame.

---

## 1. Frame-Struktur

```jsonc
{
  "type": "<message_type>",
  "payload": {
    /* type-specific */
  },
}
```

Beide Richtungen (Client→Server und Server→Client) verwenden diese Hülle.

---

## 2. Lebenszyklus einer Verbindung

```text
Client                                                       Server
  |                                                            |
  | -- WebSocket /ws ---------------------------------------->  |
  |                                                            |
  | <-------------------------------------- (verbunden, idle) -|
  |                                                            |
  | -- join_room(roomCode, playerName) -------------------->   |   (alternativ: rejoin)
  |                                                            |
  | <-- room_joined(roomCode, playerId, rejoinToken, map) ----|
  | <-- lobby_state(roomCode, players[], availableMaps[], ...)|   (broadcast)
  |                                                            |
  | -- select_map(mapId) [host only, optional] ------------>   |
  | <-- lobby_state(...selectedMapId/map updated) -------------|
  |                                                            |
  | -- start_game(demo?) [host only] --------------------->    |
  |                                                            |
  | <-- private_role(role, team, description, availSabotages)-|   (privat pro Spieler)
  | <-- game_state(phase=playing, ...) ----------------------|   (jetzt 20 Hz)
  | <-- private_state(coffeeEnergy, visionRadius, ...) ------|   (privat, an alle, jeder Tick)
  |                                                            |
  | -- player_input / task_hold_start / trigger_sabotage /     |
  |    repair_sabotage / use_vent / trigger_takedown /         |
  |    report_body / mini_game_input / send_emote -------->   |
  | <-- game_state .........................................|
  | <-- mini_game_started / mini_game_state / completed -----|   (privat, an Mini-Game-Spieler)
  |                                                            |
  | -- call_emergency_meeting [in War Room] -------------->    |
  | <-- game_state(phase=meeting, meeting=...) --------------|
  | -- send_chat ----------------------------------------->    |
  | <-- chat_message ----------------------------------------|
  | -- cast_vote / skip_vote ----------------------------->    |
  | <-- game_state(phase=verdict, meeting=null, ...) --------|   (die Welt steht 5,5 s)
  | <-- voting_result(removedPlayerId, ...) ----------------|
  | <-- game_state(phase=playing, ...) ----------------------|   (oder gleich phase=ended)
  |                                                            |
  | (Win-Condition erfüllt)                                   |
  | <-- game_state(phase=ended, ...) ------------------------|
  | <-- game_ended(winner, reason, players[]) ---------------|
  |                                                            |
  | -- return_to_lobby [host only] ---------------------->     |   (alternativ: leave_room jeder Spieler,
  | <-- lobby_state .........................................|    abort_round host während Runde)
```

Disconnect-Verhalten: Server hält die Spieler-ID 30 s offen (`RECONNECT_GRACE_SECONDS`). Client kann mit `rejoin(roomCode, playerId, rejoinToken)` denselben Slot zurückholen, und zwar in jeder Phase, auch in der Lobby und nach der Runde. Nach Ablauf der Frist wird der Slot freigegeben und ein erneuter Join muss als neuer Spieler über `join_room` laufen.

**Langsame Clients.** Jede Verbindung hat ihre eigene Sendewarteschlange. Kommt ein Client nicht hinterher, ersetzt der neueste `game_state`, `private_state` oder `lobby_state` den noch wartenden, er überspringt also Snapshots. Alle anderen Frames bleiben vollständig und in Reihenfolge. Nach 45 s ohne Abnahme oder mehr als 256 wartenden Frames trennt der Server.

**Limits.** Ein Frame darf höchstens 8192 Zeichen haben (`MESSAGE_TOO_LARGE`), nur Text, kein Binary. Über 60 Nachrichten pro Sekunde (Burst 120) liest der Server langsamer, er trennt nicht. Dasselbe gilt ab 5 Lobby-Aktionen pro Sekunde (Burst 15; Beitreten, Verlassen, Map, Rolle, Bots, Start) und ab 10 pro Sekunde von einer Adresse zusammen.

**Close-Codes des Servers.** Vor jedem kommt ein passender `error`-Frame.

| Code | `error.code`           | Bedeutung                                                                                                                            |
| ---- | ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| 4001 | `SEAT_TAKEN_OVER`      | Eine neue Verbindung hat den Platz per `rejoin` übernommen. **Nicht selbst neu verbinden**, sonst nehmen sich zwei Tabs den Platz ab |
| 4002 | `ROOM_CLOSED`          | 30 Minuten lang keine Aktion in Lobby oder Endscreen, der Raum ist weg                                                               |
| 4003 | `TOO_MANY_CONNECTIONS` | Mehr als 60 Verbindungen von einer Adresse (`MCM_MAX_SOCKETS_PER_ADDRESS`)                                                           |
| 4004 | `IDLE`                 | Verbindung war 10 Minuten lang in keinem Raum                                                                                        |

---

## 3. Phasen (State-Machine)

```text
LOBBY --(host: start_game)--> PLAYING --(call_emergency_meeting | report_body)--> MEETING
  ^                              |     ^                                             |
  |              (win condition) |     |                                             | (timer 0 oder
  |                              |     +--- (nach 5,5 s) --- VERDICT <---------------+  alle voted)
  |                              v                             |
  |                            ENDED  <--- (Stimme entscheidet)+
  |                              |
  |                              | (host: return_to_lobby ODER abort_round)
  +------------------------------+
```

| Phase     | Server-Tick                                         | Erlaubte Inputs                                                                                                                                                                                                                                                                                            |
| --------- | --------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `LOBBY`   | inaktiv                                             | `join_room`, `rejoin`, `select_map` (Host), `set_preferred_role`, `add_bot` / `remove_bot` (Host), `send_chat`, `start_game` (Host), `leave_room`                                                                                                                                                          |
| `PLAYING` | 20 Hz: Movement, Tasks, Sabotagen, Timer, Win-Check | `player_input`, `task_hold_start`, `task_hold_stop`, `trigger_sabotage` (Chaos), `repair_sabotage`, `use_vent` (Chaos), `trigger_takedown` (Chaos), `report_body`, `call_emergency_meeting`, `mini_game_input`, `use_ability`, `send_emote`, `send_chat` (nur Geister), `abort_round` (Host), `leave_room` |
| `MEETING` | 20 Hz: Meeting-Timer + Auto-Resolve                 | `cast_vote`, `skip_vote` (lebende Spieler), `send_chat`, `abort_round` (Host), `leave_room`                                                                                                                                                                                                                |
| `VERDICT` | 20 Hz: nur die Pause selbst läuft ab                | `player_input` (wirkt erst danach), `send_chat` (nur Geister), `abort_round` (Host), `leave_room`                                                                                                                                                                                                          |
| `ENDED`   | inaktiv                                             | `return_to_lobby` (Host), `send_chat`, `leave_room`                                                                                                                                                                                                                                                        |

**`VERDICT`** beginnt mit dem Tick, der die Stimmen auszählt, und dauert 5,5 s (`VERDICT_SECONDS`). In der Zeit zeigen die Clients das Ergebnis aus `voting_result`. Rundenuhr, Kernschmelze, Kaffee, Cooldowns und Bots stehen, niemand bewegt sich, und jede Aktion bekommt `WRONG_PHASE`. Wer gerade rausgeflogen ist, zählt schon als Geist. `meeting` ist `null`, `players` enthält wie im Meeting alle Lebenden. Hat die Stimme die Runde entschieden, folgt direkt `ENDED` mit `finalSummary`, ohne einen Tick `PLAYING` dazwischen.

---

## 4. Client → Server

### `join_room`

Erste Aktion nach Connect (sofern keine alte Session per `rejoin` reaktiviert wird). Erzeugt den Raum wenn der Code neu ist, sonst Beitritt.

```jsonc
{
  "type": "join_room",
  "payload": {
    "roomCode": "ABCD",
    "playerName": "Sven",
  },
}
```

**Server antwortet** mit `room_joined` an den Joiner und `lobby_state` an alle. Bei Fehler `error` mit `code` aus:

- `ROOM_FULL` (>= 12 Spieler)
- `NAME_TAKEN`
- `INVALID_NAME` (leer nach dem Bereinigen; Steuerzeichen fallen weg, Länge maximal 20)
- `INVALID_ROOM_CODE` (nur A-Z und 0-9, 1 bis 12 Zeichen)
- `ROUND_RUNNING` (Beitritt während PLAYING oder MEETING)
- `SERVER_FULL` (200 Räume gleichzeitig)
- `TOO_MANY_ROOMS` (12 offene Räume von einer Adresse, `MCM_MAX_ROOMS_PER_ADDRESS`)

Wer schon in einem Raum sitzt, verlässt ihn erst, wenn der neue Beitritt klappt. Ein Beitritt in den eigenen Raum behält den Platz und ändert in der Lobby höchstens den Namen. Außerhalb einer Runde darf man den Namen eines getrennten Spielers sofort wieder nehmen, dessen alter Platz verfällt dann.

### `rejoin`

Verbindung wiederherstellen ohne neuen Spielerslot zu beanspruchen. Innerhalb von 30 s nach Disconnect (`RECONNECT_GRACE_SECONDS`).

```jsonc
{
  "type": "rejoin",
  "payload": {
    "roomCode": "ABCD",
    "playerId": "abc1234567890def",
    "rejoinToken": "Zk3v...", // aus room_joined
  },
}
```

`playerId` steht für alle sichtbar in jedem `game_state`. Dass der Platz wirklich dir gehört, belegt nur der `rejoinToken`.

**Server antwortet** mit `room_joined`, ggf. `private_role`, dann `lobby_state` (LOBBY) oder `game_state` (sonst), in ENDED dazu `game_ended`, und dem bisherigen Chatverlauf als `chat_message`-Frames. Bei Fehler:

- `REJOIN_NOT_AVAILABLE` (Raum nicht vorhanden, Spieler-ID unbekannt, Token fehlt oder ist falsch, Grace-Period abgelaufen, oder zwei Clients nehmen sich den Platz ständig gegenseitig ab). Ein falscher Token liest sich genau wie eine unbekannte Spieler-ID.

Mit dem richtigen Token klappt `rejoin` auch, wenn die alte Verbindung für den Server noch offen aussieht, etwa nach dem Wechsel von WLAN zu Mobilfunk. Die alte bekommt dann `SEAT_TAKEN_OVER` und wird geschlossen. Ein offenes Mini-Game geht dabei verloren.

### `start_game`

Nur vom Host akzeptiert. Wechselt Phase `LOBBY` → `PLAYING`.

```jsonc
{
  "type": "start_game",
  "payload": {
    "demo": false, // optional, default false; wenn true: Mindestzahl übersprungen, Solo-Spieler wird Chaos
  },
}
```

**Server antwortet** mit `private_role` (privat pro Spieler) und `game_state` (broadcast). Bei Fehler `error`:

- `NOT_HOST`
- `WRONG_PHASE` (nicht in LOBBY)
- `NOT_ENOUGH_PLAYERS` (weniger als 4 ohne `demo`, Bots zählen mit)
- `PLAYER_OFFLINE` (jemand in der Lobby ist getrennt; nach höchstens 30 s ist der Platz frei)
- `SERVER_BUSY` (zu viele laufende Runden oder der Tick ist ausgelastet)

### `select_map`

Nur Host, nur in LOBBY. Wechselt die für die nächste Runde verwendete Map.

```jsonc
{
  "type": "select_map",
  "payload": { "mapId": "office_complex" },
}
```

**Server antwortet** mit `lobby_state` (broadcast) mit aktualisiertem `selectedMapId` und `map`. Bei Fehler `error`:

- `NOT_HOST`
- `WRONG_PHASE`
- `UNKNOWN_MAP` (Map-ID nicht im Registry)

### `set_preferred_role`

Wunschrolle für die nächste Runde, `null` heißt "egal". Der Server berücksichtigt sie beim Start nach Möglichkeit.

```jsonc
{ "type": "set_preferred_role", "payload": { "role": "qa_lead" } }
```

**Server antwortet** in der Lobby mit `lobby_state` (broadcast), wenn sich der Wunsch geändert hat. Einen Fehler gibt es nicht: Unbekannte Ids und Chaos-Rollen speichert der Server still als `null`.

### `player_input`

Aktueller Tasten-Zustand (state, nicht event). Server speichert; Tick wendet ihn an.

```jsonc
{
  "type": "player_input",
  "payload": {
    "up": true,
    "down": false,
    "left": false,
    "right": true,
  },
}
```

Idempotent. Geister (Spectator-Mode, Tier 2.6) dürfen sich weiter bewegen, eliminierte Spieler ohne Verbindung werden ignoriert.

### `task_hold_start` / `task_hold_stop`

Beginnt/beendet das Halten eines Tasks. Server checkt Proximity (70 px um `tasks[i].x/y`) und Phase. Wenn die Task ein `mini_game` trägt (Tier 3.1+), öffnet `task_hold_start` stattdessen eine Mini-Game-Session und das Hold-E-Verhalten greift nicht.

```jsonc
{ "type": "task_hold_start", "payload": { "taskId": "fix_unit_tests" } }
{ "type": "task_hold_stop",  "payload": { "taskId": "fix_unit_tests" } }
```

`task_hold_stop` cancelt auch eine laufende Mini-Game-Session ohne Reward (siehe `mini_game_completed` mit `success=false`).

Errors auf `task_hold_start`:

- `WRONG_PHASE`
- `UNKNOWN_TASK`
- `TASK_ON_COOLDOWN`
- `TASK_TOO_FAR`
- `PLAYER_ELIMINATED`
- `MINI_GAME_ALREADY_ACTIVE` (versucht zweite Mini-Game-Session zu starten)
- `UNKNOWN_MINI_GAME` (Task verweist auf nicht-registrierte Mini-Game-ID)

`task_hold_stop` ist tolerant - Aufruf ohne aktiven Hold ist No-op.

### `trigger_sabotage`

Nur Chaos-Agenten. Server prüft Cooldown und ob `comms_outage` aktiv ist (blockiert andere Sabotagen).

```jsonc
{ "type": "trigger_sabotage", "payload": { "sabotageId": "ci_cd_red" } }
```

Verfügbare Sabotage-IDs (Stand Tier 2.5):

- `ci_cd_red`
- `coffee_outage`
- `mandatory_meeting`
- `merge_conflict_storm`
- `fake_customer_request`
- `flaky_tests`
- `lights_out` (Tier 2.4 - Vignette + Repair-Panel im Server-Room)
- `comms_outage` (Tier 2.5 - blockiert Tasks + andere Sabotagen, Repair-Panel im War-Room)
- `prod_meltdown` ("Prod ist Lava": Countdown, zwei Hotfix-Punkte, Lava; zum Rundenstart 45 s gesperrt, siehe `game_state.meltdown`)

Client kennt die Liste aus `private_role.availableSabotages`.

Errors:

- `WRONG_PHASE`
- `UNKNOWN_PLAYER`
- `PLAYER_ELIMINATED`
- `NOT_CHAOS_AGENT`
- `UNKNOWN_SABOTAGE`
- `SABOTAGE_ON_COOLDOWN`
- `COMMS_DOWN` (beim Trigger während `comms_outage` aktiv ist und die ausgewählte Sabotage nicht `comms_outage` selbst ist)
- `MELTDOWN_ACTIVE` (`prod_meltdown`, während sie schon läuft)
- `NOT_NEAR_OBJECT` (Tier 2.7 rework: Chaos nicht in 70 px Reichweite eines Task-Anchors mit passendem `objectType` für die getriggerte Sabotage; nur wenn die Map mind. einen typed Anchor hat)

### `repair_sabotage`

Lebende Spieler in Reichweite eines Repair-Panels (`SABOTAGE_PANEL_INTERACTION_RADIUS = 70 px`, Positionen in `game_state.sabotagePanels`) reparieren `lights_out` oder `comms_outage` mit einem Aufruf. Jede Map hat für beide mindestens ein Panel: fehlt eines, weicht der Server auf einen typisierten Anchor aus.

`prod_meltdown` läuft über dieselbe Nachricht: Innerhalb von 60 px um einen Punkt aus `game_state.meltdown.points` hält sie diesen Punkt 12 s lang, ein erneuter Aufruf verlängert. Gelöst ist die Schmelze, wenn beide Punkte gleichzeitig von zwei verschiedenen Personen gehalten werden. Leben (soweit öffentlich bekannt) höchstens 3 verbundene Spieler, darf es dieselbe Person sein, und die Punkte verfallen nicht mehr.

```jsonc
{ "type": "repair_sabotage", "payload": { "sabotageId": "lights_out" } }
```

Errors:

- `WRONG_PHASE`
- `UNKNOWN_SABOTAGE`
- `SABOTAGE_NOT_ACTIVE` (gerade nicht kaputt)
- `SABOTAGE_NOT_REPAIRABLE` (diese Sabotage hat nichts zu reparieren)
- `TOO_FAR` (Spieler nicht in Reichweite)
- `PLAYER_ELIMINATED`
- `UNKNOWN_PLAYER`

### `use_vent`

Nur Chaos-Agenten. Spieler steht an einem Vent (`VENT_INTERACTION_RADIUS = 70 px`), wird zu `targetVentId` teleportiert, sofern dieser in der `connectedTo`-Liste des Source-Vents enthalten ist.

```jsonc
{ "type": "use_vent", "payload": { "targetVentId": "vent_kitchen" } }
```

Errors:

- `WRONG_PHASE`
- `NOT_CHAOS_AGENT`
- `PLAYER_ELIMINATED`
- `NO_VENT_NEARBY` (Spieler steht an keinem Vent)
- `UNKNOWN_VENT` (Target-Vent existiert nicht)
- `VENT_NOT_CONNECTED` (Target-Vent ist nicht mit der Source verbunden)
- `UNKNOWN_PLAYER`

### `trigger_takedown`

Nur Chaos-Agenten. Eliminiert ein lebendes Mitglied des Release-Teams im Take-Down-Radius (`TAKEDOWN_RADIUS = 64 px`), nicht durch Wände. Cooldown `TAKEDOWN_COOLDOWN = 25 s` (siehe `private_state`), zum Rundenstart und nach jedem Meeting mindestens 15 s.

```jsonc
{ "type": "trigger_takedown", "payload": { "targetPlayerId": "abc..." } }
```

Effekte: Target wird `isAlive=false`, ein Body-Eintrag erscheint in `game_state.bodies` (für alle in Sicht), Take-Down-Cooldown des Täters wird gesetzt.

Errors:

- `WRONG_PHASE`
- `NOT_CHAOS_AGENT`
- `PLAYER_ELIMINATED` (Täter selbst)
- `UNKNOWN_TARGET`
- `INVALID_TARGET` (man selbst oder ein anderer Chaos-Agent)
- `TARGET_ELIMINATED` (Tod ist öffentlich bekannt)
- `OUT_OF_RANGE` (Target außerhalb 64 px, hinter einer Wand oder unentdeckt tot; der Unterschied wäre ein Leak)
- `TAKEDOWN_ON_COOLDOWN`
- `UNKNOWN_PLAYER`

### `report_body`

Jeder lebende Spieler in Nähe einer Leiche (60 px) kann sie reporten. Triggert MEETING-Phase und beendet eine laufende Kernschmelze.

```jsonc
{ "type": "report_body", "payload": { "bodyId": "body_abc..." } }
```

Errors:

- `WRONG_PHASE`
- `PLAYER_ELIMINATED`
- `UNKNOWN_BODY`
- `OUT_OF_RANGE`
- `UNKNOWN_PLAYER`

### `call_emergency_meeting`

Triggert MEETING-Phase. Spieler muss im War Room stehen + sein einziges Meeting noch übrig haben.

```jsonc
{ "type": "call_emergency_meeting", "payload": {} }
```

Errors:

- `WRONG_PHASE`
- `UNKNOWN_PLAYER`
- `PLAYER_ELIMINATED`
- `MELTDOWN_ACTIVE` (während der Kernschmelze gesperrt, gilt auch für die Fähigkeit `standup`)
- `NOT_IN_WAR_ROOM`
- `NO_MEETING_LEFT`

Beim Wechsel nach MEETING, egal wodurch, stellt der Server alle Lebenden im Kreis in den War Room, entfernt alle Leichen und macht alle Tode öffentlich.

### `cast_vote` / `skip_vote`

Während MEETING-Phase. Lebende Spieler nur. Eine Abstimmung pro Spieler (Re-Vote überschreibt).

```jsonc
{ "type": "cast_vote", "payload": { "targetPlayerId": "abc..." } }
{ "type": "skip_vote", "payload": {} }
```

Errors auf `cast_vote`:

- `WRONG_PHASE`
- `CANNOT_VOTE` (Voter nicht lebend)
- `INVALID_TARGET` (Target unbekannt oder eliminiert)

### `use_ability`

Löst die aktive Fähigkeit der eigenen Rolle aus, einmal pro Runde und nur lebend. Welche das ist, steht in `private_role.abilityId`.

```jsonc
{ "type": "use_ability", "payload": {} }
```

Antwort: kein eigener Frame, die Wirkung steht im nächsten `game_state` und als Eintrag in `events`. `private_state.abilityUsed` wird `true`.

Errors:

- `WRONG_PHASE` (nur PLAYING)
- `UNKNOWN_PLAYER`
- `PLAYER_ELIMINATED`
- `NO_ABILITY`
- `ABILITY_ALREADY_USED`
- `NOTHING_TO_REPRODUCE` (`reproduce_bug`, solange noch nichts sabotiert wurde)
- `MELTDOWN_ACTIVE` (`standup` während der Kernschmelze)

### `mini_game_input`

Spieler-Input innerhalb einer aktiven Mini-Game-Session. `action` ist plugin-spezifisch (z.B. `click`, `connect`, `stop`); der Server leitet ihn an das passende Plugin weiter, das eigene Validierung durchführt.

```jsonc
{
  "type": "mini_game_input",
  "payload": {
    "action": "connect",
    "params": { "sourceId": "s0", "destinationId": "d2" },
  },
}
```

Errors:

- `NO_ACTIVE_MINI_GAME`
- `UNKNOWN_ACTION` (vom Plugin)
- `INVALID_PARAMS` (vom Plugin)
- weitere plugin-spezifische Codes (z.B. `UNKNOWN_TEST`, `UNKNOWN_NODE`)

### `send_chat`

```jsonc
{ "type": "send_chat", "payload": { "text": "Wo warst du?" } }
```

Erlaubt in LOBBY, MEETING und ENDED, für Geister auch in PLAYING und VERDICT. Der Server bereinigt den Text (Whitespace, unsichtbare Zeichen) und kürzt auf 200 Zeichen, Leeres wird still verworfen. Während einer Runde lesen nur Geister, was Geister schreiben. Antwort: `chat_message` an alle Empfänger, auch an den Absender.

Errors: `CHAT_NOT_ALLOWED`, `CHAT_RATE_LIMIT` (eine Nachricht pro Sekunde), `UNKNOWN_PLAYER`

### `send_emote`

```jsonc
{ "type": "send_emote", "payload": { "emote": "sus" } }
```

Nur lebend und in PLAYING. Ids: `thumbs_up`, `thumbs_down`, `sus`, `coffee`, `fire`, `help`. Steht 2,5 s lang in `players[i].emote`, also nur für Spieler in Sicht.

Errors: `WRONG_PHASE`, `PLAYER_ELIMINATED`, `UNKNOWN_EMOTE`, `UNKNOWN_PLAYER`

### `return_to_lobby`

Nur in Phase `ENDED`, nur Host. Setzt Raum auf `LOBBY` zurück, alle Spieler leben wieder, neue Rollen-Verteilung beim nächsten `start_game`.

```jsonc
{ "type": "return_to_lobby", "payload": {} }
```

Errors:

- `NOT_HOST`
- `WRONG_PHASE`

### `abort_round`

Nur Host, beendet die laufende Runde sofort und springt nach LOBBY zurück.

```jsonc
{ "type": "abort_round", "payload": {} }
```

Errors:

- `NOT_HOST`
- `WRONG_PHASE` (nur PLAYING/MEETING/VERDICT erlaubt)

### `leave_room`

Jeder Spieler. Trennt die Session ohne 30-s-Reconnect-Grace.

```jsonc
{ "type": "leave_room", "payload": {} }
```

Antwort: kein eigener Frame, aber `lobby_state` (Broadcast) reflektiert die Entfernung.

### `add_bot` / `remove_bot` (Tier 3.9.2)

Host-only, Lobby-only. Erstellt bzw. entfernt einen AI-NPC im Raum.

```jsonc
{ "type": "add_bot", "payload": { "name": "Bot-Custom" } }
{ "type": "remove_bot", "payload": { "botId": "abc1234567890def" } }
```

`name` ist optional - Default ist der nächste freie Name aus der Curated-List
(`Bot-Promptly`, `Bot-Cursor-Sr.`, `Bot-StackOverflow`, `Bot-Junior`, …).

Antwort: kein eigener Frame, aber `lobby_state` (Broadcast) reflektiert das
neue/entfernte Bot-Player-Row mit `isBot=true`. Errors: `NOT_HOST`,
`WRONG_PHASE`, `NAME_TAKEN`, `ROOM_FULL`, `TOO_MANY_BOTS` (maximal 9). Der Bot-Player ist aus Sicht aller
anderen Subsysteme (Movement, Voting, Body-Discovery, …) ein normaler Player -
nur `BotManager.tick` setzt sein `input_state` statt eines WS-Clients.

---

## 5. Server → Client

### `room_joined` (privat, an den Joiner)

```jsonc
{
  "type": "room_joined",
  "payload": {
    "roomCode": "ABCD",
    "playerId": "abc1234567890def",
    "rejoinToken": "Zk3v...", // geheim, bleibt für diesen Platz gleich
    "isHost": true,
    "botChatModel": false, // true: ein Sprachmodell liest den Meeting-Chat
    "map": {
      /* GameMap, siehe docs/maps.md */
    },
  },
}
```

`botChatModel` ist `true`, wenn der Server ein Sprachmodell für die Meeting-Sätze der Bots nutzt. Das Modell liest dann den Meeting-Chat. Der Client muss das anzeigen, am besten dauerhaft in der Lobby. Weil eine Solo-Runde die Lobby überspringt, zeigen es beide Clients auch im Meeting.

`rejoinToken` steht in keiner anderen Nachricht und geht nur an diesen Client. Er legt ihn neben der `playerId` ab, zeigt ihn nie an und schickt ihn nur mit `rejoin` zurück.

`map` ist die volle Spielkarte als JSON - Räume, Türen, Spawn-Punkte, Task-Anker, Sabotage-Panel-Positionen, Vents, War-Room-ID. Client cachet sie für die Dauer der Session. Dazu kommt `collision`: alle Rechtecke `[x1, y1, x2, y2]`, an denen der Server Figuren aufhält. Der 3D-Client bewegt die eigene Figur damit sofort selbst (`godot-3d/scripts/fx/own_motion.gd`) und gleicht sie mit `private_state.me` ab. Entscheidend bleibt der Server.

### `lobby_state` (broadcast)

```jsonc
{
  "type": "lobby_state",
  "payload": {
    "roomCode": "ABCD",
    "players": [
      {
        "id": "abc...",
        "name": "Host",
        "color": "#4ade80",
        "isHost": true,
        "preferredRole": null, // optional, Tier 3.5
        "isBot": false, // Tier 3.9.2 - true bei AI-NPCs
        "isConnected": true, // false: getrennt, der Platz bleibt 30 s frei
      },
    ],
    "availableMaps": [
      { "id": "default", "name": "Default Office" },
      { "id": "office_complex", "name": "Bigger Office" },
    ],
    "selectedMapId": "office_complex", // Vorgabe für neue Räume
    "map": {
      /* GameMap der aktuell selektierten Map; fehlt, wenn du sie schon hast */
    },
  },
}
```

Wird gesendet bei jeder Änderung: Join, Disconnect, `rejoin`, `select_map`, Rollenwunsch, Bots, `leave_room`, `return_to_lobby`, `abort_round`. Höchstens alle 0,2 s pro Raum, mehrere Änderungen kommen dann in einem Frame.

`map` ist mit Abstand der größte Teil. Der Schlüssel **fehlt ganz**, wenn der Client diese Map schon länger als 5 s hat. Clients behalten also die letzte Map aus `room_joined` oder `lobby_state`. Nach einem Map-Wechsel, `return_to_lobby` und `abort_round` ist sie wieder dabei.

### `private_role` (privat, einmal beim Spielstart)

```jsonc
{
  "type": "private_role",
  "payload": {
    "role": "vibe_coder",
    "team": "chaos_agents",
    "title": "Vibe Coder",
    "shortBlurb": "AI-Chaos • Code, CI, Vibe",
    "description": "Du bist der Vibe Coder. Du committest direkt auf main...",
    "availableSabotages": [
      "ci_cd_red",
      "flaky_tests",
      "merge_conflict_storm",
      "fake_customer_request",
      "prod_meltdown",
    ],
    "strengthCategories": [], // Task-Kategorien, siehe tasks[i].category
    "weakCategories": [],
    "abilityId": null, // z.B. "rollback", null ohne Fähigkeit
    "abilityLabel": "",
    "abilityHint": "",
    "maxCoffee": 100.0,
    "assignedTaskIds": ["review_pr", "..."], // drei persönliche Aufgaben
    "assignedTasks": [
      {
        "taskId": "review_pr",
        "title": "Pull Request reviewen",
        "room": "open_space",
        "category": "code",
        "isFake": true, // true bei Chaos-Agenten: Tarn-Aufgabe
      },
      // ... je Eintrag in assignedTaskIds
    ],
  },
}
```

`availableSabotages` ist leer für `release_team`. Client zeigt Sabotage-Buttons nur wenn nicht-leer. Welche Sabotagen ein Chaos-Agent hat, hängt von der Rolle ab: fünf je Chaos-Rolle.

### `private_state` (privat, an alle menschlichen Spieler, jeden Tick während PLAYING, MEETING und VERDICT)

```jsonc
{
  "type": "private_state",
  "payload": {
    "takedownCooldownRemaining": 18.4, // 0 für das Release-Team
    "coffeeEnergy": 71.5,
    "coffeeMax": 100.0,
    "abilityUsed": false,
    "visionRadius": 700.0, // px, 0 = unbegrenzt (Geister, Meeting)
    "inLava": false,
    "moveSpeed": 300.0, // px/s, mit dem der Server dich gerade bewegt, 0 = festgehalten
    "me": { "x": 1912.5, "y": 430.0, "seq": 12, "ticks": 4, "bits": 8 }, // Bestätigung der Eingaben, siehe unten
    "chaosMates": [], // Spieler-IDs der anderen Chaos-Agenten
  },
}
```

`me` sagt, wo der Server dich ungerundet hat und welche Eingabe dorthin geführt hat: `seq` ist die Nummer aus dem letzten `player_input`, `ticks` die Zahl der Ticks seitdem, `bits` die gehaltenen Tasten (1 hoch, 2 runter, 4 links, 8 rechts). Der 3D-Client rechnet von dort aus nur die Schritte nach, die der Server noch nicht kennt. `seq` in `player_input` ist optional, der 2D-Client schickt es nicht.

Jeder bekommt nur seinen eigenen Stand. `chaosMates` ist für das Release-Team immer `[]`, auch für Geister, und bei nur einem Chaos-Agenten ebenso. Ausgeschiedene Agenten bleiben in der Liste.

### `game_state` (broadcast, 20 Hz während PLAYING, MEETING und VERDICT)

Dieser Frame ist **per-Viewer personalisiert**. Geister sehen alles. Für Lebende gilt:

| Feld      | Was Lebende bekommen                                                                                        |
| --------- | ----------------------------------------------------------------------------------------------------------- |
| `players` | PLAYING: sich selbst und lebende Spieler in Sicht. LOBBY, MEETING, VERDICT, ENDED: alle Lebenden            |
| `bodies`  | nur Leichen in Sicht                                                                                        |
| `roster`  | immer alle Teilnehmer, `isAlive` ist der öffentlich bekannte Stand. Ein unentdeckter Toter steht auf `true` |
| `tasks`   | `status: "in_progress"` nur, wenn jemand Sichtbares dort arbeitet. `progress` nur der eigene                |

**Arbeit unentdeckter Geister.** Ein Terminal, das vor leerem Stuhl auf Cooldown geht, oder Fortschritt aus dem Nichts würde einen Mord beweisen. Solange ein Tod nicht öffentlich ist, bleiben erledigte Tasks dieses Geistes deshalb unsichtbar: kein Cooldown und keine Belohnung für andere, nur er selbst sieht den Task für 20 s als `cooldown`. Mit dem nächsten Meeting wird der Tod öffentlich und alles auf einmal gutgeschrieben. Danach arbeitet der Geist wie jeder andere.

Sicht heißt: innerhalb von `private_state.visionRadius` und keine Wand dazwischen (`app/game/vision.py`). Möbel verdecken nicht. Radien: Release 700 px, Chaos 780 px, Release bei `lightsOff` 220 px. Wer aus `players` verschwindet, ist außer Sicht, nicht tot oder weg: dafür ist `roster` da.

```jsonc
{
  "type": "game_state",
  "payload": {
    "tick": 1873, // laufende Nummer, 50 ms pro Tick. Zwei Frames können dieselbe tragen
    "phase": "playing", // oder "meeting", "verdict", "ended"
    "remainingSeconds": 542,
    "releaseProgress": 38,
    "pipelineStability": 80,
    "coffeeLevel": 100,
    "incidents": 12,
    "players": [
      {
        "id": "abc...",
        "name": "Host",
        "x": 250.5,
        "y": 100.0,
        "color": "#4ade80",
        "isHost": true,
        "isAlive": true,
        "isConnected": true,
        "isBot": false, // Tier 3.9.2 - true bei AI-NPCs
        "busy": false, // arbeitet am Terminal (Task, Reparatur oder gerade sabotiert)
        "emote": null, // oder eine Emote-Id
      },
    ],
    "roster": [
      {
        "id": "abc...",
        "name": "Host",
        "color": "#4ade80",
        "isBot": false,
        "isConnected": true,
        "isAlive": true,
      },
    ],
    "tasks": [
      {
        "id": "fix_unit_tests",
        "title": "Unit Tests fixen",
        "room": "open_space",
        "x": 200.0,
        "y": 200.0,
        "requiredSeconds": 5.0,
        "status": "available", // | "in_progress" | "cooldown"
        "progress": 0.0, // 0..1, nur sinnvoll wenn in_progress
        "cooldownRemaining": 0.0,
      },
    ],
    "sabotages": [
      {
        "id": "ci_cd_red",
        "title": "CI/CD Rot",
        "cooldownRemaining": 0.0,
        "active": false,
      },
    ],
    "sabotagePanels": [
      { "sabotageId": "lights_out", "x": 1200, "y": 800 },
      { "sabotageId": "comms_outage", "x": 4200, "y": 240 },
    ],
    "vents": [
      {
        "id": "vent_kitchen",
        "x": 600,
        "y": 1900,
        "connectedTo": ["vent_office", "vent_basement"],
      },
    ],
    "bodies": [
      { "id": "body_abc...", "x": 1300, "y": 940, "color": "#60a5fa", "victimName": "Carol" },
    ],
    "events": [
      { "seq": 1, "severity": "info", "message": "Release-Fenster offen." },
      { "seq": 2, "severity": "warn", "message": "Pipeline instabil." },
      { "seq": 3, "severity": "danger", "message": "Die Pipeline ist rot. Niemand weiß warum." },
    ],
    "lightsOff": false,
    "commsDown": false,
    "meltdown": null, // null außer während prod_meltdown - siehe unten
    "meeting": null, // null außer in Phase MEETING - siehe unten
    "finalSummary": null, // null außer in ENDED
  },
}
```

Felder im Detail:

- `lightsOff`: true während `lights_out` aktiv ist. Client rendert Vignette.
- `commsDown`: true während `comms_outage` aktiv ist. Client zeigt Disable-Hinweis auf Tasks/Sabotagen.
- `sabotagePanels`: Map-statische Liste der Repair-Panel-Positionen (mindestens eine pro reparierbarer Sabotage). Client nutzt sie für die UI-Hinweise „F nähe Panel".
- `vents`: Map-statische Liste, dieselbe in jedem Frame. Client zeichnet sie für alle, nur Chaos kann interagieren.
- `tasks[i].objectType` (Tier 2.7 rework): pro Task-Anchor, z.B. `ci_console`, `git_terminal`, `coffee_machine`, `monitoring_panel`, `meeting_screen`, `release_console`, `qa_terminal`, `legacy_terminal`. Sabotagen sind über `trigger_object_types` server-seitig an diese Typen gebunden - Chaos triggert eine Sabotage am SELBEN Anchor wie der zugehörige Release-Task → outsider sehen nicht, ob da gearbeitet oder sabotiert wird.
- `sabotages[i].triggerObjectTypes` (Tier 2.7 rework): Liste der erlaubten `objectType`-Werte. Leere Liste = Legacy „from-anywhere"-Pfad.
- `sabotages[i].triggerAnchors` (Tier 2.7 rework): konkrete Positionen `[{x,y}]` aller Anchors, an denen diese Sabotage triggerbar ist. Client berechnet daraus die per-Sabotage-Proximity für Button-Enable.
- `sabotages[i].objectHint` (Tier 2.7 rework): Objekt und Räume auf dieser Map, z.B. „CI-Konsole (Server Room)", den der Client unter dem Sabotage-Button zeigt, wenn der Spieler außer Reichweite ist.
- `tasks[i].room`: Id des Raums, in dem der Task auf dieser Map wirklich liegt. Dasselbe gilt für `assignedTasks` in `private_role`.
- `tasks[i].category` (Tier 3.5): `code` / `infra` / `legacy` / `scope` / `support`. Treibt Role-Speed-Modifier serverseitig.
- `meeting.context` (Tier 3.6): `{reporterName, body?: {victimName, x, y, room}, recentEvents: [{severity, message, seq}], alive: [{id, name}]}`. Snapshot zum Zeitpunkt der Meeting-Eröffnung - Hinweise, keine Beweise.
- `finalSummary` (Tier 3.7): None außerhalb von ENDED. Kommt mit dem ersten `game_state` in ENDED, egal wodurch die Runde endet. Ein `abort_round` führt ohne Endscreen in die Lobby, dann gibt es keine. In ENDED: `{winner, reason, releaseProgress, pipelineStability, incidents, sabotagesTriggered, repairsCompleted, kills, perPlayer: [{playerId, name, color, role, team, tasksCompleted, sabotagesTriggered, coffeeFinal, abilityUsed, alive}], awards: [{title, playerName, reason}], postmortem: "AI-styled markdown text"}`.
- `bodies`: nicht gemeldete Leichen. Jedes Meeting entfernt alle.
- `x`/`y` von `tasks`, `triggerAnchors`, `sabotagePanels`, `vents` und `meltdown.points`: der nächste begehbare Punkt am Objekt, nicht die Mitte des (blockierenden) Schreibtischs. Die Objekte selbst stehen in `room_joined.map`.
- `events`: kontinuierlich anwachsende Liste mit `seq`-Counter. Client trackt `lastSeq` und zeigt nur neue Einträge.
- `players[i].isConnected`: false während Reconnect-Grace (Spieler kann zurückkommen).

### Meltdown-Sub-Payload (während `prod_meltdown`)

```jsonc
"meltdown": {
  "remainingSeconds": 42,                       // bei 0 gewinnt Chaos
  "totalSeconds": 60,
  "points": [
    {
      "id": "analyze_logs",
      "x": 800, "y": 2360,
      "room": "server_room",                    // Raum-ID
      "roomTitle": "Server Room",
      "latched": true,
      "expiresIn": 8.4                          // Sekunden, 0 wenn nicht gehalten
    },
    { "id": "review_pr", "x": 4100, "y": 420, "room": "dev_area", "roomTitle": "Dev Area", "latched": false, "expiresIn": 0.0 }
  ],
  "floodedRooms": ["kitchen", "lounge"]         // Raum-IDs, alle 10 s einer mehr
}
```

Trocken bleiben War Room und die Räume der beiden Punkte. In der Lava (`private_state.inLava`): Tempo mal 0,55 und minus 8 Kaffee pro Sekunde. Ein gehaltener Punkt bleibt auch dann gehalten, wenn die Person stirbt, sonst würde er den Tod verraten.

### Meeting-Sub-Payload (während Phase `MEETING`)

```jsonc
"meeting": {
  "callerId": "abc...",
  "title": "Wer hat auf main gepusht?",
  "remainingSeconds": 47,
  "votesCount": { "abc...": 2, "": 1 },        // playerId -> count, "" = skip
  "alreadyVoted": ["abc...", "def...", ""]      // playerIds die schon abgestimmt haben (oder "" für Skip)
}
```

`votesCount` ist anonymisiert (zeigt nur Counts, nicht WER für WEN). `alreadyVoted` zeigt welche Spieler schon dran waren (für UI-Disable).

### `chat_message` (an alle Empfänger der Nachricht)

```jsonc
{
  "type": "chat_message",
  "payload": {
    "seq": 12, // pro Raum aufsteigend, Lücken sind normal
    "playerId": "abc...",
    "name": "Carol",
    "color": "#60a5fa",
    "text": "Ich war die ganze Zeit in der Küche.",
    "isGhost": false, // true = Geisterkanal
    "isBot": false,
  },
}
```

Nach einem `rejoin` kommt der Verlauf (bis 50 Nachrichten) mit denselben `seq` noch einmal, Clients deduplizieren darüber.

### `voting_result` (broadcast, einmal nach Meeting-Resolve)

Kommt direkt nach dem ersten `game_state` mit `phase=verdict`. Danach steht die Welt 5,5 s, siehe Abschnitt 3.

```jsonc
{
  "type": "voting_result",
  "payload": {
    "removedPlayerId": "abc...", // "" wenn niemand entfernt
    "removedPlayerName": "Carol", // "" wenn niemand entfernt
    "wasChaosAgent": true, // nur sinnvoll wenn removed
    "tie": false, // true bei Stimmengleichheit zwischen named targets
    "skipped": false, // true wenn Skip die Mehrheit gewann
    "lastWords": "…", // Tier 3.6.5 - AI-flavored Eliminations-Zitat (team-spezifischer Pool); "" bei skip/tie
  },
}
```

### `game_ended` (broadcast, einmal beim Phase-Wechsel zu ENDED)

```jsonc
{
  "type": "game_ended",
  "payload": {
    "winner": "release_team", // oder "chaos_agents"
    "reason": "Release deployed.",
    "players": [
      {
        "id": "abc...",
        "name": "Sven",
        "role": "developer", // ROLLE WIRD HIER ÖFFENTLICH
        "team": "release_team",
        "completedTasks": 5,
        "triggeredSabotages": 0,
        "isAlive": true,
      },
    ],
  },
}
```

Win-Conditions in Reihenfolge (First-To-Fire):

1. `pipeline_stability <= 0` → `chaos_agents`, `"Die Pipeline ist tot."`
2. `incidents >= 100` → `chaos_agents`, `"Zu viele Incidents. Niemand weiß mehr, was läuft."`
3. Alle Chaos-Spieler eliminiert → `release_team`, `"Alle Chaos-Agenten wurden enttarnt."`
4. Kein Chaos-Spieler mehr im Raum → `release_team`, `"Alle Chaos-Agenten haben das Büro verlassen."`
5. Kernschmelze abgelaufen → `chaos_agents`, `"Prod ist Lava."`
6. Lebende Chaos-Spieler >= lebende Release-Spieler → `chaos_agents`, `"Chaos hat die Mehrheit."`
7. `release_progress >= 100` → `release_team`, `"Release deployed."`
8. `remaining_seconds <= 0` → `chaos_agents`, `"Das Release-Fenster ist geschlossen."`

### `mini_game_started` (privat, an den Mini-Game-Spieler)

Folgt unmittelbar einem `task_hold_start` auf einer Task mit `mini_game`. Öffnet die Modal-UI auf dem Client.

```jsonc
{
  "type": "mini_game_started",
  "payload": {
    "taskId": "repair_deployment",
    "miniGameId": "cable_pairing",
    "title": "Server-Racks neu verkabeln",
    "view": {
      /* plugin-spezifisch, opaque für Framework */
    },
  },
}
```

`view` ist plugin-spezifisch (siehe `app/game/minigames/<id>.py::public_view`). Beispiele:

- `test_suite_repair`: `{ tests: [{id, label, order, status}], nextOrder, totalTests }`
- `cable_pairing`: `{ sources, destinations, connections, totalPairs }`
- `coffee_pour`: `{ elapsed, cycleSeconds, sweetMin, sweetMax, attempts, lastAttemptFill, complete }`

### `mini_game_state` (privat, an den Mini-Game-Spieler)

Echo nach jedem `mini_game_input`. Verkapselt das aktualisierte `view`.

```jsonc
{
  "type": "mini_game_state",
  "payload": {
    "taskId": "repair_deployment",
    "view": {
      /* plugin-spezifisch */
    },
  },
}
```

### `mini_game_completed` (privat, an den Mini-Game-Spieler)

Schließt die Session - Modal soll schließen.

```jsonc
{
  "type": "mini_game_completed",
  "payload": {
    "taskId": "repair_deployment",
    "success": true,
    "reason": "solved", // bei success=false: "cancelled" | "meeting_started" | "round_ended" | "disconnected" | "left" | "killed"
  },
}
```

### `error` (privat, an den Sender der ursprünglichen Message)

```jsonc
{
  "type": "error",
  "payload": { "code": "NOT_HOST", "message": "Nur der Host kann die Runde starten." },
}
```

`message` ist deutscher Klartext und darf direkt angezeigt werden (Ausnahme: `BAD_MESSAGE`, das ist Diagnose für Entwickler).

### HTTP-Endpunkte

- `GET /healthz` → `{"status": "ok", "rooms": 3, "runningRounds": 2, "tickMs": 4.1, "tickLagMs": 0.3, "acceptsRounds": true}`. `tickMs` ist die Rechenzeit pro Tick (Budget 50 ms), `tickLagMs` die mittlere Verspätung, beides über etwa zwei Sekunden gemittelt.
- `GET /api/rooms/new` → `{"roomCode": "ABCD"}`, ein freier Code für einen Einladungslink. Reserviert wird nichts, der Raum entsteht beim ersten Join.
- `GET /godot/` liefert den Godot-Web-Client, `?room=ABCD` bleibt erhalten. Liegt neben einer Datei eine `.br`- oder `.gz`-Variante, geht je nach `Accept-Encoding` diese raus. Ohne Build leitet der Pfad auf `/play` um.
- `PUT /api/maps/{id}` ist abgeschaltet (403), solange nicht `MCM_EDITOR_SAVE=1` gesetzt ist.

---

## 6. Vollständige Error-Code-Liste

| Code                       | Wo                                                                        | Bedeutung                                                                     |
| -------------------------- | ------------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| `BAD_MESSAGE`              | jeder Handler                                                             | Pydantic-Validation fehlgeschlagen - Payload entspricht nicht dem Schema      |
| `ROOM_FULL`                | join_room                                                                 | Mehr als 12 Spieler im Raum                                                   |
| `NAME_TAKEN`               | join_room                                                                 | Name in diesem Raum bereits vergeben                                          |
| `REJOIN_NOT_AVAILABLE`     | rejoin                                                                    | Raum oder Spieler-ID unbekannt, Token falsch oder fehlt, Grace-Period vorbei  |
| `NOT_HOST`                 | start_game, return_to_lobby, abort_round, select_map, add_bot, remove_bot | Aktion erfordert Host                                                         |
| `WRONG_PHASE`              | viele                                                                     | Aktion in falscher Phase versucht                                             |
| `NOT_ENOUGH_PLAYERS`       | start_game                                                                | Weniger als 4 Spieler ohne `demo`-Flag                                        |
| `UNKNOWN_MAP`              | select_map                                                                | Map-ID nicht im Registry                                                      |
| `UNKNOWN_TASK`             | task_hold_start                                                           | Task-ID nicht in Map                                                          |
| `TASK_ON_COOLDOWN`         | task_hold_start                                                           | Task aktuell im Cooldown                                                      |
| `TASK_TOO_FAR`             | task_hold_start                                                           | Spieler nicht innerhalb 70 px                                                 |
| `MINI_GAME_ALREADY_ACTIVE` | task_hold_start                                                           | Spieler hat bereits eine Mini-Game-Session offen                              |
| `UNKNOWN_MINI_GAME`        | task_hold_start                                                           | `mini_game`-Feld der Task verweist auf nicht-registrierte ID                  |
| `NO_ACTIVE_MINI_GAME`      | mini_game_input                                                           | Spieler hat keine Mini-Game-Session                                           |
| `UNKNOWN_ACTION`           | mini_game_input (plugin)                                                  | Plugin kennt diese Action nicht                                               |
| `INVALID_PARAMS`           | mini_game_input (plugin)                                                  | Plugin-Params fehlen/falsch                                                   |
| `UNKNOWN_TEST`/`_NODE`/... | mini_game_input (plugin)                                                  | plugin-spezifische ID-Fehler                                                  |
| `PLAYER_ELIMINATED`        | task_hold_start, trigger_sabotage, trigger_takedown, ...                  | Spieler ist `isAlive=false`                                                   |
| `UNKNOWN_PLAYER`           | trigger_sabotage, trigger_takedown, repair_sabotage, ...                  | Spieler-Session nicht gefunden                                                |
| `NOT_CHAOS_AGENT`          | trigger_sabotage, trigger_takedown, use_vent                              | Spieler ist nicht im Chaos-Team                                               |
| `UNKNOWN_SABOTAGE`         | trigger_sabotage, repair_sabotage                                         | Sabotage-ID unbekannt                                                         |
| `SABOTAGE_ON_COOLDOWN`     | trigger_sabotage                                                          | Sabotage aktuell im Cooldown                                                  |
| `SABOTAGE_NOT_ACTIVE`      | repair_sabotage                                                           | Hier ist gerade nichts kaputt                                                 |
| `NO_PANEL`                 | trigger_sabotage                                                          | Map ohne zwei erreichbare Hotfix-Punkte (nur kaputte Editor-Maps)             |
| `OUT_OF_RANGE`             | trigger_takedown, report_body                                             | Nicht in Reichweite, bei Take-Downs auch: Wand dazwischen oder unentdeckt tot |
| `COMMS_DOWN`               | trigger_sabotage                                                          | `comms_outage` blockt andere Sabotagen                                        |
| `NOT_NEAR_OBJECT`          | trigger_sabotage                                                          | Chaos nicht in 70 px Reichweite eines passenden Object-Anchors                |
| `NO_ABILITY`               | use_ability                                                               | Rolle hat keine aktive Fähigkeit                                              |
| `ABILITY_ALREADY_USED`     | use_ability                                                               | Tier 3.5: Ability ist 1×/Runde                                                |
| `NOTHING_TO_REPRODUCE`     | use_ability                                                               | QA: in dieser Runde wurde noch nichts sabotiert, Ability nicht verbraucht     |
| `NO_VENT_NEARBY`           | use_vent                                                                  | Spieler steht an keinem Vent                                                  |
| `UNKNOWN_TARGET`           | trigger_takedown                                                          | Spieler unbekannt oder nicht verbunden                                        |
| `UNKNOWN_VENT`             | use_vent                                                                  | Target-Vent unbekannt                                                         |
| `VENT_NOT_CONNECTED`       | use_vent                                                                  | Target-Vent nicht mit der Source verbunden                                    |
| `TARGET_ELIMINATED`        | trigger_takedown                                                          | Tod des Targets ist öffentlich bekannt                                        |
| `TOO_FAR`                  | repair_sabotage                                                           | Zu weit weg vom Panel oder Hotfix-Punkt                                       |
| `TAKEDOWN_ON_COOLDOWN`     | trigger_takedown                                                          | Take-Down-Cooldown noch aktiv                                                 |
| `UNKNOWN_BODY`             | report_body                                                               | Body-ID unbekannt                                                             |
| `NOT_IN_WAR_ROOM`          | call_emergency_meeting                                                    | Spieler nicht im War Room                                                     |
| `NO_MEETING_LEFT`          | call_emergency_meeting                                                    | Spieler hat sein einziges Meeting verbraucht                                  |
| `CANNOT_VOTE`              | cast_vote, skip_vote                                                      | Voter nicht lebend                                                            |
| `INVALID_TARGET`           | cast_vote, trigger_takedown                                               | Target unbekannt oder eliminiert; beim Take-Down man selbst oder Chaos        |
| `NO_COLORS`                | intern                                                                    | sollte nie passieren - Color-Palette < MAX_PLAYERS                            |
| `NO_ROLE`                  | intern                                                                    | `private_role_for` aufgerufen bevor Rollen verteilt waren                     |
| `MESSAGE_TOO_LARGE`        | jeder Frame                                                               | Über 8192 Zeichen oder kein Text-Frame                                        |
| `INTERNAL`                 | jeder Handler                                                             | Fehler im Server, die Verbindung bleibt bestehen                              |
| `INVALID_NAME`             | join_room                                                                 | Name leer nach dem Bereinigen                                                 |
| `INVALID_ROOM_CODE`        | join_room                                                                 | Nicht 1 bis 12 Zeichen aus A-Z und 0-9                                        |
| `ROUND_RUNNING`            | join_room                                                                 | Runde läuft, Beitritt erst danach                                             |
| `TOO_MANY_ROOMS`           | join_room                                                                 | 12 offene Räume von einer Adresse                                             |
| `TOO_MANY_CONNECTIONS`     | Verbindungsaufbau                                                         | 60 Verbindungen von einer Adresse, danach Close 4003                          |
| `PLAYER_OFFLINE`           | start_game                                                                | Jemand in der Lobby ist gerade getrennt                                       |
| `SERVER_BUSY`              | start_game                                                                | Zu viele laufende Runden                                                      |
| `SEAT_TAKEN_OVER`          | ohne Anfrage                                                              | Platz läuft in einer neuen Verbindung weiter, danach Close 4001               |
| `ROOM_CLOSED`              | ohne Anfrage                                                              | 30 Minuten ohne Aktion, danach Close 4002                                     |
| `IDLE`                     | ohne Anfrage                                                              | 10 Minuten in keinem Raum, danach Close 4004                                  |
| `SERVER_FULL`              | join_room                                                                 | 200 Räume gleichzeitig                                                        |
| `TOO_MANY_BOTS`            | add_bot                                                                   | Mehr als 9 Bots                                                               |
| `CHAT_NOT_ALLOWED`         | send_chat                                                                 | Lebende chatten nicht während PLAYING und VERDICT                             |
| `CHAT_RATE_LIMIT`          | send_chat                                                                 | Mehr als eine Nachricht pro Sekunde                                           |
| `UNKNOWN_EMOTE`            | send_emote                                                                | Emote-Id unbekannt                                                            |
| `MELTDOWN_ACTIVE`          | trigger_sabotage, call_emergency_meeting, use_ability                     | Kernschmelze läuft                                                            |
| `SABOTAGE_NOT_REPAIRABLE`  | repair_sabotage                                                           | Diese Sabotage hat nichts zu reparieren                                       |

---

## 7. Konstanten und Defaults

| Konstante                                            | Wert                                                   | Wo                                                     |
| ---------------------------------------------------- | ------------------------------------------------------ | ------------------------------------------------------ |
| Tick-Frequenz                                        | 20 Hz                                                  | `app/main.py:TICK_HZ`                                  |
| Default-Map                                          | `office_complex`, 6400 × 3800 px                       | `app/game/game_map.py:DEFAULT_MAP_ID`                  |
| Player-Speed normal                                  | 300 px/s                                               | `app/game/sabotages.py:NORMAL_SPEED`                   |
| Player-Speed slow (Coffee=0 oder Mandatory)          | herabgesetzt                                           | `app/game/sabotages.py`                                |
| Player-Kollisions-Radius                             | 20 px                                                  | `app/game/walls.py:PLAYER_COLLISION_RADIUS`            |
| Task-Interaction-Radius                              | 70 px                                                  | `app/game/tasks.py:TASK_INTERACTION_RADIUS`            |
| Sabotage-Panel-Interaction-Radius                    | 70 px                                                  | `app/game/tasks.py:SABOTAGE_PANEL_INTERACTION_RADIUS`  |
| Vent-Interaction-Radius                              | 70 px                                                  | `app/game/tasks.py:VENT_INTERACTION_RADIUS`            |
| Sabotage-Object-Interaction-Radius (Tier 2.7 rework) | 70 px                                                  | `app/game/tasks.py:SABOTAGE_OBJECT_INTERACTION_RADIUS` |
| Coffee-Energy Decay (Tier 3.5)                       | 100/240 pro s × Rolle-Modifier (voll bis leer 4 min)   | `app/game/balance.py:COFFEE_SECONDS_PER_CUP`           |
| Take-Down-Radius                                     | 64 px                                                  | `app/game/balance.py`                                  |
| Take-Down-Cooldown                                   | 25 s, mindestens 15 s zu Rundenstart und nach Meetings | `app/game/balance.py`                                  |
| Task-Respawn-Cooldown                                | 20 s                                                   | `app/game/balance.py:TASK_RESPAWN_COOLDOWN`            |
| Release-Fortschritt pro Task                         | Wert der Definition, ab 4 Release-Spielern weniger     | `app/game/controllers/tasks.py:release_gain`           |
| Round-Timer                                          | 900 s                                                  | `app/game/game_room.py:ROUND_SECONDS`                  |
| Meeting-Dauer                                        | 60 s                                                   | `app/game/balance.py`                                  |
| Sichtradius Release / Chaos / Release bei Licht-Aus  | 700 / 780 / 220 px                                     | `app/game/balance.py`                                  |
| Kernschmelze: Dauer / Cooldown / Startsperre         | 60 / 120 / 45 s                                        | `app/game/balance.py`                                  |
| Kernschmelze: Haltezeit / Radius / erste Flut, Takt  | 12 s / 60 px / 5, 10 s                                 | `app/game/balance.py`                                  |
| Emote-Dauer                                          | 2,5 s                                                  | `app/game/balance.py`                                  |
| MIN_PLAYERS_TO_START                                 | 4                                                      | `app/game/game_room.py`                                |
| Laufende Runden gleichzeitig                         | 25 (`MCM_MAX_RUNNING_ROUNDS`)                          | `app/main.py`                                          |
| MAX_ROOMS / MAX_BOTS_PER_ROOM                        | 200 / 9                                                | `app/main.py`                                          |
| Mandatory-Meeting-Slow                               | 5 s                                                    | `app/game/sabotages.py:MEETING_DURATION`               |
| Reconnect-Grace                                      | 30 s                                                   | `app/game/game_room.py:RECONNECT_GRACE_SECONDS`        |
| MAX_PLAYERS                                          | 12                                                     | `app/game/game_room.py:MAX_PLAYERS`                    |
| Multi-Chaos-Schwelle                                 | 7 Spieler → 2, 11 → 3 Chaos                            | `app/game/game_room.py` (Rollen-Verteilung)            |

---

## 8. Beispiel-Sequenzen

### 8.1 Volle Lobby-Phase, 3 Spieler und ein Bot

```text
Alice connects -> join_room("ABCD", "Alice")
                  <-- room_joined(roomCode=ABCD, playerId=A, rejoinToken=..., isHost=true, map=...)
                  <-- lobby_state(players=[Alice], availableMaps=[...], selectedMapId="office_complex")

Bob connects   -> join_room("ABCD", "Bob")
                  <-- room_joined(roomCode=ABCD, playerId=B, rejoinToken=..., isHost=false, map=...)
Alice + Bob    <-- lobby_state(players=[Alice, Bob], ...)

Alice (host)   -> select_map({ mapId: "datacenter" })
A+B            <-- lobby_state(players=[...], selectedMapId="datacenter", map={...})

Carol joins    -> join_room("ABCD", "Carol")
                  <-- room_joined(roomCode=ABCD, playerId=C, rejoinToken=..., isHost=false, map=<datacenter>)
A+B+C          <-- lobby_state(players=[Alice, Bob, Carol], ...)

Alice          -> add_bot({})
A+B+C          <-- lobby_state(players=[Alice, Bob, Carol, Bot-Promptly], ...)

Alice          -> start_game({})
                  <-- private_role to Alice (developer)
                  <-- private_role to Bob   (vibe_coder)
                  <-- private_role to Carol (developer)
A+B+C          <-- game_state(phase=playing, ...)
                  ... (jetzt 20 Hz game_state, plus private_state an jeden) ...
```

### 8.2 Sabotage + Repair-Panel

```text
Bob (chaos)   -> trigger_sabotage("lights_out")
                 -> server: sabotage active, lightsOff=true, cooldown 60s
all           <-- game_state(lightsOff=true, sabotages=[{lights_out, active=true, cd=60}, ...])

Carol läuft zum Server-Room, nahe Repair-Panel
              -> repair_sabotage({ sabotageId: "lights_out" })
                 -> server: lights_out cleared
all           <-- game_state(lightsOff=false, sabotages=[{lights_out, active=false, cd=60}, ...])
```

### 8.3 Mini-Game (Tier 3)

```text
Carol nahe `repair_deployment`
              -> task_hold_start({ taskId: "repair_deployment" })
                 -> server: opens cable_pairing session
Carol         <-- mini_game_started({ taskId, miniGameId="cable_pairing", view={...4 sources, 4 dests, no connections...} })
all           <-- game_state(tasks=[{repair_deployment, status=in_progress}, ...])

Carol         -> mini_game_input({ action: "connect", params: { sourceId: "s0", destinationId: "d2" } })
Carol         <-- mini_game_state({ taskId, view={...connections={s0:d2}...} })
              ... drei weitere correct connects ...
Carol         <-- mini_game_completed({ taskId, success=true, reason="solved" })
                 -> server: pipeline_stability += 15, task auf cooldown
all           <-- game_state(pipelineStability=95, tasks=[{repair_deployment, status=cooldown, cd=20}, ...])
```

### 8.4 Take-Down → Body → Report → Voting

```text
Bob (chaos) sieht Alice allein im Server-Room
              -> trigger_takedown({ targetPlayerId: A })
                 -> server: Alice.isAlive=false, body created, takedown cooldown 25s
Bob           <-- private_state({ takedownCooldownRemaining: 25.0 })
in Sicht      <-- game_state(players=[Bob, ...] ohne Alice, bodies=[{id, x, y, color, victimName="Alice"}], roster: Alice isAlive=true)
alle anderen  <-- game_state unverändert (bodies=[], roster: Alice isAlive=true)
Alice (ghost) <-- game_state(alle Spieler, alle Leichen, roster: Alice isAlive=false)

Carol stolpert über Body
              -> report_body({ bodyId: "body_..." })
                 -> server: phase=MEETING, alle in den War Room, Leichen weg, Tode öffentlich
all           <-- game_state(phase=meeting, meeting={...60s, votesCount={}, alreadyVoted=[]}, bodies=[])

Carol         -> cast_vote({ targetPlayerId: B })
all           <-- game_state(meeting.votesCount={B:1}, alreadyVoted=[Carol])

Bob           -> skip_vote({})
all           <-- game_state(meeting.votesCount={B:1, "":1}, alreadyVoted=[Carol, Bob])

(Timer abgelaufen ODER alle verbundenen Lebenden haben abgestimmt) -> server resolves
all           <-- game_state(phase=verdict, meeting=null, players=[...], roster: Bob isAlive=false)
all           <-- voting_result({ removedPlayerId: B, removedPlayerName: "Bob", wasChaosAgent: true, tie: false, skipped: false })
              -> 5,5 s Pause, in denen alles steht
              -> server checks: alle Chaos eliminiert -> release_team gewinnt
                 (sonst: game_state(phase=playing, ...))
all           <-- game_state(phase=ended, finalSummary={...}, ...)
all           <-- game_ended({ winner: "release_team", reason: "Alle Chaos-Agenten wurden enttarnt.", players: [...mit Rollen...] })
```

### 8.5 Kernschmelze

```text
Bob (chaos) am Monitoring-Panel
              -> trigger_sabotage({ sabotageId: "prod_meltdown" })
all           <-- game_state(meltdown={remainingSeconds=60, points=[A, B], floodedRooms=[]})
Carol an A    -> repair_sabotage({ sabotageId: "prod_meltdown" })
all           <-- game_state(meltdown={points=[{A, latched=true, expiresIn=12.0}, {B, latched=false}], ...})
              ... nach 10 s: floodedRooms=["kitchen"] ...
Dave an B     -> repair_sabotage({ sabotageId: "prod_meltdown" })   (solange A noch gehalten ist)
all           <-- game_state(meltdown=null)
```

---

## 9. Versions-Politik

Aktuell **kein** Versions-Header in den Messages. Wenn das Protokoll breaking-changes bekommt:

1. Ein neues `protocol_version`-Feld in `room_joined` einführen
2. Server unterstützt die letzten N Versionen via Branching
3. Old clients sehen `error{code: "PROTOCOL_VERSION_MISMATCH"}`

Bis dahin: Server und Client müssen vom gleichen Commit gebaut werden. Browser-Client bezieht JS direkt vom Server (`/static/main.js`), also synchron. Der Godot-Web-Export liegt im selben Image.

---

## 10. Godot-Implementierungs-Hinweis

GDScript-Beispiel, das die wichtigsten Frame-Typen abdeckt (inkl. Mini-Game und Reconnect):

```gdscript
extends Node
const WS_URL = "wss://prod-is-lava.dev/ws"

var _socket = WebSocketPeer.new()
var _player_id: String = ""
var _rejoin_token: String = ""
var _room_code: String = ""
var _map: Dictionary = {}

func _ready():
    _socket.connect_to_url(WS_URL)

func _process(_dt):
    _socket.poll()
    var state = _socket.get_ready_state()
    if state == WebSocketPeer.STATE_OPEN:
        while _socket.get_available_packet_count() > 0:
            var pkt = _socket.get_packet().get_string_from_utf8()
            var msg = JSON.parse_string(pkt)
            _handle_message(msg)

func _handle_message(msg):
    match msg.type:
        "room_joined":
            _player_id = msg.payload.playerId
            _rejoin_token = msg.payload.rejoinToken
            _room_code = msg.payload.roomCode
            _map = msg.payload.map
        "lobby_state":
            # update lobby UI, map dropdown, player list
            pass
        "private_role":
            # store role, show available sabotages if chaos
            pass
        "private_state":
            # own coffee, vision radius, take-down cooldown, chaosMates
            pass
        "game_state":
            # update tilemap (only on map change), players, tasks,
            # sabotages, vents, sabotagePanels, bodies, events,
            # lightsOff vignette, commsDown UI
            pass
        "mini_game_started":
            _open_mini_game(msg.payload)
        "mini_game_state":
            _update_mini_game(msg.payload)
        "mini_game_completed":
            _close_mini_game(msg.payload)
        "chat_message":
            _add_chat_line(msg.payload)
        "voting_result":
            # show toast 5s
            pass
        "game_ended":
            # show endscreen with revealed roles
            pass
        "error":
            push_warning("server error: %s" % msg.payload.code)

func send(type: String, payload: Dictionary = {}):
    var frame = JSON.stringify({"type": type, "payload": payload})
    _socket.send_text(frame)

func join_room(code: String, name: String):
    send("join_room", {"roomCode": code, "playerName": name})

func rejoin():
    # call after a transient disconnect; server holds the slot 30s
    send("rejoin", {
        "roomCode": _room_code, "playerId": _player_id, "rejoinToken": _rejoin_token,
    })

func send_input(up: bool, down: bool, left: bool, right: bool):
    send("player_input", {"up": up, "down": down, "left": left, "right": right})

func _open_mini_game(payload):
    # payload.miniGameId picks the renderer; payload.view is plugin-specific
    pass
```

Der Godot-Client unter `godot-3d/` ist der Hauptclient, der Browser-Client (`static/`) die leichte Variante. Beide sprechen dasselbe Protokoll gegen denselben Server.
