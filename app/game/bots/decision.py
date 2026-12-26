"""LLM intent layer for release bots: "which task next?".

Opt-in via ``BotManager.set_llm(client)``. Without an LLM, or while it is
thinking, or when it answers nonsense, bots use the heuristic in ``release``.
The LLM only ever nominates a task. Movement, take-downs, meetings, votes and
chat stay heuristic: they cannot wait three seconds for an answer.

The prompt contains nothing the bot could not see on its own screen: its own
position and the public task list. Chaos bots never ask, the prompt would have
to explain what they are up to.
"""

from __future__ import annotations

import concurrent.futures
import logging
from collections.abc import Iterable
from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from app.game.llm import LLMClient
from app.game.models import Player

if TYPE_CHECKING:
    from app.game.bots.manager import BotManager
    from app.game.bots.state import BotState
    from app.game.game_room import GameRoom

logger = logging.getLogger(__name__)


# How often each bot consults the LLM for a new intent. Slow enough that
# 8 bots with a 3 s LLM timeout don't stack up >2 in-flight requests
# at any wall-clock instant; fast enough that bots react to a changed
# task availability landscape within a comfortable window.
LLM_DECISION_INTERVAL_SEC: float = 5.0

_SYSTEM_PROMPT: str = (
    "You are an AI playing a social-deduction game with developers. "
    "You are on the Release Team: your job is to complete tasks. "
    "Pick the most useful next task from the list. "
    "Reply with ONLY the task id, nothing else. No explanation."
)


@dataclass
class DecisionState:
    """Per-bot scratch state, keyed by player id in ``BotManager.decisions``.

    ``pending_future`` is the call running on the manager's thread pool, so the
    tick can poll it without blocking. ``cached_target`` is the parsed answer,
    waiting for the bot's next free moment.
    """

    next_llm_call_in: float = 0.0
    pending_future: concurrent.futures.Future[str | None] | None = None
    pending_task_ids: frozenset[str] = field(default_factory=frozenset)
    cached_target: str | None = None


def build_llm_prompt(
    room: GameRoom, bot: Player, blacklist: Iterable[str] = ()
) -> tuple[str, frozenset[str]] | None:
    """The user prompt and the task ids it lists, or None without open tasks.

    The ids travel with the prompt because the answer is parsed seconds later,
    when the room may look different. ``in_progress`` counts as open: that
    somebody works there is not public.
    """
    open_tasks = [t for t in room.tasks.values() if t.status != "cooldown"]
    skip = set(blacklist)
    # Relax the blacklist if it would leave the bot with nothing.
    listed = [t for t in open_tasks if t.definition.id not in skip] or open_tasks
    if not listed:
        return None

    listing = "\n".join(
        f"- {t.definition.id}: {t.definition.title} (room: {t.definition.room})" for t in listed
    )
    user_prompt = (
        f"You are bot {bot.name!r} at position ({bot.x:.0f}, {bot.y:.0f}).\n"
        f"Available tasks:\n{listing}\n\n"
        "Which task id?"
    )
    return user_prompt, frozenset(t.definition.id for t in listed)


def parse_llm_response(raw: str | None, valid_ids: frozenset[str]) -> str | None:
    """Extract a task id from the answer, or None for empty and off-list picks."""
    if not raw or not raw.strip():
        return None
    cleaned = raw.strip().strip("`'\"").split()
    if cleaned and cleaned[0] in valid_ids:
        return cleaned[0]
    # Sometimes models prefix with "task:" or similar, so scan the body.
    for tid in sorted(valid_ids):
        if tid in raw:
            return tid
    logger.info("llm picked unknown task id %r; falling back to heuristic", raw)
    return None


def _safe_complete(client: LLMClient, system: str, user: str) -> str | None:
    """Runs on the thread pool. Never raises, so the Future always returns."""
    try:
        return client.complete(system=system, user=user, max_tokens=32)
    except Exception as exc:  # noqa: BLE001 - boundary log
        logger.warning("llm thread-pool call raised: %s", exc)
        return None


def tick_llm_cooldowns(decisions: dict[str, DecisionState], dt: float) -> None:
    for ds in decisions.values():
        if ds.next_llm_call_in > 0:
            ds.next_llm_call_in -= dt


def maybe_consult_llm(manager: BotManager, bot: BotState) -> bool:
    """Apply an LLM-picked task if one is ready, ask for a new one when due.

    Never blocks: the call runs on the thread pool, because a synchronous 3 s
    timeout in here once froze every room on the server. Steps:

      1. Reap a finished call and remember its answer.
      2. Apply the answer if it still makes sense. Returns True.
      3. Submit a new call if none is running and the cooldown is over. Returns
         False, so the heuristic keeps the bot moving meanwhile.
    """
    if manager.llm is None:
        return False
    ds = manager.decisions.setdefault(bot.player_id, DecisionState())

    if ds.pending_future is not None and ds.pending_future.done():
        try:
            raw = ds.pending_future.result(timeout=0)
        except (concurrent.futures.CancelledError, Exception) as exc:
            logger.debug("llm future raised at reap: %s", exc)
            raw = None
        ds.cached_target = parse_llm_response(raw, ds.pending_task_ids)
        ds.pending_future = None
        ds.pending_task_ids = frozenset()
        ds.next_llm_call_in = LLM_DECISION_INTERVAL_SEC

    if ds.cached_target is not None:
        target_id, ds.cached_target = ds.cached_target, None
        task = manager.room.tasks.get(target_id)
        if (
            task is not None
            and task.status != "cooldown"
            and target_id not in bot.recently_failed_tasks
            and manager.go_to_task(bot, target_id)
        ):
            return True

    if ds.pending_future is None and ds.next_llm_call_in <= 0:
        built = build_llm_prompt(manager.room, bot.senses.me, bot.recently_failed_tasks)
        if built is not None:
            user_prompt, ds.pending_task_ids = built
            ds.pending_future = manager.llm_executor.submit(
                _safe_complete, manager.llm, _SYSTEM_PROMPT, user_prompt
            )
    return False
