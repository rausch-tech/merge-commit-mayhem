"""Meeting controller: emergency meetings, voting, take-downs, body reports.

Bundles every player action that can either trigger a meeting (chaos
take-down → body → reporter call, war-room emergency call) or happen
inside one (vote, skip, the auto-resolve when the timer or unanimous-
vote condition fires). Lives together because the data flow is one
linear pipeline: take-down spawns a Body → another player reports it →
phase flips to MEETING → votes accumulate → resolve eliminates a
player and flips to VERDICT, a short pause before PLAYING goes on.

Public surface:
    - apply_takedown(killer_id, target_id) -> Body
    - apply_report_body(reporter_id, body_id, rng=None)
    - call_emergency_meeting(requesting_player_id, rng=None)
    - begin_meeting(caller_id, title, body, consume_quota): shared
      PLAYING -> MEETING transition, also used by the Scrum-Master
      'standup' ability
    - cast_vote(voter_id, target_id)
    - skip_vote(voter_id)
    - resolve_meeting() -> eliminated player id or None
    - tick_verdict(dt): VERDICT -> PLAYING, or ENDED
    - all_alive_voted()
    - aggregate_vote_counts()
    - snapshot_context(reporter_id, body)
    - ensure_no_meltdown() raises MELTDOWN_ACTIVE
"""

from __future__ import annotations

import random
import uuid
from typing import TYPE_CHECKING

from app.game.balance import (
    MEETING_DURATION_SECONDS,
    REPORT_RADIUS,
    TAKEDOWN_COOLDOWN,
    TAKEDOWN_COOLDOWN_FLOOR,
    TAKEDOWN_RADIUS,
    VERDICT_SECONDS,
)
from app.game.models import InputState, Phase
from app.game.runtime import Body, GameRoomError
from app.game.vision import can_see
from app.game.voting import SKIP_TARGET
from app.game.voting import tally as _tally_votes
from app.protocol import (
    MeetingAlive,
    MeetingBody,
    MeetingContext,
    MeetingRecentEvent,
)

if TYPE_CHECKING:
    from app.game.game_room import GameRoom


_MEETING_TITLES = [
    "Wer hat auf main gepusht?",
    "Warum sind die Tests rot?",
    "Wieso ist der Kunde im Sprint?",
    "Wer hat den KI-Agenten unbeaufsichtigt gelassen?",
    "Wer hat den Coffee Token verbraucht?",
]


