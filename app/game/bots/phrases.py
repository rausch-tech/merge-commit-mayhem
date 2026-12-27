"""Everything bots say, as German templates.

Placeholders: ``{x}`` suspect or colleague, ``{y}`` second colleague, ``{v}``
victim, ``{r}`` "im Server Room" / "in der Kitchen", ``{when}`` "vor 20
Sekunden" / "bei 12:40 auf der Uhr", ``{task}`` task title, ``{sab}`` what
broke ("als die Pipeline rot wurde").

House rules: short, dry, no gendered pronouns for players, and every line that
accuses or clears somebody must read that way to ``meeting_talk.read_claims``
too, because that is how the other bots understand it. A test checks this for
every template.
"""

from typing import Final

FEMININE_ROOM_HINTS: Final[tuple[str, ...]] = (
    "kitchen",
    "reception",
    "bay",
    "hall",
    "plant",
    "lounge",
    "küche",
)

SABOTAGE_MOMENTS: Final[dict[str, str]] = {
    "ci_cd_red": "als die Pipeline rot wurde",
    "coffee_outage": "als der Kaffee ausfiel",
    "mandatory_meeting": "als das Meeting ohne Agenda kam",
    "merge_conflict_storm": "als die Merge-Konflikte losgingen",
    "fake_customer_request": "als die Kundenänderung reinkam",
    "flaky_tests": "als die Tests flaky wurden",
    "lights_out": "als PagerDuty durchdrehte",
    "comms_outage": "als Slack wegbrach",
    "prod_meltdown": "als Prod zu Lava wurde",
}

# --- accusations ------------------------------------------------------------------

SAW_KILL: Final[tuple[str, ...]] = (
    "{x} hat {v} ausgeschaltet. {r}, {when}. Ich stand daneben und hatte Logs an.",
    "Ich habe gesehen, wie {x} {v} ausgeschaltet hat, {r}. Kein Repro nötig.",
    "Root Cause gefunden: {x} hat {v} {r} ausgeschaltet. Bitte revertieren.",
    "{x} war's. {v} wurde vor meinen Augen ausgeschaltet, {r}.",
    "Ticket kann zu: {x} hat {v} ausgeschaltet. Gesehen {r}, {when}.",
    "Das war kein Timeout. {x} hat {v} ausgeschaltet, ich habe es gesehen.",
    "Augenzeuge hier. {x} hat {v} {r} ausgeschaltet, {when}.",
)

SAW_VENT: Final[tuple[str, ...]] = (
    "{x} ist {r} durch den Vent verschwunden. Das steht in keiner Stellenbeschreibung.",
    "Ich habe {x} {r} im Vent gesehen, {when}. Das ist kein Feature.",
    "{x} benutzt die Vents. {when}, {r}. Mehr Beweis geht nicht ohne Screenshot.",
    "Wer normal arbeitet, nimmt die Tür. {x} nimmt den Vent. Gesehen {r}.",
    "Vent-Alarm {r}: {x} war plötzlich weg. So schnell deployt hier niemand.",
    "{x} kam {r} aus dem Vent. Ich habe nur drei Kaffee intus, ich halluziniere nicht.",
    "Undokumentierter Endpunkt entdeckt: {x} geht {r} durch den Vent.",
)

NEAR_BODY: Final[tuple[str, ...]] = (
    "{x} stand direkt neben der Leiche von {v}, {r}. Finde ich verdächtig.",
    "Als ich {v} gefunden habe, war {x} keine zwei Tische weg. Verdächtig.",
    "{x} war {r} auffällig nah an der Leiche. Zufall ist auch nur ein Bug ohne Ticket.",
    "Neben {v} stand nur {x}. Ich nenne das einen starken Verdacht.",
    "{x} stand {r} bei der Leiche und hat nichts gemeldet. Sehr sus.",
    "Korrelation ist keine Kausalität, aber {x} stand direkt an der Leiche. Sus.",
    "{when} stand {x} {r} neben {v}. {v} lag da schon. Verdächtig, oder?",
)

BODY_ROOM: Final[tuple[str, ...]] = (
    "{x} war {when} noch {r}, genau da lag {v}. Verdächtig.",
    "Ich habe {x} {when} {r} gesehen. Da, wo {v} liegt. Ich sage nur sus.",
    "Laut meinen Logs war {x} {when} {r}. Tatort. Ich tippe auf {x}.",
    "{x} kam {when} aus der Richtung. {r} lag die Leiche. Das ist verdächtig.",
    "Wer war {r}? {x} war {r}, {when}. Für mich verdächtig.",
    "{v} lag {r}, und {x} war {when} auch {r}. Mein Verdacht steht.",
)

