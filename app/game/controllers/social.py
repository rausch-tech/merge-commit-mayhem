"""Social controller: chat, emotes and the "busy at a terminal" signal.

Used by humans (through the WS handlers) and bots alike. Chat messages are
queued with their recipients fixed at post time, the WS layer drains the queue
after every handler and once per tick, just like mini-game events.

Public surface:
    - post_chat(player_id, text) -> ChatEntry | None
    - drain_chat() -> list[ChatEntry]
    - chat_history_for(player_id) -> list[ChatEntry]
    - send_emote(player_id, emote) / emote_for(player_id)
    - mark_busy(player_id, seconds) / is_busy(player_id)
    - tick(dt)
"""

from __future__ import annotations

import collections
import time
from typing import TYPE_CHECKING, Final

from app.game.balance import CHAT_MAX_LENGTH, CHAT_MIN_INTERVAL, EMOTE_SECONDS
from app.game.models import RUNNING_PHASES, Phase
from app.game.runtime import ChatEntry, GameRoomError

if TYPE_CHECKING:
    from app.game.game_room import GameRoom

EMOTES: Final[tuple[str, ...]] = ("thumbs_up", "thumbs_down", "sus", "coffee", "fire", "help")

_HISTORY_LENGTH: Final[int] = 50


class SocialController:
    def __init__(self, room: GameRoom) -> None:
        self._room = room
        self._next_chat_seq = 1
        self._pending_chat: list[ChatEntry] = []
        self._history: collections.deque[ChatEntry] = collections.deque(maxlen=_HISTORY_LENGTH)
        self._last_chat_at: dict[str, float] = {}
        self._emotes: dict[str, tuple[str, float]] = {}
        self._busy_for: dict[str, float] = {}

    def reset_signals(self) -> None:
        self._emotes.clear()
        self._busy_for.clear()

    def reset_round(self) -> None:
        self.reset_signals()
        self._history.clear()

    def forget_player(self, player_id: str) -> None:
        self._emotes.pop(player_id, None)
        self._busy_for.pop(player_id, None)
        self._last_chat_at.pop(player_id, None)

    # --- chat ------------------------------------------------------------------

    def post_chat(self, player_id: str, text: str) -> ChatEntry | None:
        """Queue a message. Returns None for blank text. The dead only reach
        the dead, except in ENDED where everyone is back in the same channel."""
        room = self._room
        player = room.players.get(player_id)
        if player is None or not player.is_connected:
            raise GameRoomError(code="UNKNOWN_PLAYER", message="Du bist nicht in diesem Raum.")
        is_ghost = not player.is_alive and room.phase in RUNNING_PHASES
        if room.phase in (Phase.PLAYING, Phase.VERDICT) and not is_ghost:
            raise GameRoomError(
                code="CHAT_NOT_ALLOWED", message="Chat gibt es nur im Meeting und in der Lobby."
            )
        clean = clean_text(text)[:CHAT_MAX_LENGTH].rstrip()
        if not clean:
            return None
        # Bots pace themselves in game time, simulations run faster than the clock.
        if not player.is_bot:
            now = time.monotonic()
            if now - self._last_chat_at.get(player_id, -CHAT_MIN_INTERVAL) < CHAT_MIN_INTERVAL:
                raise GameRoomError(
                    code="CHAT_RATE_LIMIT", message="Langsam. Eine Nachricht pro Sekunde."
                )
            self._last_chat_at[player_id] = now
        entry = ChatEntry(
            seq=self._next_chat_seq,
            player_id=player.id,
            name=player.name,
            color=player.color,
            text=clean,
            is_ghost=is_ghost,
            is_bot=player.is_bot,
            recipient_ids=frozenset(
                p.id for p in room.players.values() if not is_ghost or not p.is_alive
            ),
        )
        self._next_chat_seq += 1
        self._pending_chat.append(entry)
        self._history.append(entry)
        return entry

    def drain_chat(self) -> list[ChatEntry]:
        entries, self._pending_chat = self._pending_chat, []
        return entries

    def chat_history_for(self, player_id: str) -> list[ChatEntry]:
        """Messages this player already received, for a reconnecting client."""
        return [e for e in self._history if player_id in e.recipient_ids]

    # --- emotes ----------------------------------------------------------------

    def send_emote(self, player_id: str, emote: str) -> None:
        room = self._room
        if room.phase is not Phase.PLAYING:
            raise GameRoomError(code="WRONG_PHASE", message="Emotes gehen nur während der Runde.")
        player = room.players.get(player_id)
        if player is None or not player.is_connected:
            raise GameRoomError(code="UNKNOWN_PLAYER", message="Du bist nicht in diesem Raum.")
        if not player.is_alive:
            raise GameRoomError(code="PLAYER_ELIMINATED", message="Geister winken nicht.")
        if emote not in EMOTES:
            raise GameRoomError(code="UNKNOWN_EMOTE", message="Dieses Emote gibt es nicht.")
        self._emotes[player_id] = (emote, EMOTE_SECONDS)

    def emote_for(self, player_id: str) -> str | None:
        entry = self._emotes.get(player_id)
        return entry[0] if entry is not None else None

    # --- busy ------------------------------------------------------------------

    def mark_busy(self, player_id: str, seconds: float) -> None:
        """Show the player as working for a while. Walking away ends it."""
        self._busy_for[player_id] = max(seconds, self._busy_for.get(player_id, 0.0))

    def clear_busy(self, player_id: str) -> None:
        self._busy_for.pop(player_id, None)

    def busy_ids(self) -> list[str]:
        """Players marked busy by ``mark_busy``, without real task work."""
        return list(self._busy_for)

    def is_busy(self, player_id: str) -> bool:
        room = self._room
        return (
            player_id in self._busy_for
            or player_id in room.active_mini_games
            or any(player_id in t.per_player_progress for t in room.tasks.values())
        )

    # --- tick ------------------------------------------------------------------

    def tick(self, dt: float) -> None:
        for player_id, (emote, left) in list(self._emotes.items()):
            if left - dt <= 0:
                del self._emotes[player_id]
            else:
                self._emotes[player_id] = (emote, left - dt)
        for player_id, left in list(self._busy_for.items()):
            if left - dt <= 0:
                del self._busy_for[player_id]
            else:
                self._busy_for[player_id] = left - dt


def clean_text(text: str) -> str:
    """Collapse whitespace and drop control and invisible formatting characters
    (including bidi overrides, which could disguise names and messages)."""
    return " ".join("".join(ch if ch.isprintable() else " " for ch in text).split())
