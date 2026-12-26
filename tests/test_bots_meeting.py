"""Meetings: reading the chat, talking, voting."""

from __future__ import annotations

import random
import re
from dataclasses import replace

import pytest

from app.game.balance import CHAT_MAX_LENGTH
from app.game.bots import meeting_talk, phrases
from app.game.bots.meeting_talk import Claim, in_room, read_claims, render, when
from app.game.game_room import GameRoom
from app.game.models import Phase
from tests.bots_scene import DT, brain, centre, lay_body, make_room, named, put, run, spread_out

NAMES = {"a": "Bot-Cursor-Sr.", "b": "Lea", "me": "Bot-Linter", "v": "Tom"}
ROOMS = {"server": "Server Room", "kitchen": "Kitchen"}

FILL = {
    "x": "Bot-Cursor-Sr.",
    "v": "Tom",
    "r": "in der Kitchen",
    "when": "vor 20 Sekunden",
    "sab": "als die Pipeline rot wurde",
    "task": "„Review PR“",
}


def _claims(text: str) -> list[Claim]:
    return read_claims(text, "me", NAMES, ROOMS, not_suspects=["v"])


def _verdicts(text: str) -> dict[str, str]:
    return {c.target_id: c.kind for c in _claims(text) if c.kind in ("accuse", "defend")}


def _pool(name: str) -> list[str]:
    return [render(t, **FILL) for t in getattr(phrases, name)]


# --- reading -----------------------------------------------------------------------


@pytest.mark.parametrize(
    "pool",
    [
        "SAW_KILL",
        "SAW_VENT",
        "NEAR_BODY",
        "BODY_ROOM",
        "LAST_WITH",
        "CONSOLE",
        "FAKE_WORK",
        "LIE",
        "HUNCH",
        "COUNTER",
        "AGREE",
        "INSIST",
    ],
)
def test_every_accusing_template_reads_as_an_accusation(pool: str) -> None:
    for line in _pool(pool):
        assert _verdicts(line) == {"a": "accuse"}, line


@pytest.mark.parametrize("pool", ["SAW_KILL", "SAW_VENT"])
def test_eyewitness_lines_weigh_more(pool: str) -> None:
    for line in _pool(pool):
        assert any(c.strong for c in _claims(line)), line


@pytest.mark.parametrize("pool", ["VOUCH", "REAL_WORK"])
def test_every_clearing_template_reads_as_one(pool: str) -> None:
    for line in _pool(pool):
        assert _verdicts(line) == {"a": "defend"}, line


@pytest.mark.parametrize(
    "pool",
    [
        "DENIAL",
        "ALIBI",
        "ALIBI_WITH",
        "REPORTER_ALONE",
        "SAW_VICTIM",
        "NOTHING",
        "SKIPPING",
        "NO_BODY",
        "GHOST_IDLE",
    ],
)
def test_neutral_templates_accuse_nobody(pool: str) -> None:
    for line in _pool(pool):
        assert "accuse" not in _verdicts(line).values(), line


@pytest.mark.parametrize("pool", ["DENIAL", "ALIBI", "ALIBI_WITH"])
def test_alibis_name_a_place(pool: str) -> None:
    for line in _pool(pool):
        assert Claim("place", room_id="kitchen") in _claims(line), line


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        ("lea ist sus", {"b": "accuse"}),
        ("Es war Lea!", {"b": "accuse"}),
        ("ich glaub cursor-sr wars", {"a": "accuse"}),
        ("Lea ist aus dem Vent gekommen", {"b": "accuse"}),
        ("vote lea", {"b": "accuse"}),
        ("Lea war es nicht", {"b": "defend"}),
        ("Lea ist nicht verdächtig", {"b": "defend"}),
        ("Lea war bei mir", {"b": "defend"}),
        ("Lea ist clean, aber Bot-Cursor-Sr. ist verdächtig", {"b": "defend", "a": "accuse"}),
        ("Tom ist tot", {}),
        ("Leander ist verdächtig", {}),
        ("Ich mag Kaffee", {}),
        ("Hallo Lea", {}),
    ],
)
def test_human_lines(text: str, expected: dict[str, str]) -> None:
    assert _verdicts(text) == expected


