# Merge Conflict Mayhem: Game Overview

Eine kompakte, vollständige Beschreibung des Spiels, gedacht zum Teilen mit
Leuten, die noch keine Runde gespielt haben. Stand: **2026-12-26**, beide
Clients (Browser-2D + Godot-3D) sind feature-vollständig.

**Adresse:** https://prod-is-lava.dev
**Repo:** https://github.com/rausch-tech/merge-commit-mayhem

![Godot-3D-Client: Office-Complex während der Kernschmelze](../static/images/godot/aerial-office-complex.png)

---

## Was ist das?

Ein **Social-Deduction-Multiplayer-Spiel für Tech-Teams**, gedacht für 4–12
Leute in einer ~10-Minuten-Runde (Mittagspausen-Format). Mechanisch ein
Among-Us-Klon, aber:

- statt Raumstation: ein **Software-Büro mitten im Release**
- statt Crewmates und Imposter: ein **Release-Team** und **Chaos-Agenten**
- statt „Schalter umlegen" Tasks wie **„Pull Request reviewen"**, **„CI/CD
  reparieren"**, **„Logs analysieren"**, **„Kaffee auffüllen"**
- statt „Lichter aus" Sabotagen wie **„PagerDuty-Storm"**, **„Slack-Down"**,
  **„Mandatory Meeting"**, **„Merge Conflict Storm"**

Die Spannungsquelle ist dieselbe wie bei Among Us: **du weißt nicht, wer auf
deiner Seite ist**. Das Release-Team will die Pipeline grün halten und das
Release rausschießen. Die Chaos-Agenten arbeiten heimlich dagegen - sie können
Sabotagen triggern, Mitspieler still „takedownen" (hier: **„Force-Reboot"**)
und durch Server-Tunnel ventilieren.

Das Spielziel ist **nicht** Tech-Wissen, sondern **soziales Lesen** - wer war
wo, wer behauptet was, wer hat eine plausible Story. Die DevOps-Thematik
liefert die Witze und den diegetischen Vorwand dafür, dass man „mal eben in
den Server-Raum musste".

Wir sind eine KI-Firma, deshalb ist **AI durchgehend Teil der Erfahrung**:
Vibe Coder als Chaos-Rolle, AI-flavored Last-Words, AI-Postmortem im
Endscreen und KI-Mitspieler (Bots), die arbeiten, lügen, morden, im Meeting
mitreden und abstimmen. Damit funktioniert auch eine Runde ganz allein.

---

## Wie läuft eine Runde ab?

1. **Lobby**: Alle joinen mit einem 4-stelligen Raumcode, der Host startet.
   Server verteilt geheim Rollen: die Mehrheit ist Release-Team, 1 Chaos bei
   ≤6 Spielern, 2 Chaos ab 7, 3 ab 11. Host kann **AI-NPCs** in die Lobby
   einladen (Bot-Promptly, Bot-Cursor-Sr., …), bis zu neun Stück. Bots zählen
   für die Mindestzahl von 4 mit und können jede Rolle bekommen, auch Chaos.
2. **Role-Intro**: Jeder bekommt ein Modal mit seiner Rolle, Stärken/Schwächen,
   aktiver Fähigkeit und drei persönlichen Aufgaben. Release-Team sieht echte
   Tasks, Chaos sieht plausible Tarn-Aufgaben.
3. **Spiel läuft** (15 Minuten Default): Jeder bewegt sich frei durch die
   Map und sieht andere nur **in seinem Sichtfeld** (siehe unten), nie ihre
   Rolle.
4. **Release-Team** erledigt persönliche Tasks (PRs reviewen, Tests fixen,
   Logs analysieren, Kaffee holen, …) - jede erfüllte Task pusht den
   **Release-Progress-Balken** Richtung 100 %. Jede Task hat ein eigenes
   **Mini-Game** (alle 8 Tasks haben Mechanik-Plugins, siehe unten).
5. **Chaos-Agenten** triggern Sabotagen - aber nur **am passenden
   Themen-Objekt**: ci_cd_red am CI-Terminal, merge_conflict_storm am
   Git-Terminal, coffee_outage an der Kaffeemaschine usw. Same Anchor wie
   Release-Tasks → Beobachter sehen nicht, ob da gearbeitet oder sabotiert wird.
6. **Wenn ein toter Spieler entdeckt wird** (Body-Discovery), kann jeder
   Lebende den Body reporten → das triggert ein **Emergency Meeting**: alle
   stoppen, Meeting-Screen zeigt Reporter, Body-Ort und letzte Events
   (Hinweise, keine Beweise), 60 s diskutieren + abstimmen.
