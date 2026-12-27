"""Meetings: what bots say, how they read the chat, and how they vote.

Bots read each other the same way they read humans: ``read_claims`` parses the
plain chat text, no matter who wrote it. There is no side channel between bots
and no special treatment of anybody.

A bot says at most two things per meeting: an opening line, and later an answer
(to an accusation, a question or a lie it noticed) or a closing remark. Lines
are staggered so a human can follow. Chaos bots use the same phrases, they just
make up where they were and whom to blame.

With a ``ChatWriter`` a line is decided a moment before it is due, and a language
model rephrases it in the meantime. The template stays the fallback. A human who
talks to a bot that has nothing to say then gets one short extra reply. Both
change what people read, not what other bots understand.
"""

from __future__ import annotations

import concurrent.futures
import random
import re
from collections.abc import Iterable
from dataclasses import dataclass, field
from typing import TYPE_CHECKING, Final

from app.game.balance import CHAT_MAX_LENGTH, MEETING_DURATION_SECONDS
from app.game.bots import chat_writer, phrases
from app.game.bots.memory import Evidence
from app.game.game_room import ROUND_SECONDS
from app.game.runtime import ChatEntry, GameRoomError

if TYPE_CHECKING:
    from app.game.bots.manager import BotManager
    from app.game.bots.state import BotState

MAX_LINES_PER_MEETING: Final[int] = 2

_MIN_GAP_SEC: Final[float] = 1.6  # between two bot lines, whoever says them
_FIRST_LINE_SEC: Final[tuple[float, float]] = (1.8, 14.0)
_ANSWER_DELAY_SEC: Final[tuple[float, float]] = (2.5, 6.0)
_VOTE_SEC: Final[tuple[float, float]] = (20.0, 38.0)
_READ_INTERVAL_SEC: Final[float] = 0.4

# Only with a language model:
_DRAFT_LEAD_SEC: Final[float] = 1.0  # decide this long before the line is due
_DRAFT_PATIENCE_SEC: Final[float] = 2.0  # and wait at most this long after that
_LAST_CALL_SEC: Final[float] = MEETING_DURATION_SECONDS - 0.3  # no waiting beyond this
_BANTER_DELAY_SEC: Final[tuple[float, float]] = (2.0, 4.5)

ACCUSE_WEAK: Final[float] = 0.4
ACCUSE_STRONG: Final[float] = 1.1
DEFEND: Final[float] = -0.3
ACCUSED_ME: Final[float] = 0.35  # "I know it was not me, so why do you say so?"
LIE_WEIGHT: Final[float] = 0.8

VOTE_THRESHOLD: Final[float] = 1.65
VOTE_THRESHOLD_CRITICAL: Final[float] = 0.95
BLAMED_BY_ME: Final[float] = 0.75  # whoever accuses in public mostly votes that way
MORE_AGENTS_LESS_PATIENCE: Final[float] = 0.93

# --- reading the chat -------------------------------------------------------------

_STRONG_CUE = re.compile(
    r"\bvent(?!il)\w*|\bgevent\w*|ausgeschaltet|umgebracht|getötet|gekillt|\bkill\w*|ermordet|\bmord\w*"
)
_WEAK_CUE = re.compile(
    r"verdächtig\w*|verdaechtig\w*|verdacht\b|\bsus\b|suspekt|\bwar['’]?s\b|\bwar es\b|\bwars\b|\bes war(?= \x00)"
    r"|impost\w*|chaos\b|chaos-?agent\w*|\blügt\b|\blügst\b|\bgelogen\b|\bluegt\b|lügner\w*"
    r"|sabota\w*|sabotier\w*|\bfake\b|\bfake-\w+|\brausvoten\b|\brauswählen\b|\braus\b"
    r"|\bstimme? für\b|\bstimmt für\b|\bvotet?\b|\bvote\b|\bwählt\b|\btippe auf\b|\bblame\b"
    r"|(?<!un)schuldig|\b(?:neben|bei|an) der leiche\b"
)
_DEFEND_CUE = re.compile(r"unschuldig|\bclean\b|\bsafe\b|\bvertrau\w*|\bbei mir\b|\bmit mir\b")
_NEGATION = re.compile(r"\b(?:nicht|kein\w*|nie|niemals)\b")
_SELF_PLACE = re.compile(
    r"\b(?:ich war|war ich|ich bin|ich stand|ich saß|ich hing|ich arbeitete|machine stand)\b(?!['’]?s)"
)
_PLACE_AT_START = re.compile(r"^\s*(?:war|bin|stand|saß)\b(?!['’]?s| es)")
_WHERE_ALL = re.compile(
    r"\bwo (?:war|wart|waren) (?:ihr|alle|jeder|jede)\b|\bwer war wo\b|\balibis?\?"
)
_NAME_TOKEN = re.compile(r"\x00(\d+)\x00")