def test_questions_and_places() -> None:
    assert Claim("asked", "b") in _claims("Lea, wo warst du?")
    assert Claim("roll_call") in _claims("Wo wart ihr alle?")
    assert Claim("place", room_id="server") in _claims("ich war im Server Room")
    assert not any(c.kind == "place" for c in _claims("ich war nicht im Server Room"))


# --- writing -----------------------------------------------------------------------


def _all_templates() -> list[str]:
    out: list[str] = []
    for name, value in vars(phrases).items():
        if name.isupper() and isinstance(value, tuple) and name != "FEMININE_ROOM_HINTS":
            out.extend(value)
    return out


def test_house_style() -> None:
    templates = _all_templates()
    assert len(templates) > 120
    assert len(set(templates)) == len(templates)
    for line in templates:
        assert chr(0x2014) not in line
        assert not re.search("[\U0001f000-\U0001faff\u2600-\u27bf]", line), line
        rendered = render(line, **FILL)
        assert "{" not in rendered
        assert len(rendered) <= CHAT_MAX_LENGTH
        assert rendered[0].isupper() or not rendered[0].isalpha() or line[0].islower(), rendered


def test_render_keeps_names_and_starts_sentences_with_a_capital() -> None:
    assert render("{r}, {when}. {x}!", r="im Flur", when="gerade eben", x="lea") == (
        "Im Flur, gerade eben. lea!"
    )
    assert render("Ich stimme für {x}.", x="Bot-Cursor-Sr.") == "Ich stimme für Bot-Cursor-Sr."


def test_rooms_and_times_in_german() -> None:
    assert in_room("Kitchen") == "in der Kitchen"
    assert in_room("Server Room") == "im Server Room"

    class _Late(random.Random):
        def random(self) -> float:
            return 0.9

    assert when(99, 100, _Late()) == "gerade eben"
    assert when(80, 100, _Late()) == "vor 20 Sekunden"
    assert when(20, 100, _Late()) == "vor gut einer Minute"

    class _Early(random.Random):
        def random(self) -> float:
            return 0.0

    assert "auf der Uhr" in when(80, 100, _Early())


# --- a whole meeting ------------------------------------------------------------------


def _meeting(room: GameRoom, victim: str = "Mensch5", where: str = "open_space") -> None:
    spot = centre(room, where)
    lay_body(room, victim, spot)
    put(room, "Mensch2", spot)
    room.apply_report_body(named(room, "Mensch2").id, f"body-{victim}")
    assert room.phase is Phase.MEETING


@pytest.mark.parametrize("seed", range(6))
def test_bots_talk_little_and_one_after_the_other(seed: int) -> None:
    room = make_room(bots=5, humans=5, chaos=("Bot1", "Mensch1"), seed=seed)
    run(room, 5)
    _meeting(room)
    lines: dict[str, int] = {}
    times: list[float] = []
    clock = 0.0
    while room.phase is Phase.MEETING:
        room.tick(DT)
        clock += DT
        for entry in room.drain_pending_chat():
            lines[entry.player_id] = lines.get(entry.player_id, 0) + 1
            times.append(clock)
    assert times and max(lines.values()) <= meeting_talk.MAX_LINES_PER_MEETING
    assert all(b - a > 1.4 for a, b in zip(times, times[1:], strict=False))
    assert times[0] > 1.0


def test_every_bot_votes_before_the_meeting_is_over() -> None:
    room = make_room(bots=5, humans=5, chaos=("Bot1", "Mensch1"))
    run(room, 5)
    _meeting(room)
    run(room, 50)
    assert room.phase is Phase.MEETING  # the humans have not voted
    for bot_id in room._bots.bot_ids():
        assert bot_id in room.votes


