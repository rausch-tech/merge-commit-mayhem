"""
Statische Task-Definitionen fuer den MVP. Positionen kommen aus dem
Map-JSON (taskAnchors) und werden bei GameRoom-Init eingesetzt.
"""

from dataclasses import dataclass
from typing import Final

from app.game.balance import TASK_RESPAWN_COOLDOWN as TASK_RESPAWN_COOLDOWN

# Global gameplay constants (single source of truth -- also reused by game_room).
# Reach values are a bit more generous than the clients' prompts (40 to 60 px),
# so an action never fails just because of latency.
TASK_INTERACTION_RADIUS: Final[float] = 70.0  # px around the task spot where E works
SABOTAGE_PANEL_INTERACTION_RADIUS: Final[float] = 70.0  # Tier 2.4: repair-panel reach
VENT_INTERACTION_RADIUS: Final[float] = 70.0  # Tier 2.3: chaos-only vent reach
SABOTAGE_OBJECT_INTERACTION_RADIUS: Final[float] = 70.0  # Tier 2.7: chaos at themed objects


@dataclass(frozen=True)
class TaskDefinition:
    id: str
    title: str
    room: str  # where it belongs; the wire carries the actual room of the map
    required_seconds: float
    release_progress_reward: int = 0
    pipeline_stability_reward: int = 0
    coffee_level_set: int | None = None  # if set, coffee_level is clamped to this value
    incidents_change: int = 0  # negative reduces incidents on completion
    # Tier 3: when set, task_hold_start opens the named mini-game instead of
    # starting the hold-E progress bar.
    mini_game: str | None = None
    # Tier 3.5: which role-strength category this task belongs to. Used by
    # roles.task_speed_multiplier() to compute per-player speed.
    category: str = ""


TASK_DEFINITIONS: Final[list[TaskDefinition]] = [
    TaskDefinition(
        id="fix_unit_tests",
        title="Unit Tests fixen",
        room="open_space",
        required_seconds=5.0,
        release_progress_reward=10,
        mini_game="test_suite_repair",
        category="code",
    ),
    TaskDefinition(
        id="review_pr",
        title="Pull Request reviewen",
        room="open_space",
        required_seconds=5.0,
        release_progress_reward=8,
        mini_game="diff_review",
        category="code",
    ),
    TaskDefinition(
        id="repair_deployment",
        title="Deployment reparieren",
        room="server_room",
        required_seconds=6.0,
        pipeline_stability_reward=15,
        mini_game="cable_pairing",
        category="infra",
    ),
    TaskDefinition(
        id="refill_coffee",
        title="Kaffee auffüllen",
        room="kitchen",
        required_seconds=4.0,
        coffee_level_set=100,
        mini_game="coffee_pour",
        category="support",
    ),
    TaskDefinition(
        id="analyze_logs",
        title="Logs analysieren",
        room="server_room",
        required_seconds=7.0,
        incidents_change=-15,
        mini_game="log_filter",
        category="infra",
    ),
    TaskDefinition(
        id="calm_legacy_service",
        title="Legacy-Service beruhigen",
        room="legacy_basement",
        required_seconds=8.0,
        incidents_change=-20,
        mini_game="stability_balance",
        category="legacy",
    ),
    TaskDefinition(
        id="reduce_scope",
        title="Scope reduzieren",
        room="meeting_room",
        required_seconds=5.0,
        release_progress_reward=12,
        mini_game="sprint_trim",
        category="scope",
    ),
    TaskDefinition(
        id="write_release_notes",
        title="Release Notes schreiben",
        room="meeting_room",
        required_seconds=4.0,
        release_progress_reward=6,
        mini_game="release_notes",
        category="code",
    ),
]


def task_by_id(task_id: str) -> TaskDefinition:
    """Lookup helper; raises KeyError if the id is unknown."""
    for task in TASK_DEFINITIONS:
        if task.id == task_id:
            return task
    raise KeyError(task_id)