@dataclass(frozen=True, slots=True)
class Claim:
    kind: str  # "accuse" | "defend" | "asked" | "place" | "roll_call"
    target_id: str = ""
    strong: bool = False
    room_id: str = ""


def read_claims(
    text: str,
    speaker_id: str,
    names: dict[str, str],
    room_titles: dict[str, str],
    not_suspects: Iterable[str] = (),
) -> list[Claim]:
    """Who gets accused, cleared or asked in a chat line, and where does the
    speaker claim to have been? Deliberately simple: a cue word belongs to the
    closest name before it, else after it, else to the last name mentioned."""
    dead = set(not_suspects)
    marked, ids = _mark_names(text.casefold(), names)
    claims: list[Claim] = []
    last_name: str | None = None
    for sentence in re.findall(r"[^.!?;\n]+[.!?;\n]*", marked):
        found = [(m.start(), ids[int(m.group(1))]) for m in _NAME_TOKEN.finditer(sentence)]
        found = [(at, pid) for at, pid in found if pid != speaker_id]
        if "?" in sentence:
            if _WHERE_ALL.search(sentence):
                claims.append(Claim("roll_call"))
            claims.extend(Claim("asked", pid) for _, pid in found[:1])
        claims.extend(_place_claims(sentence, found, room_titles))
        suspects = [(at, pid) for at, pid in found if pid not in dead]
        for pattern, kind, strong in (
            (_STRONG_CUE, "accuse", True),
            (_DEFEND_CUE, "defend", False),
            (_WEAK_CUE, "accuse", False),
        ):
            for cue in pattern.finditer(sentence):
                target = _closest(suspects, cue.start()) or (None if suspects else last_name)
                if target is None:
                    continue
                if _negated(sentence, cue):
                    if kind == "accuse":
                        claims.append(Claim("defend", target))
                    continue
                claims.append(Claim(kind, target, strong))
        if suspects:
            last_name = suspects[-1][1]
    return _merge(claims)


def _mark_names(text: str, names: dict[str, str]) -> tuple[str, list[str]]:
    """Replace every player name by a token, so dots and hyphens in names do
    not get in the way. "Bot-Linter" also answers to "Linter"."""
    aliases: list[tuple[str, str]] = []
    for pid, name in names.items():
        full = name.casefold().strip()
        aliases.append((full, pid))
        short = full.removeprefix("bot-").rstrip(".")
        if short != full and len(short) >= 3:
            aliases.append((short, pid))
    aliases.sort(key=lambda a: -len(a[0]))
    ids: list[str] = []
    for alias, pid in aliases:
        if alias and alias in text:
            token = f"\x00{len(ids)}\x00"
            text, hits = re.subn(rf"(?<![\w\x00]){re.escape(alias)}(?![\w\x00])", token, text)
            if hits:
                ids.append(pid)
    return text, ids


def _closest(names: list[tuple[int, str]], at: int) -> str | None:
    before = [pid for start, pid in names if start < at]
    if before:
        return before[-1]
    return names[0][1] if names else None


def _negated(sentence: str, cue: re.Match[str]) -> bool:
    start = max(sentence.rfind(",", 0, cue.start()), sentence.rfind(":", 0, cue.start())) + 1
    before = sentence[start : cue.start()].split()[-3:]
    after = re.split(r"[,:]", sentence[cue.end() :])[0].split()[:1]
    return any(_NEGATION.search(word) for word in (*before, *after))


def _place_claims(
    sentence: str, found: list[tuple[int, str]], room_titles: dict[str, str]
) -> list[Claim]:
    match = _SELF_PLACE.search(sentence) or _PLACE_AT_START.search(sentence)
    if match is None or "?" in sentence:
        return []
    end = next((at for at, _ in found if at > match.start()), len(sentence))
    part = sentence[match.start() : end]
    for room_id, title in sorted(room_titles.items(), key=lambda r: -len(r[1])):
        before, found_title, _ = part.partition(title.casefold())
        if found_title and not _NEGATION.search(before):
            return [Claim("place", room_id=room_id)]
    return []