def test_witness_accuses_with_facts_and_votes_for_the_killer() -> None:
    room = make_room()
    bot = brain(room)
    run(room, 0.2)
    killer = named(room, "Mensch1").id
    _meeting(room)
    bot.memory.note("kill", killer, 8.0, 0.0, key="b", room_id="open_space", victim="Mensch5")
    bot.persona = bot.persona.__class__(0.9, 1.0, 1.0, 1.0, 1.0, 0.5, 1.0)
    run(room, 0.1)
    assert bot.talk is not None
    bot.talk.first_at = 2.0
    run(room, 45)
    said = [e.text for e in room.social.chat_history_for(bot.player_id)]
    assert any("Mensch1" in line and "ausgeschaltet" in line for line in said)
    assert room.votes[bot.player_id] == killer


def test_an_announced_vote_is_the_vote() -> None:
    for seed in range(8):
        room = make_room(bots=2, chaos=("Bot2",), seed=seed)
        run(room, 0.2)
        _meeting(room)
        run(room, 0.2)
        for name in ("Bot1", "Bot2"):
            bot = brain(room, name)
            assert bot.talk is not None
            line = meeting_talk._answer(room._bots, bot)
            meeting_talk._vote(room._bots, bot, 20.0)
            voted = {p.id: p.name for p in room.players.values()}.get(bot.talk.voted_for or "")
            assert line is not None
            assert (voted in line) if voted else line in phrases.SKIPPING


def test_accused_bot_answers() -> None:
    room = make_room()
    bot = brain(room)
    run(room, 0.2)
    _meeting(room)
    run(room, 1.0)
    assert bot.talk is not None
    bot.talk.first_at = 60.0
    room.post_chat(named(room, "Mensch3").id, "Bot1 war es, ganz sicher")
    run(room, 9.0)
    said = [e for e in room.social.chat_history_for(bot.player_id) if e.player_id == bot.player_id]
    assert len(said) == 1


def test_question_to_a_silent_bot_is_answered_with_a_place() -> None:
    room = make_room()
    bot = brain(room)
    run(room, 1.0)
    _meeting(room)
    run(room, 0.5)
    assert bot.talk is not None
    bot.talk.first_at = 60.0
    room.post_chat(named(room, "Mensch3").id, "Bot1, wo warst du?")
    run(room, 9.0)
    said = [e for e in room.social.chat_history_for(bot.player_id) if e.player_id == bot.player_id]
    assert len(said) == 1
    assert "ch war" in said[0].text or "Machine stand" in said[0].text


def test_chat_nudges_suspicion_only_a_little() -> None:
    room = make_room()
    bot = brain(room)
    run(room, 0.2)
    _meeting(room)
    run(room, 0.2)
    target = named(room, "Mensch4").id
    before = bot.memory.suspicion(target, bot.senses.now)
    room.post_chat(named(room, "Mensch3").id, "Mensch4 ist verdächtig")
    run(room, 1.0)
    gain = bot.memory.suspicion(target, bot.senses.now) - before
    assert 0.1 < gain < 0.8


def test_lie_about_the_own_place_is_noticed() -> None:
    room = make_room()
    bot = brain(room)
    spot = centre(room, "open_space")
    spread_out(room, "Mensch1", "Mensch2", "Mensch4", away_from=spot)
    put(room, "Bot1", spot)
    put(room, "Mensch3", (spot[0] + 60, spot[1]))
    run(room, 0.4)
    _meeting(room, where="kitchen")
    run(room, 0.2)
    bot.memory.attention = 1.0
    other = next(t for i, t in room._bots.room_titles.items() if i not in ("open_space", "kitchen"))
    for seed in range(20):  # a clue can be overlooked, just not every time
        room._bots.rng.seed(seed)
        meeting_talk._check_alibi(
            bot, named(room, "Mensch3").id, room._bots.room_id_by_title(other) or "", 0.5
        )
    assert any(e.kind == "lie" for e in bot.memory.evidence)


