"""Bots know what a human in their seat would know, and nothing else.

Two rooms play the same round with the same seed. In one of them something
changes that the bot has no way of knowing. If the bot then behaves differently
in any way, it cheats.
"""

from __future__ import annotations

import ast
from collections.abc import Callable
from pathlib import Path

import pytest

from app.game.bots import meeting_talk
from app.game.bots.senses import near
from app.game.game_room import GameRoom
from app.game.models import Phase
from tests.bots_scene import DT, brain, centre, lay_body, make_room, named, put, spread_out

BOTS_DIR = Path(meeting_talk.__file__).parent


def _swap_roles(room: GameRoom) -> None:
    a, b = named(room, "Mensch1"), named(room, "Mensch3")
    a.team, b.team = b.team, a.team
    a.role, b.role = b.role, a.role
    room.takedown_cooldowns = {b.id: 0.0}


def _move_somebody_unseen(room: GameRoom) -> None:
    here = named(room, "Mensch3")
    bot = named(room, "Bot1")
    spot = next(
        c
        for c in room._bots.nav.room_centers
        if not near(c, (here.x, here.y), 500) and not near(c, (bot.x, bot.y), 1300)
    )
    put(room, "Mensch3", spot)


def _undiscovered_death(room: GameRoom) -> None:
    victim = named(room, "Mensch3")
    lay_body(room, "Mensch3", (victim.x, victim.y))


def _somebody_works_elsewhere(room: GameRoom) -> None:
    bot = named(room, "Bot1")
    task = max(room.tasks.values(), key=lambda t: (t.x - bot.x) ** 2 + (t.y - bot.y) ** 2)
    task.status = "in_progress"
    room.mark_busy(named(room, "Mensch3").id, 60.0)


CHANGES: list[Callable[[GameRoom], None]] = [
    _swap_roles,
    _move_somebody_unseen,
    _undiscovered_death,
    _somebody_works_elsewhere,
]


def _twin(seed: int, chaos: tuple[str, ...]) -> GameRoom:
    room = make_room(chaos=chaos, seed=seed)
    spot = centre(room, "server_room")
    put(room, "Bot1", spot)
    spread_out(room, "Mensch1", "Mensch2", "Mensch3", "Mensch4", "Mensch5", away_from=spot)
    brain(room)
    return room


def _snapshot(room: GameRoom) -> tuple[object, ...]:
    bot = brain(room)
    names = {p.id: p.name for p in room.players.values()}
    now = bot.senses.now
    return (
        round(bot.senses.xy[0], 3),
        round(bot.senses.xy[1], 3),
        bot.goal.kind if bot.goal else None,
        bot.goal.spot if bot.goal else None,
        [names[p] for p in bot.senses.others_alive()],
        [(names[p], round(bot.memory.suspicion(p, now), 6)) for p in bot.senses.others_alive()],
        room._bots.rng.getstate()[1][-1],
    )


@pytest.mark.parametrize("change", CHANGES, ids=lambda c: c.__name__.strip("_"))
@pytest.mark.parametrize("seed", [1, 2, 3])
def test_hidden_changes_do_not_change_a_release_bot(
    change: Callable[[GameRoom], None], seed: int
) -> None:
    truth, twin = _twin(seed, ("Mensch1",)), _twin(seed, ("Mensch1",))
    change(twin)
    compared = 0
    for _ in range(round(25 / DT)):
        if brain(truth).senses.people or brain(twin).senses.people or brain(twin).senses.bodies:
            break  # from here on the bot could have seen the difference
        assert _snapshot(truth) == _snapshot(twin)
        compared += 1
        truth.tick(DT)
        twin.tick(DT)
        assert truth.phase is twin.phase is Phase.PLAYING
    assert compared * DT > 3.0


def test_even_a_long_round_does_not_reveal_roles() -> None:
    """Roles are never visible, so this one holds with people in sight."""
    truth, twin = _twin(5, ("Mensch1",)), _twin(5, ("Mensch1",))
    _swap_roles(twin)
    for _ in range(round(90 / DT)):
        assert _snapshot(truth) == _snapshot(twin)
        truth.tick(DT)
        twin.tick(DT)


def test_meeting_votes_do_not_depend_on_roles() -> None:
    for seed in range(5):
        votes = []
        for swap in (False, True):
            room = _twin(seed, ("Mensch1",))
            if swap:
                _swap_roles(room)
            victim = named(room, "Mensch5")
            lay_body(room, "Mensch5", (victim.x, victim.y))
            put(room, "Mensch2", (victim.x, victim.y))
            room.apply_report_body(named(room, "Mensch2").id, "body-Mensch5")
            for _ in range(round(50 / DT)):
                room.tick(DT)
            names = {p.id: p.name for p in room.players.values()}
            bot_id = named(room, "Bot1").id
            votes.append((names.get(room.votes[bot_id] or ""), _snapshot(room)[5]))
        assert votes[0] == votes[1]


def test_a_chaos_bot_does_not_hunt_who_it_cannot_see() -> None:
    truth, twin = _twin(4, ("Bot1",)), _twin(4, ("Bot1",))
    _move_somebody_unseen(twin)
    for room in (truth, twin):
        brain(room).hunt_from = 0.0
    for _ in range(round(20 / DT)):
        if brain(truth).senses.people or brain(twin).senses.people:
            break
        assert _snapshot(truth) == _snapshot(twin)
        truth.tick(DT)
        twin.tick(DT)


def test_an_undiscovered_victim_still_counts_as_alive() -> None:
    room = _twin(1, ("Mensch1",))
    _undiscovered_death(room)
    assert named(room, "Mensch3").id in brain(room).senses.others_alive()


def test_release_bots_have_no_mates_and_chaos_bots_know_theirs() -> None:
    room = make_room(bots=3, chaos=("Bot1", "Bot2"))
    assert brain(room, "Bot1").senses.mates == {named(room, "Bot2").id}
    assert brain(room, "Bot3").senses.mates == frozenset()


SECRETS = {"team", "role", "is_alive", "bodies", "killer_player_id", "victim_player_id"}


@pytest.mark.parametrize(
    "module", ["memory", "release", "chaos", "meeting_talk", "state", "decision", "phrases"]
)
def test_brains_only_look_through_their_senses(module: str) -> None:
    """Secrets of others are read in ``senses.py`` or not at all. Reading the
    own row (``me.role``) and what is in sight (``senses.bodies``) is fine."""
    tree = ast.parse((BOTS_DIR / f"{module}.py").read_text())
    offences = []
    for node in ast.walk(tree):
        if not isinstance(node, ast.Attribute) or node.attr not in SECRETS:
            continue
        owner = ast.unparse(node.value)
        if owner.split(".")[-1] in ("me", "senses"):
            continue
        offences.append(f"line {node.lineno}: {ast.unparse(node)}")
    assert not offences
