"""Hand-built situations for the bot tests: who is where, who is what."""

from __future__ import annotations

import random

from app.game.bots.senses import near
from app.game.bots.state import BotState
from app.game.game_map import get_map_registry
from app.game.game_room import GameRoom
from app.game.models import Player
from app.game.runtime import Body
from app.game.vision import Point

DT = 0.05


def make_room(
    *,
    bots: int = 1,
    humans: int = 5,
    chaos: tuple[str, ...] = ("Mensch1",),
    map_id: str = "default",
    seed: int = 1,
) -> GameRoom:
    """A running round. Everybody is a developer except the players named in
    ``chaos`` (Mensch1.., Bot1..). Humans never move on their own."""
    room = GameRoom(code="TEST")
    host = room.add_player("Mensch1") if humans else room._bots.add_bot(name="Bot1")
    for i in range(2, humans + 1):
        room.add_player(f"Mensch{i}")
    for i in range(1 if humans else 2, bots + 1):
        room._bots.add_bot(name=f"Bot{i}")
    room.set_map(host.id, map_id, get_map_registry())
    room._bots.rng.seed(seed)
    room.start(host.id, rng=random.Random(seed), demo=len(room.players) < 4)
    room.takedown_cooldowns = {}
    for player in room.players.values():
        if player.name in chaos:
            player.team, player.role = "chaos_agents", "rogue_consultant"
            room.takedown_cooldowns[player.id] = 0.0
        else:
            player.team, player.role = "release_team", "developer"
    return room


def named(room: GameRoom, name: str) -> Player:
    return next(p for p in room.players.values() if p.name == name)


def brain(room: GameRoom, name: str = "Bot1") -> BotState:
    """The state of a bot, with the round already set up."""
    if room._bots._round_marker is not room.tasks:
        room._bots._begin_round()
    state = room._bots.state_for(named(room, name).id)
    assert state is not None
    return state


def put(room: GameRoom, name: str, spot: Point) -> Player:
    player = named(room, name)
    player.x, player.y = spot
    return player


def centre(room: GameRoom, room_id: str) -> Point:
    index = [a.id for a in room.layout.areas].index(room_id)
    return room._bots.nav.room_centers[index]


def spread_out(room: GameRoom, *names: str, away_from: Point) -> None:
    """Everybody named goes to some place far away from ``away_from``."""
    far = [c for c in room._bots.nav.room_centers if not near(c, away_from, 1300)]
    for i, name in enumerate(names):
        put(room, name, far[i % len(far)])


def beside(room: GameRoom, spot: Point, distance: float) -> Point:
    """A free place at roughly this distance, in plain sight of ``spot``."""
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (0.7, 0.7), (-0.7, 0.7), (0.7, -0.7)):
        p = (spot[0] + dx * distance, spot[1] + dy * distance)
        if room.layout.is_free(*p) and room._bots.nav.walkable_line(spot, p):
            return p
    raise AssertionError(f"no free place {distance} px from {spot}")


def look(room: GameRoom, name: str = "Bot1", at: float = 0.0) -> BotState:
    """Let one bot look around once, at round second ``at``."""
    bot = brain(room, name)
    bot.senses.refresh(at)
    bot.memory.observe(bot.senses, [v.spot for v in room.layout.vents.values()], room.tasks)
    return bot


def lay_body(room: GameRoom, victim: str, spot: Point) -> Body:
    player = named(room, victim)
    player.is_alive = False
    body = Body(
        id=f"body-{victim}",
        x=spot[0],
        y=spot[1],
        color=player.color,
        victim_player_id=player.id,
        victim_name=victim,
    )
    room.bodies[body.id] = body
    return body


def run(room: GameRoom, seconds: float, dt: float = DT) -> None:
    for _ in range(round(seconds / dt)):
        room.tick(dt)
