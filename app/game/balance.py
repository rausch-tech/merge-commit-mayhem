"""Balance knobs. Tune the game here, not in the controllers.

Distances are map pixels, durations seconds, speeds px/s. Older modules
re-export some of these names (``controllers.meeting.TAKEDOWN_RADIUS`` etc.)
so existing imports keep working. Per-sabotage and per-task numbers live next
to their definitions in ``sabotages.py`` and ``tasks.py``.
"""

from typing import Final

# --- vision ------------------------------------------------------------------

VISION_RADIUS_RELEASE: Final[float] = 700.0
VISION_RADIUS_CHAOS: Final[float] = 780.0
VISION_RADIUS_LIGHTS_OUT: Final[float] = 220.0  # release team only
VISION_UNLIMITED: Final[float] = 0.0  # wire value for ghosts and meetings

# --- release economy -------------------------------------------------------------

TASK_RESPAWN_COOLDOWN: Final[float] = 20.0  # until a finished task opens again
FULL_REWARD_RELEASE_TEAM: Final[int] = 3
"""Release team size up to which a task yields its full release progress. More
people finish more tasks, so each one counts less. Without this the release is
done long before a bigger lobby had its first meeting."""
REWARD_TEAM_EXPONENT: Final[float] = 1.25
FULL_MAP_SUPPLY: Final[int] = 36
"""Release progress one lap over all tasks of a normal map is worth. Small maps
host fewer of them and get a bonus per task (exponent below), otherwise most of
the team would queue at one desk for ten minutes."""
REWARD_SUPPLY_EXPONENT: Final[float] = 0.3

# --- coffee --------------------------------------------------------------------

COFFEE_SECONDS_PER_CUP: Final[float] = 240.0
"""From 100 to 0 without drinking, for a role with decay modifier 1.0."""

# --- take-down, bodies, meetings ----------------------------------------------

TAKEDOWN_RADIUS: Final[float] = 64.0
TAKEDOWN_COOLDOWN: Final[float] = 25.0
TAKEDOWN_COOLDOWN_FLOOR: Final[float] = 15.0  # at round start and after meetings
REPORT_RADIUS: Final[float] = 60.0
MEETING_DURATION_SECONDS: Final[float] = 60.0
VERDICT_SECONDS: Final[float] = 5.5
"""The world waits this long after a vote. The reveal in the 3D client takes 5.2."""

# --- meltdown ("Prod ist Lava") -----------------------------------------------

MELTDOWN_DURATION: Final[float] = 60.0
MELTDOWN_COOLDOWN: Final[float] = 120.0
MELTDOWN_INITIAL_COOLDOWN: Final[float] = 45.0
MELTDOWN_LATCH_SECONDS: Final[float] = 12.0
MELTDOWN_REPAIR_RADIUS: Final[float] = 60.0
MELTDOWN_FIRST_FLOOD: Final[float] = 5.0
MELTDOWN_FLOOD_INTERVAL: Final[float] = 10.0
MELTDOWN_SOLO_MAX_ALIVE: Final[int] = 3  # one person may hold both points
LAVA_SPEED_FACTOR: Final[float] = 0.55
LAVA_COFFEE_DRAIN_PER_SECOND: Final[float] = 8.0

# --- social signals -------------------------------------------------------------

SABOTAGE_BUSY_SECONDS: Final[float] = 4.0  # looks like terminal work to bystanders
REPAIR_BUSY_SECONDS: Final[float] = 1.5
EMOTE_SECONDS: Final[float] = 2.5
CHAT_MAX_LENGTH: Final[int] = 200
CHAT_MIN_INTERVAL: Final[float] = 1.0