LAST_WITH: Final[tuple[str, ...]] = (
    "{v} habe ich zuletzt {when} mit {x} gesehen, {r}. Verdächtig.",
    "{when} waren {v} und {x} zusammen {r}. Jetzt ist nur noch {x} da. Sus.",
    "Letzter bekannter Commit von {v}: {r}, zusammen mit {x}. Mein Verdacht: {x}.",
    "{x} war {when} mit {v} allein {r}. Pair Programming mit Totalausfall. Verdächtig.",
    "Zuletzt lebend gesehen: {v}, {when}, {r}. Dabei war {x}. Ich finde das verdächtig.",
)

CONSOLE: Final[tuple[str, ...]] = (
    "{x} stand {r} an der Konsole, {sab}. Verdächtig gutes Timing.",
    "{sab}, stand genau {x} am Terminal, {r}. Sus.",
    "git blame sagt {x}. Stand {r} an der Konsole, {sab}.",
    "Timing-Frage: Warum stand {x} {r} an der Konsole, {sab}? Klingt nach Sabotage.",
    "{x} war {r} am Terminal, {sab}. Ich glaube nicht an Zufälle, ich glaube an Sabotage.",
    "Ich will niemanden blamen, aber {sab}, stand {x} an der Konsole. Verdächtig.",
)

FAKE_WORK: Final[tuple[str, ...]] = (
    "{x} hat {r} am Terminal gesessen, und der Task war danach immer noch offen. Sus.",
    "{x} tippt {r} fleißig, aber erledigt wird nichts. Verdächtig.",
    "Bei {x} steht der Task auf In Progress und bleibt da. Fake-Arbeit, wenn ihr mich fragt.",
    "{x} arbeitet wie ein Mock: sieht echt aus, tut nichts. Verdächtig.",
    "{x} war {when} {r} beschäftigt. Commits: null. Das ist sus.",
)

LIE: Final[tuple[str, ...]] = (
    "Moment. {x} war {when} {r}, nicht da, wo {x} sagt. Gelogen.",
    "Merge-Konflikt: {x} erzählt was anderes, als ich gesehen habe. {when} war {x} {r}. Lügt also.",
    "Das Alibi von {x} kompiliert nicht. Ich habe {x} {when} {r} gesehen. Verdächtig.",
    "{x} war {when} {r}. Das steht so nicht in der Aussage. Sus.",
)

HUNCH: Final[tuple[str, ...]] = (
    "Kein Beweis, aber {x} kommt mir verdächtig vor.",
    "Mein Linter schlägt bei {x} an. Nur eine Warnung, aber sus.",
    "Bauchgefühl, Version 0.1: {x} ist sus.",
    "Wenn ich raten müsste: {x}. Verdächtig ruhig heute.",
    "{x} war mir die ganze Runde zu unauffällig. Verdächtig.",
    "Ich habe keine Logs, nur ein Gefühl: {x} ist verdächtig.",
    "{x} sagt auffällig wenig. Verdächtig, oder einfach Backend.",
)

COUNTER: Final[tuple[str, ...]] = (
    "Interessant, dass das von {x} kommt. Ich finde {x} deutlich verdächtiger.",
    "{x} zeigt auf mich? Klassisches Ablenken. Sus.",
    "Ich war's nicht. {x} schiebt hier Tickets rum, das ist verdächtig.",
    "Falsches Ticket, falsche Person. Schaut euch lieber {x} an, sehr sus.",
    "Wer so schnell anklagt wie {x}, hat was zu verstecken. Verdächtig.",
    "Schöne Theorie, {x}. Leider ohne Tests. Ich finde {x} verdächtig.",
    "Moment, ich war's nicht. Aber dass {x} das so genau weiß, ist sus.",
)

AGREE: Final[tuple[str, ...]] = (
    "+1. {x} kommt mir auch verdächtig vor.",
    "LGTM. Ich stimme für {x}.",
    "Approved. {x} fliegt aus dem Release, ich stimme für {x}.",
    "Sehe ich auch so, {x} ist sus.",
    "Zwei Reviewer reichen: {x} ist verdächtig.",
    "Meine Metriken sagen dasselbe: {x} ist verdächtig.",
    "Dann mergen wir das. Ich stimme für {x}.",
)