def _merge(claims: list[Claim]) -> list[Claim]:
    """One verdict per target: a strong accusation beats a weak one, and clearing
    somebody beats a weak accusation in the same breath."""
    out: list[Claim] = []
    for claim in claims:
        if claim.kind not in ("accuse", "defend"):
            if claim not in out:
                out.append(claim)
            continue
        same = next(
            (c for c in out if c.kind in ("accuse", "defend") and c.target_id == claim.target_id),
            None,
        )
        if same is None:
            out.append(claim)
        elif claim.strong and not same.strong or claim.kind == "defend" and not same.strong:
            out[out.index(same)] = claim
    return out


# --- writing -----------------------------------------------------------------------


def in_room(title: str) -> str:
    """ "im Server Room", "in der Kitchen"."""
    lowered = title.casefold()
    feminine = any(hint in lowered for hint in phrases.FEMININE_ROOM_HINTS)
    return f"in der {title}" if feminine else f"im {title}"


def when(at: float, now: float, rng: random.Random) -> str:
    ago = max(0.0, now - at)
    if ago < 3:
        return "gerade eben"
    if rng.random() < 0.35:
        left = max(0, int(ROUND_SECONDS - at))
        return f"bei {left // 60}:{left % 60:02d} auf der Uhr"
    if ago < 57:
        return f"vor {max(5, round(ago / 5) * 5)} Sekunden"
    return "vor gut einer Minute" if ago < 100 else "vor knapp zwei Minuten"


def render(template: str, **values: str) -> str:
    """Fill a template. Lower-case values get a capital at the start of a
    sentence, names (x, y, v) stay exactly as their owner wrote them."""

    def fill(match: re.Match[str]) -> str:
        key = match.group(1)
        value = values[key]
        starts = match.start() == 0 or template[: match.start()].rstrip()[-1:] in (".", "?", "!")
        if starts and key not in ("x", "y", "v"):
            value = value[:1].upper() + value[1:]
        return value

    text = re.sub(r"\{(\w+)\}", fill, template)
    return text.replace("..", ".")[:CHAT_MAX_LENGTH]  # "Bot-Cursor-Sr." ends in a dot


# --- one bot in one meeting ------------------------------------------------------------


@dataclass
class Draft:
    """A line that is decided but not said yet."""

    order: chat_writer.Order
    due: float
    answer: concurrent.futures.Future[str | None] | None
    fixed: str = ""
    """A ready reply to a human, where the model is not asked at all."""


@dataclass
class TalkState:
    first_at: float
    vote_at: float
    lines: int = 0
    read_seq: int = 0
    read_in: float = 0.0
    answer_at: float | None = None
    accuser_id: str | None = None
    asked: bool = False
    liar: tuple[str, str, float] | None = None  # (player, room, seen at)
    accusations: dict[str, float] = field(default_factory=dict)
    """What the chat holds against whom, summed over speakers. Chaos bots vote
    with the mob."""
    accusers: dict[str, list[str]] = field(default_factory=dict)
    blamed_id: str = ""
    """Whom this bot blamed itself. It sticks to its story, true or not."""
    announced: str | None = None
    """The vote this bot has told everybody about. Then that is the vote."""
    voted_for: str | None = None  # "" is a skip
    # Only with a language model:
    started_seq: int = 0  # last chat line before this meeting
    draft: Draft | None = None
    banter_at: float | None = None
    banter_to: tuple[str, str] = ("", "")  # (name, text)
    bantered: bool = False


def begin(m: BotManager, bot: BotState) -> None:
    """First meeting tick: work through what just became public, make a plan."""
    room, rng = m.room, m.rng
    senses = bot.senses
    history = room.social.chat_history_for(bot.player_id)
    bot.talk = TalkState(
        first_at=rng.uniform(*_FIRST_LINE_SEC) * (0.8 if bot.reported_now else 1.0),
        vote_at=rng.uniform(*_VOTE_SEC),
        read_seq=history[-1].seq if history else 0,
        started_seq=history[-1].seq if history else 0,
    )
    if rng.random() > bot.persona.talkative and not bot.reported_now:
        bot.talk.first_at = MEETING_DURATION_SECONDS  # stays silent unless addressed
    context = room.meeting_context
    body = context.body if context is not None else None
    dead = [
        pid
        for pid in room.players
        if not room.is_known_alive(pid) and pid not in room.voted_out_ids
    ]
    bot.memory.on_deaths(
        senses,
        dead,
        m.room_id_by_title(body.room) if body is not None else None,
        body.victim_name if body is not None else "",
    )
    bot.memory.lose_track()


