"""
Procedural AI-themed flavor (Tier 3.7).

Wir sind ein KI-Unternehmen - entsprechend lebt das Spiel von LLM-styled
Variation in letzten Worten und Postmortems. Da es im MVP keinen
echten LLM-Call gibt, würfeln wir aus reichen Templates. Output liest sich
wie ein müder Senior-Engineer, der einen Incident-Report dictiert.

Public API:
- flavor_last_words(was_chaos=...) → str
- count_of(n, one, many) → str   (German count with the right form)
- generate_postmortem(summary) → str   (multi-line markdown-flavored block)
"""

import random
from typing import Final

# --- last-words after a vote-kick (Tier 3.6.5) -----------------------------
#
# Server attaches one of these to ``voting_result.lastWords`` when a player
# is eliminated. Two pools so the line subtly shades - chaos goes out
# trolling, release-team goes out unfairly accused. Skipped/tied votes get
# nothing; fallback empty string keeps the wire shape stable.

_LAST_WORDS_RELEASE: Final[tuple[str, ...]] = (
    "Last commit message: 'fix: nothing wrong here'.",
    "Geht so raus. Hat noch eine PR offen.",
    "Out-of-Office bis zur nächsten Retro.",
    "Tippt noch eine Slack-Nachricht: 'aber...'.",
    "Logs sagen: war ehrlich. Niemand schaut Logs.",
    "Letztes Wort: 'ich war im Server-Room weil...'",
)

_LAST_WORDS_CHAOS: Final[tuple[str, ...]] = (
    "Letzter Commit: ``rm -rf .pipeline``. Nicht reverted.",
    "Geht. Löscht den Slack-Thread auf dem Weg raus.",
    "Vibes-only-Mode: deactivated. Niemand bemerkt's.",
    "Zwinkert kurz Richtung console.error.",
    "Lacht. Sagt: 'War's wert.'",
    "Push-Force noch schnell auf main.",
)


def flavor_last_words(*, was_chaos: bool, rng: random.Random | None = None) -> str:
    """One-line "last words" from an eliminated player. Pool depends on team
    so chaos goes out trolling, release-team goes out aggrieved - but never
    leaks role beyond what the public ``was_chaos_agent`` flag already
    discloses in the same voting_result message."""
    r = rng or random
    pool = _LAST_WORDS_CHAOS if was_chaos else _LAST_WORDS_RELEASE
    return r.choice(pool)


# --- postmortem generator --------------------------------------------------

_POSTMORTEM_OPENERS: Final[tuple[str, ...]] = (
    "## Postmortem: Release {n}\n",
    "## Postmortem: Sprint {n}\n",
    "## Ursachenanalyse: Release-Fenster {n}\n",
)

_AI_NARRATOR_OPENINGS: Final[tuple[str, ...]] = (
    "Verfasst von einer KI im Vibe-Modus. ",
    "Nachts um drei automatisch zusammengeschrieben. ",
    "Rekonstruiert aus Logs, Geschrei und Slack-Threads. ",
)

_OUTRO_LINES: Final[tuple[str, ...]] = (
    "Maßnahmen: noch keine. Wir vergessen es bis zum nächsten Sprint.",
    "Gelernt haben wir das Gleiche wie letztes Mal.",
    "Nächster Schritt: Retro, aber erst nach dem Kaffee.",
    "Eine 'kleine Änderung' gilt ab sofort als Feature.",
)


def count_of(n: int, one: str, many: str) -> str:
    """German count with the right form: "1 Sabotage", "2 Sabotagen"."""
    return f"{n} {one if n == 1 else many}"


def _findings(summary: dict) -> list[str]:
    """What the numbers mean. The numbers themselves and the awards are on the
    endscreen already, right above this text."""
    lines: list[str] = []
    if summary.get("sabotagesTriggered", 0) == 0:
        lines.append("- Sabotiert hat niemand. Kaputt war es trotzdem.")
    elif summary.get("repairsCompleted", 0) == 0:
        lines.append("- Repariert wurde nichts. Alle dachten, das macht jemand anderes.")
    else:
        lines.append("- Repariert wurde auch. Meistens das, was am lautesten geblinkt hat.")
    if summary.get("kills", 0):
        lines.append("- Es gab Force-Reboots an Kollegen. HR möchte darüber sprechen.")
    if summary.get("pipelineStability", 100) < 50:
        lines.append("- Die Pipeline braucht jetzt vor allem Ruhe.")
    if summary.get("incidents", 0) >= 50:
        lines.append("- Der Pager liegt im Kühlschrank. Dort bleibt er.")
    if summary.get("releaseProgress", 0) >= 80 and summary.get("winner") == "chaos_agents":
        lines.append("- Das Release war fast fertig. Das sagt man so.")
    return lines


def generate_postmortem(summary: dict, rng: random.Random | None = None) -> str:
    """Compose a multi-line postmortem from the round summary, in the tone of a
    tired senior engineer in the retro."""
    r = rng or random
    opener = r.choice(_POSTMORTEM_OPENERS).format(n=summary.get("roundNumber", 1))
    narrator = r.choice(_AI_NARRATOR_OPENINGS)
    winner = summary.get("winner") or "?"
    if winner == "release_team":
        verdict = (
            "Das Release-Team hat es über die Linie gebracht. Knapp, mit "
            "viel Kaffee und weniger Würde als erhofft."
        )
    elif winner == "chaos_agents":
        verdict = (
            "Die Chaos-Agenten haben uns die Pipeline auseinandergenommen. "
            "Kein Release. Es war 'genau wie letzten Sprint'."
        )
    else:
        verdict = "Das Spiel endete unentschieden. Wir tun so, als wäre das ein Erfolg."
    findings = "\n".join(_findings(summary))
    outro = r.choice(_OUTRO_LINES)
    return f"{opener}{narrator}{verdict}\n\n{findings}\n\n{outro}"