INSIST: Final[tuple[str, ...]] = (
    "Ich bleibe dabei und stimme für {x}.",
    "Mein Ticket gegen {x} bleibt offen. Ich stimme für {x}.",
    "Nichts davon entkräftet das. {x} bleibt verdächtig.",
    "Ich stimme für {x}. Revert ist billiger als Hotfix.",
    "Für mich ist das durch: Ich stimme für {x}.",
)

# --- neutral and friendly lines -------------------------------------------------------

DENIAL: Final[tuple[str, ...]] = (
    "Ich war {r}. Das lässt sich reproduzieren.",
    "Works on my machine. Und meine Machine stand {r}.",
    "Ich war {r}, bei {task}. Steht so im Sprint-Board.",
    "Falscher Alarm. Ich war {r}, ganz langweilig bei {task}.",
    "Ich war {r}. Wer was anderes sagt, hat einen veralteten Cache.",
    "Einspruch. Ich war {r} und habe tatsächlich gearbeitet. Kommt vor.",
    "Nein. Ich war {r}. Schaut in die Logs, falls sie jemand analysiert hat.",
    "Ich war {r} und kann das notfalls als Ticket nachreichen.",
    "Bitte sauber debuggen: Ich war {r}, nicht am Tatort.",
    "Ich war {r}. {task} macht sich nicht von allein.",
)

ALIBI: Final[tuple[str, ...]] = (
    "Ich war {r}, bei {task}. Nichts gesehen.",
    "Ich war {r}. Status: gearbeitet, nichts bemerkt.",
    "Ich war {r} und habe {task} angefasst. Mehr habe ich nicht.",
    "Kurzes Standup: Ich war {r}, keine Blocker, keine Leichen.",
    "Ich war {r}, Kopfhörer auf. Tunnel, kein Tunnelblick.",
    "Von mir nur ein Alibi: Ich war {r}, {task}.",
    "Ich war {r}. Dort war es ruhig. Zu ruhig für ein Release.",
    "Ich war {r}. Außer blinkenden LEDs keine Auffälligkeiten.",
    "Ich war {r}. Mein einziger Zeuge ist die Klimaanlage.",
    "Ich war {r}, {task}. Läuft jetzt, fragt nicht warum.",
    "Update von mir: Ich war {r}, sonst keine besonderen Vorkommnisse.",
    "Ich war {r}. Falls jemand fragt: ja, schon wieder.",
    "Ich war {r} und habe so getan, als wäre das hier ein normaler Freitag.",
)

ALIBI_WITH: Final[tuple[str, ...]] = (
    "Ich war {r}, {x} war auch da. Mehr weiß ich nicht.",
    "Ich war {r}, zusammen mit {x}. Pair Programming, quasi.",
    "Ich war {r}. {x} kann das bezeugen, wir haben uns angeschwiegen.",
    "Ich war {r} bei {task}, {x} lief mir dabei über den Weg.",
)

VOUCH: Final[tuple[str, ...]] = (
    "{x} war in meiner Sichtweite, {sab}. {x} ist clean.",
    "{x} ist unschuldig. War {r} vor meiner Nase, {sab}.",
    "Für {x} lege ich die Hand in den Serverschrank: unschuldig. Stand {r}, {sab}.",
    "{x} können wir streichen. {sab}, war {x} {r}. Unschuldig.",
)

REAL_WORK: Final[tuple[str, ...]] = (
    "{x} hat {r} wirklich was fertig bekommen. Für mich unschuldig.",
    "{x} hat einen Task sauber zugemacht, ich habe es gesehen. Clean.",
    "Bei {x} ging der Task durch. Wer hier echt arbeitet, ist unschuldig.",
)

REPORTER_ALONE: Final[tuple[str, ...]] = (
    "{v} lag {r}. Weit und breit niemand. Nur ich und ein Lüfter.",
    "Habe {v} {r} gefunden. Kein Stacktrace, keine Zeugen.",
    "{v} liegt {r}, Exit Code 1. Gesehen habe ich sonst niemanden.",
    "Fund {r}: {v}. Der Raum war leer, als ich reinkam.",
    "Ich wollte nur {task} machen. Dann lag da {v}, {r}.",
    "{v} antwortet nicht mehr, {r}. Ich war allein da, bevor jemand fragt.",
)