def learn_from_verdict(m: BotManager, bot: BotState) -> None:
    """The result says whether the vote hit a chaos agent. So everybody who
    pushed for it was either right or helped to throw out a colleague."""
    verdict = m.room.last_voting_result
    if bot.talk is None or bot.is_chaos or verdict is None or not verdict["removed_player_id"]:
        return
    right = verdict["was_chaos_agent"]
    removed = verdict["removed_player_id"]
    for speaker_id in dict.fromkeys(bot.talk.accusers.get(removed, ())):
        bot.memory.note(
            "good_call" if right else "bad_call",
            speaker_id,
            -0.8 if right else 0.6,
            bot.senses.now,
            key=removed,
        )


def tick(m: BotManager, bot: BotState, clock: float, dt: float) -> None:
    talk = bot.talk
    if talk is None:
        return
    talk.read_in -= dt
    if talk.read_in <= 0:
        talk.read_in = _READ_INTERVAL_SEC
        _listen(m, bot, clock)
    writer = m.chat_writer
    if writer is not None and _somebody_drafts(m):
        if talk.draft is not None:
            _finish_draft(m, bot, clock)
    elif writer is None or clock + _DRAFT_LEAD_SEC < MEETING_DURATION_SECONDS:
        # Decide a little early if a model gets to rephrase it. Not in the last
        # second: the line would be lost, and ``first_at`` at the very end means
        # that a bot stays silent.
        ahead = clock + _DRAFT_LEAD_SEC if writer is not None and writer.available() else clock
        if ahead >= m.next_line_at:
            _speak_if_due(m, bot, clock, ahead)
    # Not between deciding and saying: the last vote ends the meeting.
    if talk.voted_for is None and clock >= talk.vote_at and talk.draft is None:
        _vote(m, bot)


def _speak_if_due(m: BotManager, bot: BotState, clock: float, ahead: float) -> None:
    talk = bot.talk
    assert talk is not None
    if talk.lines < MAX_LINES_PER_MEETING:
        if talk.answer_at is not None and ahead >= talk.answer_at:
            due, talk.answer_at = talk.answer_at, None
            _say(m, bot, _answer(m, bot), clock, due)
            return
        if talk.lines == 0 and ahead >= talk.first_at:
            due, talk.first_at = talk.first_at, MEETING_DURATION_SECONDS
            _say(m, bot, opening_line(m, bot), clock, due)
            return
        if talk.answer_at is not None:
            return  # its own answer goes first
    if talk.banter_at is not None and ahead >= talk.banter_at:
        due, talk.banter_at = talk.banter_at, None
        _banter(m, bot, clock, due)


def ghost_line(m: BotManager, bot: BotState) -> str:
    """The dead only talk to the dead, so they may as well say who did it."""
    killer = bot.killer_id
    if killer is not None:
        return render(m.pick(phrases.GHOST_KILLER), x=bot.senses.name_of(killer))
    return m.pick(phrases.GHOST_IDLE)


def _say(m: BotManager, bot: BotState, text: str | None, clock: float, due: float) -> None:
    if not text or bot.talk is None:
        return
    due = max(due, m.next_line_at, clock)  # another draft may have taken its turn first
    if m.chat_writer is not None:
        order = _order(m, bot, intent=text)
        answer = m.chat_writer.submit(order)
        if answer is not None or clock < due:
            bot.talk.draft = Draft(order, due, answer)
            return
    if _post(m, bot, text, clock):
        bot.talk.lines += 1


def _post(m: BotManager, bot: BotState, text: str, clock: float) -> bool:
    try:
        m.room.post_chat(bot.player_id, text)
    except GameRoomError:
        return False
    m.next_line_at = clock + _MIN_GAP_SEC + m.rng.uniform(0.0, 1.2)
    return True


# --- with a language model ------------------------------------------------------------


def _somebody_drafts(m: BotManager) -> bool:
    """One line at a time per room, so each one can react to the one before."""
    return any(b.talk is not None and b.talk.draft is not None for b in m.bots())


def _finish_draft(m: BotManager, bot: BotState, clock: float) -> None:
    talk = bot.talk
    assert talk is not None and talk.draft is not None
    draft = talk.draft
    if clock < draft.due:
        return
    raw = None
    if draft.answer is not None:
        if draft.answer.done():
            raw = None if draft.answer.cancelled() else draft.answer.result()
        elif clock < min(draft.due + _DRAFT_PATIENCE_SEC, _LAST_CALL_SEC):
            return
    drop_draft(bot)
    order = draft.order
    text = chat_writer.accept(raw, order) or order.intent or draft.fixed
    if text and _post(m, bot, text, clock) and order.intent:
        talk.lines += 1


def drop_draft(bot: BotState) -> None:
    if bot.talk is None or bot.talk.draft is None:
        return
    if bot.talk.draft.answer is not None:
        bot.talk.draft.answer.cancel()
    bot.talk.draft = None