class MeetingController:
    def __init__(self, room: GameRoom) -> None:
        self._room = room

    # --- take-down + body-report --------------------------------------------

    def apply_takedown(self, killer_id: str, target_id: str) -> Body:
        """Eliminate the target via stealth take-down. Authoritative.
        No event emission - a take-down must not leak to the public feed."""
        room = self._room
        if room.phase is not Phase.PLAYING:
            raise GameRoomError(
                code="WRONG_PHASE", message="Take-Downs gehen nur während der Runde."
            )
        killer = room.players.get(killer_id)
        if killer is None or not killer.is_connected:
            raise GameRoomError(code="UNKNOWN_PLAYER", message="Du bist nicht in diesem Raum.")
        if not killer.is_alive:
            raise GameRoomError(code="PLAYER_ELIMINATED", message="Geister schalten niemanden aus.")
        if killer.team != "chaos_agents":
            raise GameRoomError(
                code="NOT_CHAOS_AGENT", message="Take-Downs sind Chaos-Agenten vorbehalten."
            )
        target = room.players.get(target_id)
        if target is None:
            raise GameRoomError(code="UNKNOWN_TARGET", message="Ziel nicht im Raum.")
        if not target.is_connected:
            raise GameRoomError(code="UNKNOWN_TARGET", message="Ziel nicht verbunden.")
        if target_id == killer_id:
            raise GameRoomError(
                code="INVALID_TARGET", message="Dich selbst auszuschalten bringt nichts."
            )
        if target.team == "chaos_agents":
            raise GameRoomError(
                code="INVALID_TARGET",
                message="Chaos-Agenten schalten sich nicht gegenseitig aus.",
            )
        if not target.is_alive and target_id in room.known_dead:
            raise GameRoomError(code="TARGET_ELIMINATED", message="Ziel ist bereits ausgeschaltet.")
        # An undiscovered death must read like "not here". The walls count too:
        # two players leaning on opposite sides of one are within the radius.
        in_reach = can_see(
            (killer.x, killer.y), (target.x, target.y), TAKEDOWN_RADIUS, room.layout.sight_walls
        )
        if not target.is_alive or not in_reach:
            raise GameRoomError(code="OUT_OF_RANGE", message="Ziel ist zu weit weg.")
        if room.takedown_cooldowns.get(killer_id, 0.0) > 0:
            raise GameRoomError(code="TAKEDOWN_ON_COOLDOWN", message="Take-Down auf Cooldown.")

        # Snapshot the victim's position before any state mutation.
        body = Body(
            id=uuid.uuid4().hex,
            x=target.x,
            y=target.y,
            victim_player_id=target.id,
            victim_name=target.name,
            color=target.color,
        )
        target.is_alive = False
        target.input_state = InputState()
        room._release_task_holds(target_id)
        room.kills += 1
        # Tier 3.1: a take-down victim drops their mini-game (and the modal
        # snaps shut on the client when the framework forwards 'killed').
        if target_id in room.active_mini_games:
            room._mini_games.cancel(target_id, "killed")
        room.bodies[body.id] = body
        room.takedown_cooldowns[killer_id] = TAKEDOWN_COOLDOWN
        return body

    def apply_report_body(self, reporter_id: str, body_id: str, rng=None) -> None:
        """Reporter discovers a body. Triggers a meeting that bypasses the
        war-room requirement and the per-round emergency meeting quota."""
        room = self._room
        if room.phase is not Phase.PLAYING:
            raise GameRoomError(code="WRONG_PHASE", message="Melden geht nur während der Runde.")
        reporter = room.players.get(reporter_id)
        if reporter is None or not reporter.is_connected:
            raise GameRoomError(code="UNKNOWN_PLAYER", message="Du bist nicht in diesem Raum.")
        if not reporter.is_alive:
            raise GameRoomError(code="PLAYER_ELIMINATED", message="Geister können nichts melden.")
        body = room.bodies.get(body_id)
        if body is None:
            raise GameRoomError(code="UNKNOWN_BODY", message="Hier liegt niemand mehr.")
        dx = reporter.x - body.x
        dy = reporter.y - body.y
        if (dx * dx + dy * dy) > (REPORT_RADIUS * REPORT_RADIUS):
            raise GameRoomError(code="OUT_OF_RANGE", message="Die Leiche ist zu weit weg.")

        room._emit_event(
            "danger",
            f"{reporter.name} hat eine Leiche gefunden: {body.victim_name}.",
        )
        room.meltdown.stop("Leichenfund. Prod wurde notfallmäßig zurückgerollt.")

        # Direct transition into MEETING. Bypass war-room + meeting quota.
        self.begin_meeting(
            caller_id=reporter_id,
            title=f"Leichenfund: {body.victim_name}",
            body=body,
            consume_quota=False,
        )

    # --- emergency meetings --------------------------------------------------

    def call_emergency_meeting(
        self,
        requesting_player_id: str,
        rng: random.Random | None = None,
    ) -> None:
        room = self._room
        if room.phase is not Phase.PLAYING:
            raise GameRoomError(code="WRONG_PHASE", message="Meetings gehen nur während der Runde.")
        player = room.players.get(requesting_player_id)
        if player is None:
            raise GameRoomError(code="UNKNOWN_PLAYER", message="Du bist nicht in diesem Raum.")
        if not player.is_alive:
            raise GameRoomError(
                code="PLAYER_ELIMINATED", message="Geister berufen keine Meetings ein."
            )
        self.ensure_no_meltdown()
        if not room._is_in_war_room(player):
            raise GameRoomError(
                code="NOT_IN_WAR_ROOM",
                message="Meetings lassen sich nur im War Room einberufen.",
            )
        if not room.players_with_meeting_left.get(requesting_player_id, False):
            raise GameRoomError(
                code="NO_MEETING_LEFT",
                message="Dein Meeting für diese Runde ist schon verbraucht.",
            )

        r = rng or random.SystemRandom()
        self.begin_meeting(
            caller_id=requesting_player_id,
            title=r.choice(_MEETING_TITLES),
            body=None,
            consume_quota=True,
        )

    def ensure_no_meltdown(self) -> None:
        if self._room.meltdown.active:
            raise GameRoomError(
                code="MELTDOWN_ACTIVE", message="Prod ist Lava. Erst löschen, dann reden."
            )

    # --- voting --------------------------------------------------------------

    def cast_vote(self, voter_id: str, target_id: str) -> None:
        room = self._room
        if room.phase is not Phase.MEETING:
            raise GameRoomError(code="WRONG_PHASE", message="Gerade läuft kein Meeting.")
        voter = room.players.get(voter_id)
        if voter is None or not voter.is_alive:
            raise GameRoomError(code="CANNOT_VOTE", message="Nur Lebende stimmen ab.")
        target = room.players.get(target_id)
        if target is None or not target.is_alive:
            raise GameRoomError(code="INVALID_TARGET", message="Diese Person steht nicht zur Wahl.")
        room.votes[voter_id] = target_id

    def skip_vote(self, voter_id: str) -> None:
        room = self._room
        if room.phase is not Phase.MEETING:
            raise GameRoomError(code="WRONG_PHASE", message="Gerade läuft kein Meeting.")
        voter = room.players.get(voter_id)
        if voter is None or not voter.is_alive:
            raise GameRoomError(code="CANNOT_VOTE", message="Nur Lebende stimmen ab.")
        room.votes[voter_id] = SKIP_TARGET

    def all_alive_voted(self) -> bool:
        """True once nobody is left to wait for. Somebody who dropped out does
        not hold up the others, but a vote already cast still counts. Without
        any vote (everybody lost the connection at once) the timer decides."""
        room = self._room
        if not room.votes:
            return False
        return all(
            pid in room.votes for pid in self._living_player_ids() if room.players[pid].is_connected
        )

    def aggregate_vote_counts(self) -> dict[str, int]:
        """Return {target_id: count} aggregating cast votes; SKIP_TARGET stays as ''."""
        counts: dict[str, int] = {}
        for target in self._room.votes.values():
            counts[target] = counts.get(target, 0) + 1
        return counts

    def resolve_meeting(self) -> str | None:
        """Tally votes, eliminate the loser if any, start the verdict pause.
        Returns the eliminated player_id or None."""
        room = self._room
        eliminated_id = _tally_votes(room.votes)
        # Compute extra fields the client needs in voting_result.
        counts: dict[str, int] = {}
        for target in room.votes.values():
            counts[target] = counts.get(target, 0) + 1
        max_count = max(counts.values()) if counts else 0
        winners = [t for t, c in counts.items() if c == max_count]
        skip_won = (eliminated_id is None) and (
            counts.get(SKIP_TARGET, 0) == max_count and max_count > 0
        )
        named_tie = (
            eliminated_id is None and len(winners) > 1 and all(w != SKIP_TARGET for w in winners)
        )

        was_chaos = False
        removed_name = ""
        last_words = ""
        if eliminated_id and eliminated_id in room.players:
            room.players[eliminated_id].is_alive = False
            room.known_dead.add(eliminated_id)
            room.voted_out_ids.append(eliminated_id)
            was_chaos = room.players[eliminated_id].team == "chaos_agents"
            removed_name = room.players[eliminated_id].name
            # Tier 3.6.5: AI-flavored "last words" - only when someone is
            # actually eliminated. Skipped + tied votes get an empty string
            # so the client doesn't render a misleading parting line.
            from app.game.ai_flavor import flavor_last_words

            last_words = flavor_last_words(was_chaos=was_chaos)

        room.last_voting_result = {
            "removed_player_id": eliminated_id or "",
            "removed_player_name": removed_name,
            "was_chaos_agent": was_chaos,
            "tie": named_tie,
            "skipped": skip_won,
            "last_words": last_words,
        }

        # Emit a public, role-neutral event. The text MUST NOT depend on
        # was_chaos - doing so would leak role info to spectators.
        if eliminated_id:
            room._emit_event("info", f"{removed_name} wurde aus dem Team entfernt.")
        elif named_tie:
            room._emit_event("warn", "Patt. Niemand wurde entfernt.")
        elif skip_won:
            room._emit_event("info", "Niemand wurde entfernt.")

        # Reset meeting state. PLAYING goes on after the pause.
        room.meeting_remaining_seconds = 0.0
        room.meeting_caller_id = None
        room.meeting_title = ""
        room.votes = {}
        for chaos_id, cooldown in room.takedown_cooldowns.items():
            room.takedown_cooldowns[chaos_id] = max(cooldown, TAKEDOWN_COOLDOWN_FLOOR)
        room.phase = Phase.VERDICT
        room.verdict_remaining_seconds = VERDICT_SECONDS
        room._bots.end_meeting()
        return eliminated_id

    def tick_verdict(self, dt: float) -> None:
        room = self._room
        room.verdict_remaining_seconds = max(0.0, room.verdict_remaining_seconds - dt)
        if room.verdict_remaining_seconds <= 0:
            room.phase = Phase.PLAYING
            room._check_win_conditions()  # the vote may have decided the round

    # --- meeting context snapshot (Tier 3.6) --------------------------------

    def snapshot_context(self, reporter_id: str | None, body: Body | None) -> None:
        """Capture context for the meeting overlay. Hints, never proofs - list
        of recent events, body location, reporter name, approximate death
        window. The client renders this verbatim."""
        room = self._room
        reporter_name = ""
        if reporter_id and reporter_id in room.players:
            reporter_name = room.players[reporter_id].name

        recent = [
            MeetingRecentEvent(severity=e.severity, message=e.message, seq=e.seq)
            for e in list(room.events)[-6:]
        ]

        body_block: MeetingBody | None = None
        if body is not None:
            body_block = MeetingBody(
                victim_name=body.victim_name,
                x=round(body.x, 1),
                y=round(body.y, 1),
                room=self._room_label_for(body.x, body.y),
            )

        room.meeting_context = MeetingContext(
            reporter_name=reporter_name,
            body=body_block,
            recent_events=recent,
            alive=[MeetingAlive(id=p.id, name=p.name) for p in room.players.values() if p.is_alive],
        )

    # --- shared transition ---------------------------------------------------

    def begin_meeting(
        self,
        caller_id: str,
        title: str,
        body: Body | None,
        consume_quota: bool,
    ) -> None:
        """Shared transition: PLAYING -> MEETING. Gathers the living in the war
        room, makes all deaths public and removes the bodies, resets task
        holds, cancels all mini-games, snapshots discussion context. Used by
        emergency meetings, body reports, and the Scrum-Master 'standup'
        ability."""
        room = self._room
        if consume_quota:
            room.players_with_meeting_left[caller_id] = False
        room.meeting_caller_id = caller_id
        room.meeting_remaining_seconds = MEETING_DURATION_SECONDS
        room.votes = {}
        room.meeting_title = title
        room.phase = Phase.MEETING
        # Cancel ongoing task holds - frozen during meeting.
        for task in room.tasks.values():
            task.per_player_progress = {}
            if task.status == "in_progress":
                task.status = "available"
        # Tier 3.1: end any active mini-games - modals snap shut as players
        # are pulled into the meeting overlay.
        room._mini_games.cancel_all("meeting_started")
        room.known_dead.update(p.id for p in room.players.values() if not p.is_alive)
        room._tasks_ctl.credit_hidden_work()
        room.bodies.clear()
        room.social.reset_signals()
        living = [p for p in room.players.values() if p.is_alive]
        circle = room.layout.meeting_positions(len(living))
        for player, (x, y) in zip(living, circle, strict=True):
            player.x, player.y = x, y
            player.input_state = InputState()
        # Tier 3.6: meeting context snapshot.
        self.snapshot_context(reporter_id=caller_id, body=body)

    def _living_player_ids(self) -> list[str]:
        return [pid for pid, p in self._room.players.items() if p.is_alive]

    def _room_label_for(self, x: float, y: float) -> str:
        """Best-effort lookup of which room a coordinate falls in. Used by
        meeting context so the body's location is human-friendly ('Server
        Room' instead of '(800, 2400)')."""
        for room in self._room.map.rooms:
            if room.x <= x <= room.x + room.width and room.y <= y <= room.y + room.height:
                return room.title
        return "irgendwo"
