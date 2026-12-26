"""Play whole rounds with bots only, headless and seeded, to balance the game.

Reports duration, winner, reasons, kills, meetings, votes and meltdowns per map.
A round of seven minutes takes about a second, so a hundred rounds per map are
a matter of a minute or two.

Usage:
    uv run python scripts/simulate_rounds.py
    uv run python scripts/simulate_rounds.py --players 8 --rounds 60 --maps default,small
    uv run python scripts/simulate_rounds.py --human afk

``--human`` replaces one release bot by a stand-in for a human player:
    afk    stands around, does nothing, never votes
    sharp  works faster, misses nothing, and trusts its own eyes only
Real humans are somewhere in between and above all less predictable.

The clock counts what players experience: round time plus meetings.
"""

from __future__ import annotations

import argparse
import collections
import dataclasses
import math
import multiprocessing
import random
import statistics
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app.game.game_map import get_map_registry  # noqa: E402
from app.game.game_room import GameRoom  # noqa: E402
from app.game.models import Phase  # noqa: E402

MAX_WALL_CLOCK_SEC = 45 * 60  # a round that does not end is a bug, not a round
TARGET_MINUTES = (5.0, 9.0)
TARGET_CHAOS_WINS = (0.35, 0.60)


@dataclasses.dataclass
class Result:
    map_id: str
    seed: int
    seconds: float = 0.0
    winner: str = ""
    reason: str = ""
    kills: int = 0
    first_kill: float | None = None
    meetings: int = 0
    body_reports: int = 0
    right_votes: int = 0
    wrong_votes: int = 0
    no_votes: int = 0
    sabotages: int = 0
    meltdowns: int = 0
    meltdowns_solved: int = 0
    meltdown_seconds: list[float] = dataclasses.field(default_factory=list)
    flooded_rooms: list[int] = dataclasses.field(default_factory=list)
    chat_lines: int = 0
    tasks: int = 0
    stuck: int = 0


def play_round(
    map_id: str,
    players: int,
    seed: int,
    *,
    human: str = "none",
    dt: float = 0.1,
) -> Result:
    rng = random.Random(f"{map_id}:{players}:{seed}")
    room = GameRoom(code="SIMU")
    host = room._bots.add_bot()
    room.set_map(host.id, map_id, get_map_registry())
    bots = room._bots
    bots.rng.seed(rng.random())
    room.meltdown._rng.seed(rng.random())
    human_id = room.add_player("Mensch").id if human == "afk" else None
    while len(room.players) < players:
        bots.add_bot()
    room.start(host.id, rng=rng, demo=players < 4)
    if human == "afk" and human_id is not None and room.players[human_id].team == "chaos_agents":
        _swap_roles(room, human_id)

    result = Result(map_id, seed)
    was_meltdown = False
    lava_seconds, lava_rooms = 0.0, 0
    phase = room.phase
    clock = 0.0
    while room.phase is not Phase.ENDED and clock < MAX_WALL_CLOCK_SEC:
        room.tick(dt)
        clock += dt
        if clock <= dt * 1.5 and human == "sharp":
            _sharpen(room)
        if room.kills and result.first_kill is None:
            result.first_kill = clock
        if room.phase is not phase:
            if room.phase is Phase.MEETING:
                result.meetings += 1
                context = room.meeting_context
                result.body_reports += context is not None and context.body is not None
            elif phase is Phase.MEETING and room.last_voting_result is not None:
                if room.last_voting_result["was_chaos_agent"]:
                    result.right_votes += 1
                elif room.last_voting_result["removed_player_id"]:
                    result.wrong_votes += 1
                else:
                    result.no_votes += 1
            phase = room.phase
        if room.meltdown.active and not was_meltdown:
            result.meltdowns += 1
        elif was_meltdown and not room.meltdown.active and not room.meltdown.expired:
            # A body report also ends one, but then the team did not solve it.
            result.meltdowns_solved += room.phase is Phase.PLAYING
        if room.meltdown.active:
            lava_seconds += dt
            lava_rooms = len(room.meltdown.flooded_room_ids)
        if was_meltdown and (not room.meltdown.active or room.meltdown.expired):
            result.meltdown_seconds.append(lava_seconds)
            result.flooded_rooms.append(lava_rooms)
            lava_seconds, lava_rooms = 0.0, 0
        was_meltdown = room.meltdown.active and not room.meltdown.expired
        result.chat_lines += len(room.drain_pending_chat())

    result.seconds = clock
    result.winner = room.winner or "timeout"
    result.reason = room.win_reason or "Runde endete nicht"
    result.kills = room.kills
    result.sabotages = sum(room.triggered_sabotages_by_player.values())
    result.tasks = sum(room.completed_tasks_by_player.values())
    result.stuck = bots.stuck_count
    return result