def _banter(m: BotManager, bot: BotState, clock: float, due: float) -> None:
    """Without a model there is nothing to say here, so no template either."""
    talk = bot.talk
    assert talk is not None
    if m.chat_writer is None:
        return
    order = _order(m, bot, reply_to=talk.banter_to)
    due = max(due, m.next_line_at, clock)
    topic = chat_writer.touchy_topic(order)
    if topic:
        # A "yes" would be a confession, a lie about being human or a withdrawn
        # alibi, and no check of the answer alone could tell.
        stands_by_it = any(c.kind == "place" for line in order.own_lines for c in order.read(line))
        if m.chat_writer.available() and (topic != "place" or stands_by_it):
            talk.bantered = True
            talk.draft = Draft(order, due, None, fixed=m.pick(phrases.TOUCHY[topic]))
        return
    answer = m.chat_writer.submit(order)
    if answer is not None:
        talk.bantered = True
        talk.draft = Draft(order, due, answer)


def _notice_small_talk(
    m: BotManager, bot: BotState, entry: ChatEntry, claims: list[Claim], clock: float
) -> None:
    """A human talks to this bot. If the game logic has no line for that, plan a
    reply. Bots do not get one, two of them could go on forever."""
    talk = bot.talk
    assert talk is not None
    if m.chat_writer is None or entry.is_bot or talk.bantered:
        return
    _, mentioned = _mark_names(entry.text.casefold(), bot.senses.names())
    if bot.player_id not in mentioned:
        return
    spoken = talk.lines + (talk.draft is not None and talk.draft.order.intent != "")
    answers = any(c.target_id == bot.player_id and c.kind in ("accuse", "asked") for c in claims)
    if answers and spoken < MAX_LINES_PER_MEETING:
        return
    talk.banter_to = (entry.name, entry.text)
    if talk.banter_at is None:
        talk.banter_at = clock + m.rng.uniform(*_BANTER_DELAY_SEC)


def _order(
    m: BotManager, bot: BotState, *, intent: str = "", reply_to: tuple[str, str] | None = None
) -> chat_writer.Order:
    """What the model gets to know: only what everybody in the meeting knows,
    plus the line itself. No team, no role, no memory of the bot."""
    room, me = m.room, bot.player_id
    assert bot.talk is not None
    names, titles = bot.senses.names(), m.room_titles
    dead = [pid for pid in room.players if not room.is_known_alive(pid)]
    lines = [
        e
        for e in room.social.chat_history_for(me)
        if e.seq > bot.talk.started_seq and not e.is_ghost
    ]
    return chat_writer.Order(
        speaker=names[me],
        voice=m.voice_of(me),
        situation=_situation(m),
        chat=tuple((e.name, e.text) for e in lines[-chat_writer.CHAT_LINES :]),
        own_lines=tuple(e.text for e in lines if e.player_id == me),
        names=names,
        room_titles=tuple(titles.values()),
        read=lambda text: read_claims(text, me, names, titles, dead),
        intent=intent,
        reply_to=reply_to,
    )


def _situation(m: BotManager) -> str:
    context = m.room.meeting_context
    caller = context.reporter_name if context is not None else ""
    body = context.body if context is not None else None
    if body is None:
        return f"Keine Leiche. {caller or 'Jemand'} hat ein Notfall-Meeting einberufen."
    # Outside a room the label is not a room title.
    place = in_room(body.room) if m.room_id_by_title(body.room) else "auf dem Flur"
    return (
        f"{body.victim_name} wurde ausgeschaltet und {place} gefunden. "
        f"Gemeldet von {caller or 'jemandem'}."
    )