7. **Win-Conditions** (in Reihenfolge first-to-fire):
   - Pipeline kollabiert (`pipelineStability ≤ 0`) → **Chaos gewinnt**
   - Incidents erreichen 100 → **Chaos gewinnt**
   - Alle Chaos-Agenten ausgevoted oder ausgestiegen → **Release-Team gewinnt**
   - „Prod ist Lava“ läuft ab, ohne dass beide Hotfixes stehen → **Chaos gewinnt**
   - Genauso viele Chaos-Agenten wie andere am Leben → **Chaos gewinnt**
   - Release-Progress erreicht 100 % → **Release-Team gewinnt**
   - 15 Minuten Timer abgelaufen → **Chaos gewinnt**
8. **Endscreen** mit Rollen-Reveal, Per-Player-Stats, Awards (Pipeline
   Whisperer, Vibe of the Round, Held der Kaffeemaschine, …), einem
   AI-styled Postmortem-Text und einem **„Last-Words"-Zitat** des
   eliminierten Spielers (team-spezifischer Pool).

---

## Rollen + Teams

### Release-Team (5 Rollen)

Jede Rolle hat **Stärken** (× 1.35 Task-Speed in passenden Kategorien),
**Schwächen** (× 0.75), ein **Coffee-Profil** und meist eine **aktive
Fähigkeit** (1× pro Runde).

| Rolle                  | Stärken             | Coffee-Profil        | Fähigkeit                                                         |
| ---------------------- | ------------------- | -------------------- | ----------------------------------------------------------------- |
| **Developer**          | Code (PRs, Tests)   | normal               | keine                                                             |
| **DevOps Engineer**    | Infra, CI/CD        | hohe Abhängigkeit    | **Rollback** - +18 Pipeline-Stability                             |
| **QA Lead**            | Tests, Legacy, Logs | stabil (sip slow)    | **Reproduce Bug** - Raum und Zeit der letzten Sabotage            |
| **Scrum Master**       | Scope, Process      | leicht reduziert     | **Standup** - ruft zusätzliches Meeting (auch außerhalb War Room) |
| **Caffeine Collector** | Support (Kaffee)    | sehr stabil, max 130 | **Coffee Run** - bufft alle Nachbarn mit +35 Coffee               |

**Reproduce Bug** sagt allen, in welchem Raum die letzte Sabotage ausgelöst wurde
und wie lange das her ist. Wer es war, sagt es nicht. Das ist ein Prüfstein für
Alibis. Ohne Sabotage bleibt die Fähigkeit erhalten.

Singleton-Cap: DevOps, QA, Scrum Master und Caffeine Collector gibt's max. 1×
pro Runde. Wunschrolle in der Lobby wählbar - Server respektiert best-effort.
Wer keinen Wunsch hat, zieht zufällig eine der freien Rollen; Developer füllt
auf, wenn alle vergeben sind.

### Chaos-Agenten (3 Varianten)

Unterscheiden sich in den verfügbaren Sabotagen - alle drei sehen für
Außenstehende identisch aus.

| Rolle                | Theme         | Verfügbare Sabotagen                                                                         |
| -------------------- | ------------- | -------------------------------------------------------------------------------------------- |
| **Vibe Coder**       | AI/Code-Chaos | ci_cd_red, flaky_tests, merge_conflict_storm, fake_customer_request, prod_meltdown           |
| **Rogue Consultant** | Process/Scope | mandatory_meeting, fake_customer_request, coffee_outage, merge_conflict_storm, prod_meltdown |
| **Shadow Admin**     | Infra-Outages | lights_out, comms_outage, ci_cd_red, mandatory_meeting, prod_meltdown                        |

Ab sieben Spielern gibt es mehrere Agenten. Sie **kennen einander**, und nur sie
sehen das (`private_state.chaosMates`).

Chaos-Wunsch in der Lobby wird silently ignoriert - Verteilung bleibt random
(Geheimhaltung).

### Spectator-Mode

Eliminierte Spieler werden zu Geistern. Sie können weiter Tasks erledigen
(helfen dem Release-Team auch nach Tod), sehen andere Geister, bewegen sich
frei, können aber nicht mehr abstimmen oder reporten. Lebende sehen sie nicht
und lesen auch ihren Geister-Chat nicht.

Solange niemand vom Tod weiß, bleibt auch die Arbeit eines Geistes unsichtbar:
Der Task geht für andere nicht auf Cooldown, und der Fortschritt wird erst beim
nächsten Meeting gutgeschrieben. Sonst würde ein Terminal, das sich von allein
erledigt, den Mord verraten.

