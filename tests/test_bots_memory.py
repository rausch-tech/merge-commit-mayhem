"""What bots notice, what they make of it, and how they forget."""

from __future__ import annotations

import random

from app.game.bots.memory import HARD_WEIGHT, Memory
from tests.bots_scene import (
    beside,
    brain,
    centre,
    lay_body,
    look,
    make_room,
    named,
    put,
    spread_out,
)


def _attentive(room, name: str = "Bot1"):  # noqa: ANN001, ANN202
    """No overlooked clues, no mix-ups, no gut feeling."""
    bot = brain(room, name)
    bot.memory.attention = 1.0
    bot.memory.gut = {}

    class _Sure(random.Random):
        def random(self) -> float:
            return 0.5

    bot.memory.rng = _Sure(1)
    return bot


def _crime_scene():  # noqa: ANN202
    room = make_room()
    bot = _attentive(room)
    spot = centre(room, "open_space")
    put(room, "Bot1", spot)
    spread_out(room, "Mensch3", "Mensch4", "Mensch5", away_from=spot)
    put(room, "Mensch2", beside(room, spot, 200))
    put(room, "Mensch1", beside(room, (named(room, "Mensch2").x, named(room, "Mensch2").y), 50))
    return room, bot


def test_witness_knows_the_killer() -> None:
    room, bot = _crime_scene()
    look(room, at=10.0)
    lay_body(room, "Mensch2", (named(room, "Mensch2").x, named(room, "Mensch2").y))
    look(room, at=10.25)
    killer = named(room, "Mensch1").id
    assert bot.memory.has_hard_evidence(killer, 10.25)
    assert bot.memory.ranking(bot.senses.others_alive(), 10.25)[0][1] == killer


def test_whoever_stands_at_a_found_body_is_suspicious_but_not_convicted() -> None:
    room, bot = _crime_scene()
    lay_body(room, "Mensch2", (named(room, "Mensch2").x, named(room, "Mensch2").y))
    look(room, at=10.0)  # the bot did not see anybody die
    suspect = named(room, "Mensch1").id
    assert 0.5 < bot.memory.suspicion(suspect, 10.0) < HARD_WEIGHT
    assert not bot.memory.has_hard_evidence(suspect, 10.0)
    assert bot.memory.suspicion(named(room, "Mensch3").id, 10.0) == 0.0


def _vent_scene():  # noqa: ANN202
    room = make_room()
    bot = _attentive(room)
    for vent in room.layout.vents.values():
        for distance in (160, 220, 280):
            try:
                put(room, "Bot1", beside(room, vent.spot, distance))
            except AssertionError:
                continue
            bot.senses.refresh(1.0)
            if vent.connected_to and bot.memory._full_view(bot.senses, vent.spot):
                spread_out(room, "Mensch2", "Mensch3", "Mensch4", "Mensch5", away_from=vent.spot)
                return room, bot, vent
    raise AssertionError("no vent on this map can be watched")


def test_vent_use_in_plain_sight_is_hard_evidence() -> None:
    room, bot, vent = _vent_scene()
    put(room, "Mensch1", vent.spot)
    look(room, at=1.0)
    exit_spot = room.layout.vents[vent.connected_to[0]].spot
    put(room, "Mensch1", exit_spot)
    look(room, at=1.25)
    assert bot.memory.has_hard_evidence(named(room, "Mensch1").id, 1.25)


def test_walking_past_a_vent_is_fine() -> None:
    room, bot, vent = _vent_scene()
    x, y = vent.spot
    for i in range(12):
        put(room, "Mensch1", (x + i * 45, y))
        look(room, at=1.0 + i * 0.25)
    assert bot.memory.suspicion(named(room, "Mensch1").id, 4.0) == 0.0