def _listen(m: BotManager, bot: BotState, clock: float) -> None:
    talk = bot.talk
    assert talk is not None
    room, rng, senses, now = m.room, m.rng, bot.senses, bot.senses.now
    dead = [pid for pid in room.players if not room.is_known_alive(pid)]
    for entry in room.social.chat_history_for(bot.player_id):
        if entry.seq <= talk.read_seq:
            continue
        talk.read_seq = entry.seq
        if entry.player_id == bot.player_id or entry.is_ghost:
            continue
        claims = read_claims(entry.text, entry.player_id, senses.names(), m.room_titles, dead)
        _notice_small_talk(m, bot, entry, claims, clock)
        for claim in claims:
            if claim.kind == "roll_call":
                if talk.lines == 0:
                    talk.first_at = min(talk.first_at, clock + rng.uniform(2.0, 9.0))
            elif claim.kind == "place":
                _check_alibi(bot, entry.player_id, claim.room_id, now)
                if talk.liar is not None and rng.random() < 0.6:
                    _plan_answer(m, bot, clock)
            elif claim.target_id == bot.player_id:
                if claim.kind == "accuse":
                    talk.accuser_id = entry.player_id
                    bot.memory.hear(entry.player_id, entry.player_id, ACCUSED_ME, now)
                    _plan_answer(m, bot, clock)
                elif claim.kind == "asked":
                    talk.asked = True
                    _plan_answer(m, bot, clock)
            elif claim.kind == "accuse":
                weight = ACCUSE_STRONG if claim.strong else ACCUSE_WEAK
                key = claim.target_id
                talk.accusations[key] = talk.accusations.get(key, 0.0) + weight
                talk.accusers.setdefault(key, []).append(entry.player_id)
                bot.memory.hear(entry.player_id, key, weight * bot.persona.gullible, now)
            elif claim.kind == "defend":
                bot.memory.hear(entry.player_id, claim.target_id, DEFEND, now)
    if (
        talk.answer_at is None
        and talk.lines == 1
        and clock > talk.vote_at - 5.0
        and not talk.asked
        and rng.random() < bot.persona.talkative * 0.12
    ):
        _plan_answer(m, bot, clock)  # closing remark


def _plan_answer(m: BotManager, bot: BotState, clock: float) -> None:
    talk = bot.talk
    assert talk is not None
    if talk.answer_at is None:
        talk.answer_at = clock + m.rng.uniform(*_ANSWER_DELAY_SEC)
    # Speak before voting, whoever is being accused wants to be heard.
    if talk.voted_for is None:
        talk.vote_at = max(talk.vote_at, min(talk.answer_at + 1.5, 45.0))


def _check_alibi(bot: BotState, speaker_id: str, room_id: str, now: float) -> None:
    """Somebody claims a place, but this bot just saw them somewhere else."""
    seen = bot.memory.last_seen.get(speaker_id)
    if seen is None or now - seen.at > 5.0 or seen.room_id in (None, room_id):
        return
    if room_id in bot.memory.rooms_seen(speaker_id, now - 45.0):
        return
    bot.memory.note("lie", speaker_id, LIE_WEIGHT, now, key=room_id, room_id=seen.room_id)
    if bot.talk is not None and seen.room_id is not None:
        bot.talk.liar = (speaker_id, seen.room_id, seen.at)


# --- lines -----------------------------------------------------------------------------


def _place(m: BotManager, room_id: str | None) -> str:
    return in_room(m.room_titles[room_id]) if room_id in m.room_titles else "auf dem Flur"


def _accusation(m: BotManager, bot: BotState, item: Evidence) -> str | None:
    pool = {
        "kill": phrases.SAW_KILL,
        "vent": phrases.SAW_VENT,
        "near_body": phrases.NEAR_BODY,
        "body_room": phrases.BODY_ROOM,
        "last_with": phrases.LAST_WITH,
        "console": phrases.CONSOLE,
        "fake_work": phrases.FAKE_WORK,
        "lie": phrases.LIE,
    }.get(item.kind)
    if pool is None:
        return None
    now = bot.senses.now
    return render(
        m.pick(pool),
        x=bot.senses.name_of(item.suspect_id),
        v=item.victim or "das Opfer",
        r=_place(m, item.room_id),
        when=when(_seen_at(bot, item), now, m.rng),
        sab=phrases.SABOTAGE_MOMENTS.get(item.sabotage_id, "als es geknallt hat"),
    )


def _seen_at(bot: BotState, item: Evidence) -> float:
    """Deaths are worked through when the meeting starts, but the bot talks
    about the moment it saw something."""
    if item.kind in ("body_room", "lie"):
        seen = bot.memory.last_seen.get(item.suspect_id)
        return seen.at if seen is not None else item.at
    if item.kind == "last_with":
        victim = next((p for p, n in bot.senses.names().items() if n == item.victim), "")
        seen = bot.memory.last_seen.get(victim)
        return seen.at if seen is not None else item.at
    return item.at


def _my_story(m: BotManager, bot: BotState, pool: tuple[str, ...], **values: str) -> str:
    """A line about where the bot was and what it did there, if anything."""
    room_id, task_id = bot.alibi(m)
    task = m.room.tasks.get(task_id) if task_id else None
    if task is not None:
        values["task"] = f"„{task.definition.title}“"
    else:
        pool = tuple(p for p in pool if "{task}" not in p)
    return render(m.pick(pool), **{"r": _place(m, room_id), **values})