def _swap_roles(room: GameRoom, human_id: str) -> None:
    """The stand-in is always release, an absent chaos agent proves nothing."""
    human = room.players[human_id]
    other = next(p for p in room.players.values() if p.team != human.team)
    human.role, other.role = other.role, human.role
    human.team, other.team = other.team, human.team
    room.takedown_cooldowns[other.id] = room.takedown_cooldowns.pop(human_id)


def _sharpen(room: GameRoom) -> None:
    for bot_id in room._bots.bot_ids():
        bot = room._bots.state_for(bot_id)
        if bot is not None and not bot.is_chaos:
            bot.persona = dataclasses.replace(
                bot.persona, attention=1.0, gullible=0.5, careful=0.9, helpful=1.0, pace=0.8
            )
            bot.memory.attention = 1.0
            bot.memory.gut = {}
            return


def _job(args: tuple[str, int, int, str, float]) -> Result:
    map_id, players, seed, human, dt = args
    return play_round(map_id, players, seed, human=human, dt=dt)


def simulate(
    maps: list[str], players: int, rounds: int, *, seed: int, human: str, dt: float, jobs: int
) -> dict[str, list[Result]]:
    work = [(m, players, seed + i, human, dt) for i in range(rounds) for m in maps]
    if jobs == 1:
        results = [_job(w) for w in work]
    else:
        with multiprocessing.get_context("spawn").Pool(jobs) as pool:
            results = pool.map(_job, work, chunksize=2)
    grouped: dict[str, list[Result]] = {m: [] for m in maps}
    for r in results:
        grouped[r.map_id].append(r)
    return grouped


def report(map_id: str, players: int, results: list[Result]) -> str:
    n = len(results)
    minutes = sorted(r.seconds / 60 for r in results)
    chaos = sum(r.winner == "chaos_agents" for r in results) / n
    margin = 1.96 * math.sqrt(max(chaos * (1 - chaos), 0.25 / n) / n)

    def mean(name: str) -> float:
        return statistics.fmean(getattr(r, name) for r in results)

    ok = (
        TARGET_MINUTES[0] <= statistics.fmean(minutes) <= TARGET_MINUTES[1]
        and TARGET_CHAOS_WINS[0] <= chaos <= TARGET_CHAOS_WINS[1]
    )
    first_kills = [r.first_kill for r in results if r.first_kill is not None]
    reasons = collections.Counter(r.reason for r in results)
    lava = sorted(s for r in results for s in r.meltdown_seconds)
    dry = sum(n_rooms == 0 for r in results for n_rooms in r.flooded_rooms)
    lines = [
        f"{map_id}, {players} players, {n} rounds: "
        f"{statistics.fmean(minutes):.1f} min on average "
        f"(p10 {minutes[n // 10]:.1f}, p90 {minutes[min(n - 1, n * 9 // 10)]:.1f}), "
        f"chaos wins {chaos:.0%} +-{margin:.0%}  [{'in' if ok else 'OUTSIDE'} target]",
        f"  per round: kills {mean('kills'):.1f}"
        + (f" (first after {statistics.median(first_kills):.0f} s)" if first_kills else "")
        + f", meetings {mean('meetings'):.1f} ({mean('body_reports'):.1f} bodies), "
        f"votes right {mean('right_votes'):.2f} / wrong {mean('wrong_votes'):.2f} "
        f"/ nobody {mean('no_votes'):.2f}, chat lines {mean('chat_lines'):.0f}",
        f"  tasks {mean('tasks'):.0f}, sabotages {mean('sabotages'):.1f}, "
        f"meltdowns {mean('meltdowns'):.2f} "
        f"({sum(r.meltdowns_solved for r in results)}/{sum(r.meltdowns for r in results)} solved), "
        f"stuck {mean('stuck'):.2f}",
        *(
            [
                f"  meltdowns last {statistics.median(lava):.0f} s (median, "
                f"p90 {lava[min(len(lava) - 1, len(lava) * 9 // 10)]:.0f} s), "
                f"{dry} of {len(lava)} without a flooded room"
            ]
            if lava
            else []
        ),
        "  " + ", ".join(f"{reason} {count / n:.0%}" for reason, count in reasons.most_common()),
    ]
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("--maps", default="", help="comma separated, default: all")
    parser.add_argument("--players", type=int, default=6)
    parser.add_argument("--rounds", type=int, default=40, help="per map")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--human", choices=["none", "afk", "sharp"], default="none")
    parser.add_argument("--dt", type=float, default=0.1, help="tick length, the server uses 0.05")
    parser.add_argument("--jobs", type=int, default=3)
    args = parser.parse_args()

    maps = [m for m in args.maps.split(",") if m] or sorted(get_map_registry())
    started = time.perf_counter()
    grouped = simulate(
        maps,
        args.players,
        args.rounds,
        seed=args.seed,
        human=args.human,
        dt=args.dt,
        jobs=max(1, min(3, args.jobs)),
    )
    for map_id in maps:
        print(report(map_id, args.players, grouped[map_id]))
    print(f"{args.rounds * len(maps)} rounds in {time.perf_counter() - started:.0f} s")


if __name__ == "__main__":
    main()
