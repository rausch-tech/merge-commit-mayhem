"""The optional LLM layer: it nominates tasks, and it never blocks the tick.

No real LLM is involved. ``_StubLLM`` records prompts and returns canned text.
"""

from __future__ import annotations

import threading
import time
from dataclasses import dataclass, field
from typing import Any

import pytest

from app.game.bots.decision import (
    LLM_DECISION_INTERVAL_SEC,
    DecisionState,
    build_llm_prompt,
    maybe_consult_llm,
    parse_llm_response,
    tick_llm_cooldowns,
)
from app.game.bots.state import BotState
from app.game.game_room import GameRoom
from tests.bots_scene import DT, brain, look, make_room, named


@dataclass
class _StubLLM:
    response: str | None
    calls: list[dict[str, Any]] = field(default_factory=list)

    def complete(self, *, system: str, user: str, max_tokens: int = 256) -> str | None:
        self.calls.append({"system": system, "user": user, "max_tokens": max_tokens})
        return self.response


def _setup(response: str | None) -> tuple[GameRoom, BotState, _StubLLM]:
    room = make_room()
    brain(room)
    bot = look(room)
    stub = _StubLLM(response)
    room._bots.set_llm(stub)
    return room, bot, stub


def _wait(room: GameRoom, bot: BotState) -> None:
    future = room._bots.decisions[bot.player_id].pending_future
    if future is not None:
        future.result(timeout=2.0)


def test_prompt_lists_open_tasks_and_no_secrets() -> None:
    room, bot, _ = _setup(None)
    room.tasks["review_pr"].status = "cooldown"
    built = build_llm_prompt(room, bot.senses.me)
    assert built is not None
    prompt, ids = built
    assert "review_pr" not in ids and len(ids) == len(room.tasks) - 1
    for p in room.players.values():
        if p.id != bot.player_id:
            assert p.name not in prompt
    assert "chaos" not in prompt.casefold()


def test_prompt_respects_the_blacklist_unless_nothing_is_left() -> None:
    room, bot, _ = _setup(None)
    built = build_llm_prompt(room, bot.senses.me, ["review_pr"])
    assert built is not None and "review_pr" not in built[1]
    built = build_llm_prompt(room, bot.senses.me, list(room.tasks))
    assert built is not None and "review_pr" in built[1]
    for task in room.tasks.values():
        task.status = "cooldown"
    assert build_llm_prompt(room, bot.senses.me) is None


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        ("review_pr", "review_pr"),
        ('  "review_pr"  ', "review_pr"),
        ("I'd recommend review_pr first.", "review_pr"),
        ("nonsense", None),
        ("", None),
        (None, None),
    ],
)
def test_parse(raw: str | None, expected: str | None) -> None:
    assert parse_llm_response(raw, frozenset({"review_pr", "fix_tests"})) == expected


def test_without_llm_nothing_happens() -> None:
    room = make_room()
    assert maybe_consult_llm(room._bots, look(room)) is False


def test_first_call_submits_second_call_applies() -> None:
    room, bot, stub = _setup("review_pr")
    assert maybe_consult_llm(room._bots, bot) is False
    _wait(room, bot)
    assert "Release Team" in stub.calls[0]["system"]
    assert maybe_consult_llm(room._bots, bot) is True
    assert bot.target_task_id == "review_pr"
    state = room._bots.decisions[bot.player_id]
    assert state.next_llm_call_in == pytest.approx(LLM_DECISION_INTERVAL_SEC)
    assert maybe_consult_llm(room._bots, bot) is False  # cooling down
    assert len(stub.calls) == 1


def test_garbage_falls_back_to_the_heuristic() -> None:
    room, bot, _ = _setup("make me a sandwich")
    maybe_consult_llm(room._bots, bot)
    _wait(room, bot)
    assert maybe_consult_llm(room._bots, bot) is False
    state = room._bots.decisions[bot.player_id]
    assert state.next_llm_call_in == pytest.approx(LLM_DECISION_INTERVAL_SEC)
    assert bot.goal is None


def test_a_broken_client_is_survived() -> None:
    room, bot, stub = _setup(None)

    def explode(**_: object) -> str:
        raise RuntimeError("boom")

    stub.complete = explode  # type: ignore[method-assign, assignment]
    maybe_consult_llm(room._bots, bot)
    _wait(room, bot)
    assert maybe_consult_llm(room._bots, bot) is False


def test_an_answer_that_is_outdated_is_ignored() -> None:
    room, bot, _ = _setup("review_pr")
    maybe_consult_llm(room._bots, bot)
    _wait(room, bot)
    room.tasks["review_pr"].status = "cooldown"
    assert maybe_consult_llm(room._bots, bot) is False
    assert bot.goal is None


def test_cooldowns_run_down() -> None:
    decisions = {"a": DecisionState(next_llm_call_in=2.0)}
    tick_llm_cooldowns(decisions, 1.5)
    assert decisions["a"].next_llm_call_in == pytest.approx(0.5)


def test_slow_llm_never_blocks_the_room() -> None:
    """A synchronous call with a 3 s timeout once froze every room on the
    server. Here the client hangs for as long as the test wants."""
    released, started = threading.Event(), threading.Event()

    class _Hanging:
        def complete(self, *, system: str, user: str, max_tokens: int = 256) -> str | None:
            started.set()
            released.wait(timeout=10.0)
            return None

    room = make_room()
    brain(room)
    room._bots.set_llm(_Hanging())  # type: ignore[arg-type]
    try:
        begin = time.monotonic()
        for _ in range(round(8 / DT)):
            room.tick(DT)
        assert time.monotonic() - begin < 2.0
        assert started.wait(timeout=1.0)
        assert brain(room).memory.own_trail  # and the bot went on with its life
    finally:
        released.set()


def test_chaos_bots_never_ask() -> None:
    room = make_room(chaos=("Bot1",))
    stub = _StubLLM("review_pr")
    room._bots.set_llm(stub)
    for _ in range(round(10 / DT)):
        room.tick(DT)
    assert named(room, "Bot1").team == "chaos_agents"
    assert not stub.calls