def opening_line(m: BotManager, bot: BotState) -> str | None:
    """First line of a bot: its best clue, else a clearing, a sighting of the
    victim, or just an alibi."""
    if bot.is_chaos:
        return _chaos_opening(m, bot)
    rng, senses, memory, now = m.rng, bot.senses, bot.memory, bot.senses.now
    ranked = memory.ranking(senses.others_alive(), now)
    if ranked:
        score, suspect = ranked[0]
        item = memory.best_evidence(suspect, now)
        if item is not None and (
            memory.has_hard_evidence(suspect, now) or rng.random() < 0.3 + score * 0.4
        ):
            line = _accusation(m, bot, item)
            if line is not None:
                if bot.talk is not None:
                    bot.talk.blamed_id = suspect
                return line
    context = m.room.meeting_context
    body = context.body if context is not None else None
    if bot.reported_now and body is not None:
        place = _place(m, m.room_id_by_title(body.room))
        return _my_story(m, bot, phrases.REPORTER_ALONE, v=body.victim_name, r=place)
    if rng.random() < 0.4:
        line = _clearing(m, bot)
        if line is not None:
            return line
    if body is not None and rng.random() < 0.45:
        victim_id = next((p for p, n in senses.names().items() if n == body.victim_name), "")
        seen = memory.last_seen.get(victim_id)
        if seen is not None:
            return render(
                m.pick(phrases.SAW_VICTIM),
                v=body.victim_name,
                r=_place(m, seen.room_id),
                when=when(seen.at, now, rng),
            )
    if body is None and rng.random() < 0.3:
        return m.pick(phrases.NO_BODY)
    if rng.random() < 0.15:
        return m.pick(phrases.NOTHING)
    return _alibi_line(m, bot)


def _alibi_line(m: BotManager, bot: BotState) -> str:
    now = bot.senses.now
    company = [
        pid
        for pid, seen in bot.memory.last_seen.items()
        if now - seen.at < 6.0
        and seen.room_id == bot.senses.room_id
        and pid in bot.senses.others_alive()
    ]
    if company and not bot.is_chaos and m.rng.random() < 0.6:
        name = bot.senses.name_of(m.rng.choice(company))
        return _my_story(m, bot, phrases.ALIBI_WITH, x=name)
    return _my_story(m, bot, phrases.ALIBI)


def _clearing(m: BotManager, bot: BotState) -> str | None:
    now = bot.senses.now
    alive = bot.senses.others_alive()
    good = [
        e
        for e in bot.memory.evidence
        if e.kind in ("alibi", "real_work")
        and e.suspect_id in alive
        and now - e.at < 90
        and bot.memory.suspicion(e.suspect_id, now) < 0.3
    ]
    if not good:
        return None
    item = m.rng.choice(good)
    pool = phrases.VOUCH if item.kind == "alibi" else phrases.REAL_WORK
    return render(
        m.pick(pool),
        x=bot.senses.name_of(item.suspect_id),
        r=_place(m, item.room_id),
        sab=phrases.SABOTAGE_MOMENTS.get(item.sabotage_id, "als es geknallt hat"),
    )


def _answer(m: BotManager, bot: BotState) -> str | None:
    talk = bot.talk
    assert talk is not None
    rng, senses, now = m.rng, bot.senses, bot.senses.now
    alive = senses.others_alive()
    if talk.accuser_id is not None:
        accuser, talk.accuser_id = talk.accuser_id, None
        counter = 0.55 if bot.is_chaos else 0.3
        if accuser in alive and accuser not in senses.mates and rng.random() < counter:
            return render(m.pick(phrases.COUNTER), x=senses.name_of(accuser))
        return _my_story(m, bot, phrases.DENIAL)
    if talk.asked:
        talk.asked = False
        return _my_story(m, bot, phrases.DENIAL + phrases.ALIBI)
    if talk.liar is not None:
        (liar, room_id, at), talk.liar = talk.liar, None
        if liar in alive and liar not in senses.mates:
            return render(
                m.pick(phrases.LIE),
                x=senses.name_of(liar),
                r=_place(m, room_id),
                when=when(at, now, rng),
            )
    target = choose_vote(m, bot) if talk.voted_for is None else talk.voted_for
    talk.announced = target
    if target:
        pool = phrases.INSIST if target == talk.blamed_id else phrases.AGREE
        return render(m.pick(pool), x=senses.name_of(target))
    return m.pick(phrases.SKIPPING)