def test_company_of_the_victim_is_remembered() -> None:
    room, bot = _crime_scene()
    look(room, at=10.0)
    spread_out(room, "Mensch1", "Mensch2", away_from=bot.senses.xy)
    bot.senses.refresh(30.0)
    victim = named(room, "Mensch2")
    bot.memory.on_deaths(bot.senses, [victim.id], None, "Mensch2")
    evidence = bot.memory.best_evidence(named(room, "Mensch1").id, 30.0)
    assert evidence is not None and evidence.kind == "last_with"
    assert evidence.victim == "Mensch2"


def test_console_right_before_a_sabotage() -> None:
    room, bot = _crime_scene()
    console = (named(room, "Mensch1").x, named(room, "Mensch1").y)
    put(room, "Mensch2", beside(room, (named(room, "Bot1").x, named(room, "Bot1").y), 60))
    look(room, at=10.0)
    bot.memory.on_sabotage(bot.senses, "ci_cd_red", [console], 1)
    at_console, bystander = named(room, "Mensch1").id, named(room, "Mensch2").id
    assert bot.memory.suspicion(at_console, 10.0) > 0.4
    assert bot.memory.suspicion(bystander, 10.0) < 0  # was in sight, so cannot be it


def test_pretended_and_real_work_look_different_afterwards() -> None:
    for finished in (False, True):
        room = make_room()
        bot = _attentive(room)
        task = room.tasks["review_pr"]
        put(room, "Mensch1", (task.x, task.y))
        put(room, "Bot1", beside(room, (task.x, task.y), 150))
        worker = named(room, "Mensch1").id
        room.mark_busy(worker, 100.0)
        look(room, at=1.0)
        for i in range(20):
            look(room, at=1.25 + i * 0.25)
        room.social.clear_busy(worker)
        if finished:
            task.status = "cooldown"
        look(room, at=6.25)
        score = bot.memory.suspicion(worker, 6.25)
        assert score < 0 if finished else score > 0


def test_clues_fade_and_sightings_are_forgotten() -> None:
    room, bot = _crime_scene()
    lay_body(room, "Mensch2", (named(room, "Mensch2").x, named(room, "Mensch2").y))
    look(room, at=10.0)
    suspect = named(room, "Mensch1").id
    fresh = bot.memory.suspicion(suspect, 10.0)
    assert bot.memory.suspicion(suspect, 140.0) < fresh * 0.6
    bot.memory.forget(1500.0)
    assert bot.memory.suspicion(suspect, 1500.0) == 0.0
    assert not bot.memory.last_seen


def test_bots_overlook_and_mix_up_things() -> None:
    noticed = mixed_up = 0
    for seed in range(400):
        memory = Memory(random.Random(seed), attention=0.8)
        memory.note("near_body", "a", 1.0, 0.0, lookalikes=("a", "b"))
        noticed += bool(memory.evidence)
        mixed_up += memory.suspicion("b", 0.0) > 0
    assert 270 < noticed < 370
    assert 10 < mixed_up < 80


def test_repeated_accusations_convince_only_so_far() -> None:
    memory = Memory(random.Random(1))
    for i in range(20):
        memory.hear(f"speaker{i}", "victim", 1.0, 0.0)
    assert memory.suspicion("victim", 0.0) < 2.0


def test_word_of_a_suspect_counts_less() -> None:
    memory = Memory(random.Random(1))
    memory.note("kill", "liar", 8.0, 0.0)
    memory.hear("liar", "a", 1.0, 0.0)
    memory.hear("friend", "b", 1.0, 0.0)
    assert memory.suspicion("a", 0.0) < memory.suspicion("b", 0.0)


def test_small_maps_make_soft_clues_weaker() -> None:
    scores = []
    for tempo in (1.0, 0.5):
        memory = Memory(random.Random(1), attention=1.0, tempo=tempo)
        memory.note("body_room", "a", 1.0, 0.0)
        memory.note("kill", "b", 8.0, 0.0)
        scores.append((memory.suspicion("a", 0.0), memory.suspicion("b", 0.0)))
    assert scores[1][0] < scores[0][0]
    assert scores[1][1] == scores[0][1]  # eyes are eyes