---

## Sicht

Niemand sieht die ganze Map. Der Server schickt jedem nur, was in Sichtweite
ist und nicht hinter einer Wand liegt (Möbel verdecken nichts):

| Wer                              | Sichtweite |
| -------------------------------- | ---------- |
| Release-Team                     | 700 px     |
| Chaos-Agenten                    | 780 px     |
| Release-Team bei PagerDuty-Storm | 220 px     |
| Geister, und alle in Meetings    | unbegrenzt |

Das gilt für Spieler und Leichen. Wer stirbt, ohne gesehen zu werden, bleibt für
alle anderen „am Leben“, bis jemand die Leiche findet oder ein Meeting beginnt.
Zum Laufen: normales Tempo sind 300 px pro Sekunde.

---

## Persönliche Tasks (statt geteiltem Pool)

Jeder Spieler bekommt zu Rundenbeginn **3 persönliche Aufgaben**:

- **Release-Team**: 2 Tasks aus den Stärke-Kategorien der Rolle + 1 freie. Im
  HUD mit ★ markiert. Andere Tasks dürfen auch erledigt werden, aber langsamer.
- **Chaos-Agenten**: 3 Fake-Tasks passend zur Tarn-Persona. Wer Vibe Coder ist,
  kriegt Code-Tasks als Tarnung - Beobachter sehen denselben Busy-State wie
  bei echter Arbeit.

**Warum das wichtig ist:** Persönliche Tasks erzeugen automatisch:

- bessere **Alibis** („Ich war im Server Room, weil ich Deployment fixen
  musste")
- stärkere **Verdächtigungen** („Warum war der Scrum Master beim CI-Terminal?
  Das ist nicht seine Aufgabe")
- mehr **Diskussionsstoff** in Meetings

---

## Mini-Games

**Alle 8 Tasks haben Mini-Games.** Jeweils kleines Modal-Spiel mit klarem
Mechanik-Pattern, server-authoritativ implementiert (Plugin-Framework,
Server ist Master, Client mirror'd):

| Task                  | Mini-Game-Mechanik                                               |
| --------------------- | ---------------------------------------------------------------- |
| `fix_unit_tests`      | **Test-Suite-Repair** - sequencing                               |
| `analyze_logs`        | **Log-Filter** - filter-by-criterion                             |
| `repair_deployment`   | **Cable-Pairing** - pairing                                      |
| `refill_coffee`       | **Coffee-Pour** - timing                                         |
| `reduce_scope`        | **Sprint-Trim** - subset-by-constraint                           |
| `review_pr`           | **Diff-Review** - multi-select-by-criterion (Spot-the-Bug)       |
| `calm_legacy_service` | **Stability-Balance** - alle drei Metriken im grünen Band halten |
| `write_release_notes` | **Release-Notes** - click-to-cycle-sort                          |

![Godot-3D-Client - Sprint-Trim Mini-Game („Scope reduzieren")](../static/images/godot/minigame-sprint-trim.png)

Bots **überspringen** Mini-Games: Sie stehen etwa so lange am Task, wie ein
Mensch dafür braucht, und bekommen dann dieselbe Belohnung. Von außen sieht das
aus wie jede andere Arbeit. Chaos-Bots stehen genauso da, nur kommt nichts dabei
heraus.

### Was ein Task wert ist

Nach dem Erledigen ist ein Task **20 Sekunden** zu, dann kann ihn wieder jemand
machen. Der Release-Fortschritt pro Task hängt von der Größe des Release-Teams
ab: Bis drei Leute gibt es den vollen Wert, in größeren Runden pro Task weniger,
weil mehr Hände auch mehr Tasks schaffen. Tote zählen dabei weiter mit, sonst
würde der Fortschritt einen unentdeckten Mord verraten. Auf Maps mit wenigen
Tasks sinkt der Wert langsamer. Alle Zahlen stehen in `app/game/balance.py`.

---

## Coffee-Energy als Ressource

Jeder Spieler hat **eigene Coffee-Energy** (0..max). Eine volle Tasse
hält etwa **vier Minuten** (× Rolle-Modifier: DevOps gut zweieinhalb, QA fast
sieben).

- **≥ 80 Coffee** → Task-Bonus
- **15..79 Coffee** → normal
- **< 15 Coffee** → Speed-Penalty + Movement-Slowdown

Refill-Optionen:

- **`refill_coffee`-Task** in der Kitchen → eigene Energy auf max + +15 für
  Nachbarn in 180 px (kleiner Splash, wenn man zusammen am Tisch steht)
- **Coffee Run** (Caffeine-Collector-Ability) → +35 Coffee an alle in 220 px
- **`coffee_outage`-Sabotage** → setzt globalen Team-Coffee auf 0, begrenzt
  alle Spieler auf 40 % ihrer Max-Energy

Der Caffeine Collector ist die einzige Rolle, die über 100 Coffee speichern
kann (max 130).

---

## Sabotagen: an Themen-Objekte gebunden

Neun Sabotagen, jede mit Cooldown und einem **Object-Type-Anchor** auf der
Map. Chaos kann eine Sabotage **nur** triggern, wenn er innerhalb 70 px eines
passenden Anchors steht - und der Anchor ist **derselbe** wie für die
zugehörige Release-Task.

| Sabotage              | Effekt                                    | Object-Type                        | Trigger-Ort (Map `default`)          |
| --------------------- | ----------------------------------------- | ---------------------------------- | ------------------------------------ |
| CI/CD Rot             | Pipeline -20                              | `ci_console`                       | Server Room (an `repair_deployment`) |
| Flaky Tests           | Incidents +30                             | `qa_terminal`                      | Open Space (an `fix_unit_tests`)     |
| Merge Conflict Storm  | Pipeline -10, Incidents +25               | `git_terminal`                     | Open Space (an `review_pr`)          |
| Coffee Outage         | Team-Coffee = 0; alle auf 40 % Max-Energy | `coffee_machine`                   | Kitchen (an `refill_coffee`)         |
| Mandatory Meeting     | 5 s alle langsam                          | `meeting_screen`                   | Meeting Room (an `reduce_scope`)     |
| Fake Customer Request | Release -15                               | `release_console`/`meeting_screen` | Meeting Room                         |
| PagerDuty-Storm       | Sicht des Release-Teams nur noch 220 px   | `monitoring_panel`                 | Server Room (an `analyze_logs`)      |
| Slack-Down            | Tasks + andere Sabotagen blockiert        | `monitoring_panel`/`ci_console`    | Server Room                          |
| Prod ist Lava         | Kernschmelze, siehe unten                 | `ci_console`/`monitoring_panel`    | Server Room                          |

**Why same anchor:** Wenn der Trigger-Spot ein eigenes „Sabotage-Terminal"
wäre, wäre jeder, der dort steht, sofort verdächtig. Same Anchor → Beobachter
sehen „X arbeitet am CI-Terminal" und müssen raten, ob das eine Repair, eine
echte Task oder eine Sabotage ist.

PagerDuty-Storm und Slack-Down haben zusätzlich **Repair-Panels** (70-px-
Reichweite), an denen jeder Lebende sie reparieren kann.

### Prod ist Lava

Die große Sabotage, für alle drei Chaos-Rollen. In den ersten 45 Sekunden einer
Runde gesperrt, danach alle 120 Sekunden möglich.

- **60 Sekunden** Countdown. Läuft er ab, hat Chaos gewonnen.
- Zwei **Hotfix-Punkte**, die auf der Map möglichst weit auseinanderliegen. Wer
  an einem den Hotfix macht, hält ihn 12 Sekunden lang. Beide müssen
  gleichzeitig stehen, und zwar von **zwei verschiedenen Leuten**. Leben
  höchstens noch drei, darf es dieselbe Person sein.
- Nach 5 Sekunden läuft der erste Raum mit Lava voll, dann alle 10 Sekunden einer. Darin geht es nur mit
  55 % Tempo voran, und der Kaffee verdampft. War Room und die Räume der
  Hotfix-Punkte bleiben trocken.
- Bots brauchen ein paar Sekunden, bis sie loslaufen. Ist noch ein Mensch am
  Leben, kümmern sie sich nur um einen der beiden Punkte. Erst 36 Sekunden vor
  Schluss übernehmen sie auch den zweiten.
- Ein Notfall-Meeting gibt es währenddessen nicht. Ein Leichenfund beendet die
  Kernschmelze.

---

## Vents (Chaos-only)

Vorab definierte Tunnel-Punkte auf der Map. Chaos-Agent steht in 70-px-Nähe
→ drückt **V** → cycelt durch die verbundenen Ziel-Vents → wird sofort
dorthin teleportiert. Andere sehen die Vents als Map-Architektur, können sie
aber nicht nutzen.

3 Vents auf `default-office`, vernetzt zwischen Open Space, Server Room und
Legacy Basement. Strategischer Wert: schnell zum Tatort, weg vom Body, oder
hinter eine plausible Alibi-Position.

---

## Take-Down + Body-Discovery

**Take-Down (Chaos):** Chaos in 64-px-Nähe eines lebenden Mitspielers →
Button **„Force-Reboot"** → Target wird `isAlive=false`, ein Body bleibt
liegen, Cooldown 25 s. Zum Rundenstart und nach jedem Meeting sind es mindestens
15 s. Durch Wände geht es nicht. Server validiert alles authoritativ.

**Body-Discovery + Report:** Sobald ein Body von einem **lebenden** Spieler
entdeckt wird (60 px Reichweite), kann er ihn reporten → Meeting wird
ausgelöst. Wenn niemand reportet, bleibt der Body liegen - taktisch
interessant für Chaos.

---

## Meetings + Voting

Im Meeting (60 s) stehen alle Lebenden im Kreis im War Room, alle Leichen
verschwinden, und wer tot ist, wird öffentlich. Diskutiert wird im **Chat** oder
nebenher per Voice. Der Meeting-Screen zeigt:

- **Reporter** (wer hat den Body gefunden, oder wer hat das Emergency
  ausgerufen)
- **Body-Ort** (z. B. „Body von Anna im Server Room")
- **Letzte 6 Events** (Sabotagen, Repairs, Reports - als Diskussionsfutter,
  nicht als Beweis)
- **Voting-Liste** der Lebenden

Jeder Lebende kann **eine** Stimme abgeben (für einen Spieler oder Skip).
Re-Vote überschreibt. Nach 60 s oder wenn alle Verbundenen voted haben → höchste Anzahl
wird eliminiert (Skip oder Tie → niemand). Geister dürfen nicht voten.

Zusätzlich kann jeder Spieler **einmal pro Runde** ein Emergency-Meeting aus
dem War-Room rufen, auch ohne Body. Der Scrum Master kann zusätzlich via
Standup-Ability ein Meeting auch außerhalb des War-Rooms triggern.

---

## Endscreen + AI-Postmortem

Nach Spielende werden Rollen aufgedeckt und das Server-Side `final_summary`
zeigt:

- **Per-Player-Stats**: Tasks erledigt, Sabotagen ausgelöst, Coffee am Ende,
  Ability genutzt, lebt/tot
- **Awards** (kuratiert aus den Stats):
  - Pipeline Whisperer - meiste Tasks
  - Vibe of the Round - meiste Sabotagen
  - Held der Kaffeemaschine - höchste End-Coffee-Energy
  - Most Suspicious Innocent - Release-Spieler, der ausgevoted wurde
- **Last-Words-Zitat** unter dem Verdict-Toast - team-spezifischer
  Flavor-Pool, gibt dem eliminierten Spieler einen letzten Satz
- **AI-Postmortem** - mehrzeiliger LLM-styled Text, generiert aus dem
  Round-Summary. Liest sich wie _„Generated by Claude (vibes-only mode). Das
  Release-Team hat es über die Linie gebracht. Knapp, mit viel Kaffee und
  weniger Würde als erhofft."_

Das ist der Moment, in dem Leute lachen und „noch eine Runde" sagen.

---

## AI-NPCs (Bots)

Der Host kann bis zu neun **AI-NPCs** in die Lobby einladen. Sie bekommen Rollen
wie alle anderen, auch Chaos. Allein gegen fünf Bots ist eine vollwertige Runde.

**Bots schummeln nicht.** Ein Bot weiß nur, was ein Mensch an seiner Stelle auf
dem Bildschirm hätte: wen er selbst sieht, was öffentlich ist, was im Chat steht.
Er kennt keine fremden Rollen (nur Chaos-Agenten kennen einander), spürt keine
unentdeckten Leichen und behandelt Menschen und Bots gleich.
`tests/test_bots_knowledge.py` prüft das: Zwei gleiche Runden, in einer ändert
sich etwas Unsichtbares, und der Bot muss sich exakt gleich verhalten.

**Release-Bots** arbeiten Tasks ab, machen Kaffeepausen, reparieren Licht und
Slack, teilen sich bei „Prod ist Lava“ auf und melden Leichen in Sicht. Nebenbei
führen sie Buch. Verdächtig macht sich zum Beispiel, wer:

- neben einer Leiche steht oder kurz vorher in dem Raum war
- zuletzt mit dem Opfer gesehen wurde
- an der Konsole stand, als genau diese Sabotage losging
- lange an einem Task sitzt, der danach immer noch offen ist
- im Meeting einen anderen Ort nennt, als der Bot gesehen hat

Wer beim Take-Down oder im Vent gesehen wird, ist für diesen Bot überführt, und
er läuft zum War Room und ruft ein Meeting aus. Alles andere verblasst nach ein
paar Minuten. Bots übersehen auch Dinge und verwechseln gelegentlich Leute.

**Chaos-Bots** täuschen Arbeit vor, warten, bis jemand allein ist, prüfen, ob
gerade jemand zusehen könnte, und verschwinden danach, gern durch einen Vent.
Manchmal melden sie die Leiche selbst. Sie sabotieren am passenden Objekt und
lügen im Meeting. Weil sie sich dabei verschätzen können, sind sie zu erwischen.

**Im Meeting** sagt jeder Bot höchstens zwei Sätze: ein Alibi, eine Beobachtung
mit Raum und Zeit, einen Verdacht oder eine Antwort. Sie lesen den Chat mit. Wer
„Bot-Linter ist verdächtig“ schreibt, verschiebt den Verdacht ein wenig, wer
„Bot-Linter, wo warst du?“ fragt, bekommt eine Antwort. Ohne guten Grund
enthalten sie sich.

**LLM ist optional.** Mit Anthropic Claude Haiku oder einem lokalen
OpenAI-kompatiblen Modell (z. B. Ollama) schlägt das LLM Release-Bots alle 5 s
den nächsten Task vor. Alles andere entscheiden sie immer selbst. Der Call läuft
im Thread-Pool und hält den Tick nie auf.

**Die Meeting-Sätze** sind Vorlagen. Ist ein Sprachmodell dafür eingerichtet
(`BOT_CHAT_*`, siehe [`DEV.md`](DEV.md)), formuliert es sie um: Jeder Bot bekommt
eine eigene Art zu schreiben und geht auf das ein, was gerade im Chat steht. Wann
ein Bot spricht, was er behauptet und wen er wählt, entscheidet weiter die
Spiellogik. Behauptet der neue Satz etwas anderes als die Vorlage, nennt er neue
Namen, Räume oder Zeiten oder klingt er nach Geständnis, gilt die Vorlage. Wer
einen Bot anspricht, der eigentlich nichts mehr zu sagen hat, bekommt einmal pro
Meeting trotzdem eine kurze Antwort. Fragen nach Schuld, Alibi oder danach, ob da
ein Mensch schreibt, beantwortet nie das Modell, sondern ein fester Satz. Das Modell kennt weder Rollen noch
Teams. Beide Clients zeigen an, dass es den Meeting-Chat liest.

### Balance

Gemessen mit `scripts/simulate_rounds.py`, nur Bots, 20 Ticks pro Sekunde. Ziel
für 6 Spieler: 5 bis 9 Minuten, Chaos gewinnt 35 bis 60 %.

| Map              | Spieler (Chaos) | Runden | Dauer im Schnitt | Chaos gewinnt |
| ---------------- | --------------- | ------ | ---------------- | ------------- |
| `office_complex` | 6 (1)           | 100    | 6,6 min          | 57 %          |
| `datacenter`     | 6 (1)           | 100    | 6,3 min          | 51 %          |
| `default`        | 6 (1)           | 80     | 5,3 min          | 30 %          |
| `small`          | 6 (1)           | 80     | 5,3 min          | 26 %          |
| `office_complex` | 8 (2)           | 40     | 8,4 min          | 50 %          |
| `office_complex` | 10 (2)          | 40     | 11,3 min         | 60 %          |
| `datacenter`     | 10 (2)          | 40     | 10,7 min         | 30 %          |

Die Unsicherheit liegt bei 6 Spielern um 10, sonst um 15 Prozentpunkte. Auf den
beiden kleinen Maps sehen sich alle öfter, dort ist das Release-Team im Vorteil.
Pro Runde gibt es bei 6 Spielern rund drei Take-Downs, zwei bis drei Meetings
und knapp eine Kernschmelze. Unter Bots dauert sie im Median 13 bis 22 der 60
Sekunden, fast immer steht bis dahin mindestens ein Raum in Lava.

Was ein Mensch daran ändert, zeigten auf einem früheren Stand zwei Platzhalter im
Release-Team (6 Spieler, 60 Runden pro Map): Wer nur herumsteht und nie abstimmt, hebt die Chaos-Quote
über alle Maps von 49 % auf 55 %. Wer schneller arbeitet und nichts übersieht,
liegt mit 50 % im Rauschen. Wie gut echte Menschen lügen und kombinieren, misst
das nicht, und ein Mensch als Chaos-Agent ist nicht simuliert.

---

## Map

Aktuell **vier Maps** wählbar in der Lobby (Pydantic-validiert beim
Server-Start, an den Client per `room_joined` geliefert):

| Map              | Größe     | MapObjects | Räume | Stand                     |
| ---------------- | --------- | ---------- | ----- | ------------------------- |
| `default-office` | 4800×3200 | 44         | 6     | Klassiker, sechs Räume    |
| `office-complex` | 6400×3800 | **920**    | 13    | **Vorgabe**, KayKit-Möbel |
| `datacenter`     | 6100×3750 | 716        | 13    | Server-Racks dominieren   |
| `small-arena`    | 2400×1600 | 0          | 4     | Schnelle Test-Runden      |

`default-office` hat sechs Räume mit klarer Identität:

| Raum            | Funktion                                                    |
| --------------- | ----------------------------------------------------------- |
| Open Space      | Hub, Code-Tasks (PR, Tests), Git-Terminal                   |
| Server Room     | DevOps, CI/CD, Monitoring, PagerDuty-Repair, Logs           |
| Kitchen         | Kaffee, Caffeine-Collector-Hub                              |
| Meeting Room    | Scrum, Scope, Release-Notes, Mandatory-Meeting-Trigger      |
| Legacy Basement | Legacy-Service, riskanter isolierter Raum                   |
| War Room        | Slack-Down-Repair, einziger Spawn-Ort für Emergency-Meeting |

`maps/kinds.json` ist die **Single Source of Truth** für MapObject-Kinds
(25 Kinds wie `desk`, `server_rack`, `coffee_machine`, …) - Server validiert
Maps dagegen, Browser-Frontend / Editor-3D-Vorschau / Godot-Client lesen
alle dynamisch via `GET /api/kinds`. Ein neues Möbelstück wird einmal in
`kinds.json` ergänzt und ist überall verfügbar.

Ein **Map-Editor** unter `/editor` erlaubt nicht-coderischen Map-Bau -
2D-Canvas + Three.js-3D-Vorschau Side-by-Side, Save direkt zum Server
(nur lokal mit `MCM_EDITOR_SAVE=1`, sonst Download), Undo/Redo, Validation-Strip.

---

## Tech-Stack

- **Backend:** Python 3.12 + FastAPI + Pydantic v2 + asyncio. 20-Hz-Tick-Loop.
  WebSocket-Endpoint `/ws`. Authoritativ für **allen** State.
- **Browser-Client:** Vanilla HTML/CSS/JS + `<canvas>`-Renderer. Keine
  Build-Pipeline, keine Frameworks. Spielbar auf Phone, Tablet, Desktop.
- **Godot-3D-Client:** Godot 4.6 mit echten KayKit-Assets. Gleiches
  WebSocket-Protokoll, fetcht Map + Kinds-Registry zur Laufzeit vom Backend
  (keine Drift). Web-Export läuft als CI-Gate.
- **AI-Layer:** `LLMClient` Protocol + Anthropic Haiku oder lokales
  OpenAI-kompatibles (Ollama). LLM-Calls non-blocking im ThreadPool.
- **Hosting:** ein Docker-Image, automatisch ausgerollt bei jedem Push auf `main`.
- **Tests:** rund 1050 Backend (pytest) + rund 190 Frontend (vitest) + Godot-Parse-
  Check als CI-Gate. Coverage-Floor 88 % auf `app/game/`, aktuell ~95 %.
- **Performance:** Ein Tick mit 12 Spielern kostet im Median 3 bis 4 ms von 50 ms
  Budget. Der Server nimmt höchstens 25 laufende Runden an, auf dem Zielserver
  ist das noch nicht nachgemessen.

**Architektur-Nordstern: Python entscheidet, der Client zeigt nur an.** Nichts
an Spiellogik im Frontend. Wenn eine Idee Spiellogik in den Client drückt,
geht sie zurück.

---

## Aktueller Stand (2026-12-26)

**Was funktioniert:**

- 4–12 Spieler joinen, Lobby mit Map-Auswahl + **Wunschrolle**, Multi-Chaos
  ab 7 Spielern
- **5 Release-Rollen + 3 Chaos-Rollen** mit unterschiedlichen Stärken,
  Schwächen, Coffee-Profilen und aktiven Fähigkeiten
- **Persönliche Task-Backlogs** (3 pro Spieler) - echte Tasks für Release,
  Fake-Tasks für Chaos
- **Coffee-Energy pro Spieler** mit Decay, Refill, Splash, Speed-Effekten
- **Sabotage-Object-Binding** - jede Sabotage am themen-passenden Anchor
- **Alle 8 Tasks haben Mini-Games** (Sequencing, Pairing, Timing,
  Filter-by-Criterion, Subset-by-Constraint, Spot-the-Bug,
  Stability-Balance, Click-to-Cycle-Sort)
- **AI-NPCs (Bots)** in beiden Teams, mit Gedächtnis, Lügen, Chat und Votes.
  LLM optional
- **AI-Flavor + AI-Postmortem + AI-Last-Words** per LLM-styled Pools
- Komplettes Among-Us-Feature-Set: Movement, Tasks, Sabotagen, Vents,
  Take-Down, Body-Discovery, Report, Voting, Spectator-Mode
- **Role-Intro-Modal**, **Personal-Task-Panel**, **Coffee-Meter-Pille**,
  **Ability-Button**, **Meeting-Kontext**, **Endscreen mit Awards**
- Mobile-Touch-Controls (spielbar auf Phone)
- Reconnect (30 s Grace nach Disconnect)
- Map-Editor unter `/editor` mit 3D-Vorschau (Three.js)
- **Vier Maps** wählbar (default, office_complex mit 920 Möbeln, datacenter,
  small-arena), kinds.json als Single Source of Truth
- Metrik-Export (JSONL pro Tag) für Balancing, lesbar via `GET /api/metrics`
- **Godot-3D-Client** mit voller Feature-Parität (Lobby, Map-Render,
  Char-Movement, Mini-Games, Sabotagen, Meeting/Voting, Endscreen,
  Among-Us-Mechaniken, Auto-Reconnect, Polish) auf gleichem WS-Protokoll

**Was offen ist** (siehe [`ROADMAP.md`](ROADMAP.md) für Details):

- AI-Erweiterungen: Live-Commentary, Meeting-Summary, AI-Postmortem mit echtem LLM statt Templates
- Tier 5: Skins, Account-System; Tier 6: Mod-Support;
  Tier 7: Live-Service

---

## Wo Brainstorming-Input besonders hilft

1. **AI-Features auf der Roadmap** - was wäre der spannendste nächste
   AI-Touch? Live-Commentary? Per-Player-Prompts? In-Round LLM-NPC-Dialoge?
2. **Game-Modes neben Among-Us-Klon** - z. B. Bot-Arena, Coop-Modi ohne Chaos?
3. **Erweiterte Rollen** (Bug Squasher, Data Wizard, Legacy Oracle, Incident
   Commander)
4. **Map-Themen** (Hackathon-Garage, Konferenz-Lounge, Open-Office-Hellscape, …)
5. **Insider-Gags + Eventtexte** - der Pool ist erweiterbar ohne Code
6. **Voting-Polish** - Accusation-Tags („sus", „war mit mir", „hat Body
   reported")

---

## Wie ihr selbst spielen könnt

1. https://prod-is-lava.dev öffnen (Phone, Tablet, Desktop)
2. Raumcode ausdenken (4 Buchstaben), Namen eintragen, optional Wunschrolle
   wählen, **Join**
3. Andere joinen mit gleichem Code - alternativ Host-Knopf **„+ Bot
   hinzufügen"** für AI-Mitspieler
4. Host (= erster im Raum) startet die Runde
5. **WASD/Arrows** zum Bewegen, **E** für Tasks, **F** für Sabotage-Repair,
   **V**, **B**, **N** für die Ausgänge eines Vents (nur Chaos), **Klick** auf Sabotage-Buttons (nur Chaos),
   **Klick** auf Ability-Button (Rolle-spezifisch)
6. Bei Body-Fund: Report-Button. Bei Verdacht ohne Body: ins War-Room laufen
   und Emergency-Meeting

Mindestens 4 Spieler (oder Spieler+Bots) für eine sinnvolle Runde,
Sweet-Spot 6–10.

---

## Was wir NICHT vorhaben (bewusste Scope-Limits)

- Keine Persistenz (kein Login, kein Profil - bewusst minimal für interne
  Mittagspausen)
- Kein Chat während der laufenden Runde, nur in Lobby, Meeting und am Ende (Tote
  unter sich immer)
- Keine Microtransactions, keine Werbung
- Kein öffentliches Release vor Tier 7

Brainstorming sollte sich an dem Setup orientieren - Vorschläge die das
brechen sind nicht falsch, aber wären ein Pivot.

---

## Quellen / Weiterlesen

- `docs/ROADMAP.md` - sieben Tier in Reihenfolge, was done und was offen
- `docs/PROTOCOL.md` - vollständiger WebSocket-Vertrag (für alternative
  Clients)
- `docs/ARCHITECTURE.md` - Backend-Organisation + Performance-Numbers
- `docs/maps.md` - Map-JSON-Schema (für Map-Bauer)
- `docs/GODOT_HANDOFF.md` - Onboarding für den Godot-3D-Client