def test_everybody_gets_judged_alike_human_or_bot(monkeypatch: pytest.MonkeyPatch) -> None:
    """Same clues against a human and a bot: same score, same vote. Flipping the
    is_bot flag of everybody changes nothing in what bots decide."""

    # The flood limit runs on the wall clock and only applies to humans.
    monkeypatch.setattr("app.game.controllers.social.CHAT_MIN_INTERVAL", 0.0)

    def outcome(flip: bool) -> list[str]:
        out = []
        for seed in range(12):
            room = make_room(bots=3, humans=5, chaos=("Bot2", "Mensch1"), seed=seed)
            if flip:
                for p in room.players.values():
                    p.is_bot = not p.is_bot
            run(room, 20, dt=0.1)
            if room.phase is Phase.PLAYING:
                _meeting(room)
            room.post_chat(named(room, "Mensch3").id, "Bot3 und Mensch4 sind verdächtig")
            run(room, 44, dt=0.1)
            by_id = {p.id: p.name for p in room.players.values()}
            out.append(str(sorted((by_id[v], by_id.get(t, "-")) for v, t in room.votes.items())))
            out.extend(e.text for e in room.social.chat_history_for(named(room, "Mensch3").id))
        return out

    assert outcome(False) == outcome(True)


def test_skip_without_a_clue_and_vote_when_it_is_critical() -> None:
    room = make_room()
    bot = brain(room)
    bot.persona = replace(bot.persona, careful=1.0)  # temperament aside
    run(room, 0.2)
    bot.memory.evidence.clear()
    bot.memory.gut = {}
    assert meeting_talk.choose_vote(room._bots, bot) == ""
    bot.memory.attention = 1.0
    suspect = named(room, "Mensch3").id
    bot.memory.evidence.clear()
    bot.memory.hear("somebody", suspect, 1.2, bot.senses.now)
    assert meeting_talk.choose_vote(room._bots, bot) == ""
    for name in ("Mensch2", "Mensch4", "Mensch5"):
        room.known_dead.add(named(room, name).id)
    assert meeting_talk.choose_vote(room._bots, bot) == suspect


def test_chaos_bots_protect_each_other_and_vote_with_the_mob() -> None:
    room = make_room(bots=2, humans=5, chaos=("Bot1", "Bot2"))
    bot = brain(room, "Bot1")
    run(room, 0.2)
    _meeting(room)
    run(room, 0.2)
    assert bot.talk is not None
    mate, mob_target = named(room, "Bot2").id, named(room, "Mensch3").id
    bot.talk.accusations = {mate: 0.5, mob_target: 1.5}
    votes = [meeting_talk.choose_vote(room._bots, bot) for _ in range(60)]
    assert mate not in votes
    assert votes.count(mob_target) > 25


def test_verdict_changes_the_opinion_about_the_accusers() -> None:
    room = make_room()
    bot = brain(room)
    run(room, 0.2)
    _meeting(room)
    run(room, 0.2)
    assert bot.talk is not None
    accuser, removed = named(room, "Mensch3").id, named(room, "Mensch4").id
    bot.talk.accusers = {removed: [accuser]}
    bot.memory.attention = 1.0
    before = bot.memory.suspicion(accuser, bot.senses.now)
    room.last_voting_result = {
        "removed_player_id": removed,
        "removed_player_name": "Mensch4",
        "was_chaos_agent": False,
    }
    meeting_talk.learn_from_verdict(room._bots, bot)
    assert bot.memory.suspicion(accuser, bot.senses.now) > before


def test_ghosts_talk_among_themselves() -> None:
    room = make_room(bots=2)
    run(room, 1.0)
    dead = named(room, "Bot2")
    lay_body(room, "Bot2", (dead.x, dead.y))
    put(room, "Mensch2", (dead.x, dead.y))
    room.apply_report_body(named(room, "Mensch2").id, "body-Bot2")
    run(room, 30)
    assert any(e.is_ghost for e in room.social.chat_history_for(dead.id))
    assert not any(e.is_ghost for e in room.social.chat_history_for(named(room, "Mensch3").id))