def _chaos_opening(m: BotManager, bot: BotState) -> str | None:
    """Same repertoire, different intentions: blame whoever looks bad anyway,
    or invent something, or play the innocent."""
    rng, senses, memory, now = m.rng, bot.senses, bot.memory, bot.senses.now
    context = m.room.meeting_context
    body = context.body if context is not None else None
    if bot.reported_now and body is not None and rng.random() < 0.6:
        place = _place(m, m.room_id_by_title(body.room))
        return _my_story(m, bot, phrases.REPORTER_ALONE, v=body.victim_name, r=place)
    prey = [pid for pid in senses.others_alive() if pid not in senses.mates]
    # Three agents pointing fingers at once would be a pattern.
    partners = 1 + sum(1 for pid in senses.mates if m.room.is_known_alive(pid))
    if prey and rng.random() < (0.25 + 0.6 * bot.persona.bold) / partners**0.6:
        _, scapegoat = memory.ranking(prey, now)[0]
        true_clue = memory.best_evidence(scapegoat, now)
        if true_clue is not None:
            line = _accusation(m, bot, true_clue)
            if line is not None:
                if bot.talk is not None:
                    bot.talk.blamed_id = scapegoat
                return line
        scapegoat = rng.choice(prey)
        if bot.talk is not None:
            bot.talk.blamed_id = scapegoat
        invented = Evidence(
            kind=rng.choices(
                ["body_room" if body is not None else "fake_work", "fake_work", "vent", "hunch"],
                weights=[3, 2, 1, 3],
            )[0],
            suspect_id=scapegoat,
            weight=1.0,
            at=now - rng.uniform(8, 30),
            room_id=(
                m.room_id_by_title(body.room) if body is not None else rng.choice([*m.room_titles])
            ),
            victim=body.victim_name if body is not None else "",
        )
        return _accusation(m, bot, invented) or render(
            m.pick(phrases.HUNCH), x=senses.name_of(scapegoat)
        )
    return _alibi_line(m, bot)


# --- voting ------------------------------------------------------------------------------


def choose_vote(m: BotManager, bot: BotState) -> str:
    """Player id, or "" to skip."""
    rng, senses, now = m.rng, bot.senses, bot.senses.now
    alive = senses.others_alive()
    if bot.is_chaos:
        return _chaos_vote(m, bot, alive)
    ranked = bot.memory.ranking(alive, now)
    if not ranked:
        return ""
    chaos_left = senses.chaos_left(m.round_size)
    # One more wrong step and chaos has the majority: skipping loses as well.
    critical = len(alive) + 1 <= 2 * chaos_left + 1
    threshold = VOTE_THRESHOLD_CRITICAL if critical else VOTE_THRESHOLD
    threshold *= bot.persona.careful * MORE_AGENTS_LESS_PATIENCE ** (chaos_left - 1)
    top_score, top = ranked[0]
    if bot.talk is not None and bot.talk.blamed_id == top:
        threshold *= BLAMED_BY_ME
    if top_score < threshold:
        return ""
    if len(ranked) > 1:
        second_score, second = ranked[1]
        close = top_score - second_score < 0.25
        if (close and rng.random() < 0.35) or (second_score > threshold and rng.random() < 0.06):
            return second
    return top


def _chaos_vote(m: BotManager, bot: BotState, alive: list[str]) -> str:
    """Go with the mob, protect teammates unless they are done for anyway."""
    rng = m.rng
    accusations = bot.talk.accusations if bot.talk is not None else {}
    mates = bot.senses.mates
    prey = [pid for pid in alive if pid not in mates]
    burned = [p for p in alive if p in mates and accusations.get(p, 0.0) >= 2 * ACCUSE_STRONG]
    if burned and rng.random() < 0.5:
        return burned[0]
    accused = max(prey, key=lambda pid: accusations.get(pid, 0.0), default="")
    join = 0.85 if len(mates) == 0 else 0.6
    if accused and accusations.get(accused, 0.0) >= ACCUSE_WEAK and rng.random() < join:
        return accused
    own = bot.talk.blamed_id if bot.talk is not None else ""
    if own in prey and rng.random() < 0.75:
        return own
    if prey and rng.random() < 0.25 * bot.persona.bold:
        return bot.memory.ranking(prey, bot.senses.now)[0][1]
    return ""


def _vote(m: BotManager, bot: BotState) -> None:
    assert bot.talk is not None
    target = bot.talk.announced if bot.talk.announced is not None else choose_vote(m, bot)
    try:
        if target:
            m.room.cast_vote(bot.player_id, target)
        else:
            m.room.skip_vote(bot.player_id)
    except GameRoomError:
        target = ""  # the target left meanwhile
        try:
            m.room.skip_vote(bot.player_id)
        except GameRoomError:
            pass
    bot.talk.voted_for = target