SAW_VICTIM: Final[tuple[str, ...]] = (
    "{v} habe ich {when} noch {r} gesehen. Da lief alles.",
    "Letzter Heartbeat von {v}: {when}, {r}.",
    "{v} war {when} noch {r}. Danach keine Pings mehr.",
    "Zuletzt gesehen habe ich {v} {when}, {r}. Status: noch grün.",
)

NOTHING: Final[tuple[str, ...]] = (
    "Ich habe nichts gesehen. Ich war im Flow.",
    "Keine Beobachtungen meinerseits. Das Logging war aus.",
    "Von mir nichts. Kann bitte jemand mit Daten sprechen?",
    "Ich habe keine Ahnung, aber eine starke Meinung zu Tabs.",
    "Könnte dieses Meeting eine E-Mail sein?",
    "Kein Input von mir. Ich nehme es als Action Item mit.",
    "Ich war gedanklich noch im letzten Meeting.",
    "Kann ich nicht beurteilen, ich hatte Dark Mode an.",
    "Nichts Konkretes. Ich beobachte das und schreibe ein Dashboard.",
)

SKIPPING: Final[tuple[str, ...]] = (
    "Ohne Repro kein Fix. Ich überspringe.",
    "Mir reicht das nicht. Ich skippe und beobachte weiter.",
    "Zu dünn. Das würde kein Code-Review überleben.",
    "Ich enthalte mich. Lieber kein Rollback als ein falscher.",
    "Wir raten gerade nur. Ich setze aus.",
    "Kein Quorum in meinem Kopf. Ich skippe.",
    "Ich warte auf bessere Daten und überspringe diese Runde.",
    "Ohne Beweis kein Merge. Ich lasse das offen.",
)

NO_BODY: Final[tuple[str, ...]] = (
    "Warum sitzen wir hier? Bitte eine Agenda in den Kalender.",
    "Notfall-Meeting, okay. Wer hat was gesehen?",
    "Ich höre zu. Mein Build läuft eh noch.",
    "Keine Leiche, trotzdem Meeting. Das nenne ich proaktiv.",
    "Wer hat eingeladen, und gibt es Kekse?",
)

# --- replies to humans, only with a language model (see chat_writer.touchy_topic) ------

REPLY_GUILT: Final[tuple[str, ...]] = (
    "Ich jedenfalls nicht.",
    "Nein. Mehr gibt das Ticket nicht her.",
    "Nein, und das bleibt auch nach dem dritten Nachfragen so.",
    "Ich war's nicht. Weitersuchen.",
)

REPLY_WHAT: Final[tuple[str, ...]] = (
    "Das gehört nicht auf die Agenda. Zurück zum Thema.",
    "Dafür gibt es hier kein Ticket. Nächster Punkt.",
    "Falsches Meeting für die Frage.",
    "Out of Scope. Wir haben hier gerade andere Probleme.",
)

REPLY_PLACE: Final[tuple[str, ...]] = (
    "Steht weiter oben im Chat. Dabei bleibe ich.",
    "Meine Aussage steht oben, daran ändert sich nichts.",
    "Dazu habe ich schon was geschrieben, und das gilt noch.",
)

TOUCHY: Final[dict[str, tuple[str, ...]]] = {
    "guilt": REPLY_GUILT,
    "what": REPLY_WHAT,
    "place": REPLY_PLACE,
}

GHOST_KILLER: Final[tuple[str, ...]] = (
    "Unter uns Geistern: {x} war's. Ich stand direkt daneben, kurz.",
    "Für die Akten im Jenseits: {x}. Und ich hatte gerade erst committet.",
    "{x} hat mich neu gestartet. Ohne Backup.",
)

GHOST_IDLE: Final[tuple[str, ...]] = (
    "Ich bin tot und muss trotzdem ins Meeting. Klassiker.",
    "Endlich keine On-Call-Schicht mehr.",
    "Immerhin zählt mein Kaffeepegel jetzt nicht mehr.",
    "Kann mir jemand noch das PR approven? Posthum?",
    "Von hier oben sieht die Architektur noch schlimmer aus.",
    "Mein Abwesenheitsassistent ist jetzt dauerhaft aktiv.",
)
