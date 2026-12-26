"""Sabotage trigger / repair / tick controller.

Owns the Tier 2.7 object-binding logic and the per-tick cooldown decay.
Reads/writes the room-level state (`sabotages` dict, `pipeline_stability`,
`coffee_level`, `lights_off`, `comms_down`, `meeting_active_for`,
`triggered_sabotages_by_player`) through ``self._room``.

Public surface:
    - trigger(player_id, sabotage_id): chaos triggers a sabotage
    - blocker(player_id, sabotage_id): why a trigger would fail, or None
    - trigger_spots(sabotage_id) / repair_spots(sabotage_id): where to stand
    - repair(player_id, sabotage_id): any living player repairs lights_out,
      comms_outage, or holds a hotfix point of prod_meltdown
    - tick(dt): per-tick cooldown decay + active-flag refresh
    - has_typed_anchors(): Tier 2.7 gate for object-bound triggers
    - object_anchors_for(sab_def): positions for the public state hint UI
    - object_type_for_task(task_id): used by the tasks controller
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from app.game.balance import REPAIR_BUSY_SECONDS, SABOTAGE_BUSY_SECONDS
from app.game.controllers.meltdown import MELTDOWN_ID
from app.game.models import Phase
from app.game.runtime import GameRoomError, SabotageTrace
from app.game.sabotages import (
    MEETING_DURATION,
    SabotageDefinition,
    sabotage_by_id,
)
from app.game.tasks import (
    SABOTAGE_OBJECT_INTERACTION_RADIUS,
    SABOTAGE_PANEL_INTERACTION_RADIUS,
)

if TYPE_CHECKING:
    from app.game.game_room import GameRoom


class SabotagesController:
    def __init__(self, room: GameRoom) -> None:
        self._room = room

    # --- public API ----------------------------------------------------------

    def blocker(self, player_id: str, sabotage_id: str) -> GameRoomError | None:
        """The reason why this player cannot trigger this sabotage, or None."""
        room = self._room
        if room.phase is not Phase.PLAYING:
            return GameRoomError("WRONG_PHASE", "Sabotieren geht nur während der Runde.")
        player = room.players.get(player_id)
        if player is None:
            return GameRoomError("UNKNOWN_PLAYER", "Du bist nicht in diesem Raum.")
        if not player.is_alive:
            return GameRoomError("PLAYER_ELIMINATED", "Geister sabotieren nicht.")
        if player.team != "chaos_agents":
            return GameRoomError("NOT_CHAOS_AGENT", "Nur Chaos-Agenten können sabotieren.")
        sab = room.sabotages.get(sabotage_id)
        if sab is None:
            return GameRoomError("UNKNOWN_SABOTAGE", "Diese Sabotage gibt es nicht.")
        if sabotage_id == MELTDOWN_ID:
            if room.meltdown.active:
                return GameRoomError("MELTDOWN_ACTIVE", "Prod ist schon Lava.")
            if not room.meltdown.available:
                return GameRoomError("NO_PANEL", "Auf dieser Map gibt es keine Hotfix-Punkte.")
        if sab.cooldown_remaining > 0:
            return GameRoomError("SABOTAGE_ON_COOLDOWN", "Diese Sabotage lädt noch.")
        # Tier 2.5: while comms are down, no other sabotage can be triggered.
        # Comms-outage itself is exempt so chaos can chain it (and the repair
        # path runs through repair_sabotage anyway, not here).
        if room.comms_down and sabotage_id != "comms_outage":
            return GameRoomError("COMMS_DOWN", "Slack ist down. Keine weitere Sabotage möglich.")
        # Tier 2.7 (rework): chaos must stand at a task anchor whose
        # ``object_type`` matches the sabotage's ``trigger_object_types``. Same
        # physical spot as the matching release task: observers can't tell
        # sabotage from work. Maps with zero typed anchors fall back to the
        # legacy "trigger from anywhere" path so editor maps don't break.
        if self.has_typed_anchors() and not self._near_object(player, sab.definition):
            hint = self.hint_for(sab.definition)
            return GameRoomError("NOT_NEAR_OBJECT", f"Hier geht das nicht. Du brauchst: {hint}.")
        return None

    def trigger(self, player_id: str, sabotage_id: str) -> None:
        room = self._room
        blocker = self.blocker(player_id, sabotage_id)
        if blocker is not None:
            raise blocker
        sab = room.sabotages[sabotage_id]

        # Apply the effect.
        if sabotage_id == "ci_cd_red":
            room.pipeline_stability = max(0, room.pipeline_stability - 20)
        elif sabotage_id == "coffee_outage":
            room.coffee_level = 0
            # Tier 3.5: outage also halves every player's personal energy.
            for p in room.players.values():
                p.coffee_energy = min(p.coffee_energy, p.max_coffee * 0.4)
        elif sabotage_id == "mandatory_meeting":
            room.meeting_active_for = MEETING_DURATION
        elif sabotage_id == "merge_conflict_storm":
            room.pipeline_stability = max(0, room.pipeline_stability - 10)
        elif sabotage_id == "fake_customer_request":
            room.release_progress = max(0, room.release_progress - 15)
        elif sabotage_id == "flaky_tests":
            pass  # Effect lives entirely in incidents_increase.
        elif sabotage_id == "lights_out":
            room.lights_off = True
        elif sabotage_id == "comms_outage":
            room.comms_down = True
        elif sabotage_id == MELTDOWN_ID:
            room.meltdown.start()
        # Future sabotages: add here.

        if sab.definition.incidents_increase:
            room._apply_incidents_delta(sab.definition.incidents_increase)

        sab.cooldown_remaining = sab.definition.cooldown_seconds
        room.triggered_sabotages_by_player[player_id] = (
            room.triggered_sabotages_by_player.get(player_id, 0) + 1
        )

        room.last_sabotage = SabotageTrace(
            title=sab.definition.title,
            room_title=room._room_label_for(room.players[player_id].x, room.players[player_id].y),
            remaining_seconds=room.remaining_seconds,
        )

        # Bystanders see somebody working at a terminal, nothing more.
        room.mark_busy(player_id, SABOTAGE_BUSY_SECONDS)

        if sabotage_id == "ci_cd_red":
            room._emit_event("danger", "Die Pipeline ist rot. Niemand weiß warum.")
        elif sabotage_id == "coffee_outage":
            room._emit_event("warn", "Die Kaffeemaschine ist offline.")
        elif sabotage_id == "mandatory_meeting":
            room._emit_event("warn", "Ein Meeting ohne Agenda wurde gestartet.")
        elif sabotage_id == "merge_conflict_storm":
            room._emit_event("danger", "Merge-Konflikt-Apokalypse. Die Pipeline ringt um Luft.")
        elif sabotage_id == "fake_customer_request":
            room._emit_event("warn", "Eine kleine Kundenänderung. Scope explodiert.")
        elif sabotage_id == "flaky_tests":
            room._emit_event("warn", "Die Tests schlagen fehl, aber nur manchmal.")
        elif sabotage_id == "lights_out":
            room._emit_event("danger", "PagerDuty-Storm. Alle starren auf ihre Telefone.")
        elif sabotage_id == "comms_outage":
            room._emit_event("danger", "Slack ist down. Niemand kommuniziert.")

    def repair(self, player_id: str, sabotage_id: str) -> None:
        """Tier 2.4: a player at the matching sabotage panel clears the effect.

        One-shot interact (no hold) - Among Us classic uses a mini-puzzle, but
        for the MVP we keep the cost a positional one. The chaos agent has to
        physically reach the panel, which usually means crossing the map and
        risking detection.
        """
        room = self._room
        if sabotage_id == MELTDOWN_ID:
            room.meltdown.latch(player_id)
            return
        if room.phase not in (Phase.PLAYING, Phase.MEETING):
            raise GameRoomError(
                code="WRONG_PHASE", message="Reparieren geht nur während der Runde."
            )
        player = room.players.get(player_id)
        if player is None:
            raise GameRoomError(code="UNKNOWN_PLAYER", message="Du bist nicht in diesem Raum.")
        if not player.is_alive:
            raise GameRoomError(code="PLAYER_ELIMINATED", message="Geister reparieren nichts.")
        if sabotage_id not in room.sabotages:
            raise GameRoomError(code="UNKNOWN_SABOTAGE", message="Diese Sabotage gibt es nicht.")
        broken = {"lights_out": room.lights_off, "comms_outage": room.comms_down}
        if sabotage_id not in broken:
            raise GameRoomError(
                code="SABOTAGE_NOT_REPAIRABLE", message="Das lässt sich nicht am Panel reparieren."
            )
        if not broken[sabotage_id]:
            raise GameRoomError(code="SABOTAGE_NOT_ACTIVE", message="Hier ist nichts kaputt.")
        reach_sq = SABOTAGE_PANEL_INTERACTION_RADIUS * SABOTAGE_PANEL_INTERACTION_RADIUS
        if not any(
            (player.x - x) ** 2 + (player.y - y) ** 2 <= reach_sq
            for x, y in self.repair_spots(sabotage_id)
        ):
            raise GameRoomError(code="TOO_FAR", message="Geh näher an das Panel.")

        room.repairs_completed += 1
        room.mark_busy(player_id, REPAIR_BUSY_SECONDS)
        if sabotage_id == "lights_out":
            room.lights_off = False
            room._emit_event("info", f"{player.name} hat den PagerDuty-Storm beendet.")
        elif sabotage_id == "comms_outage":
            room.comms_down = False
            room._emit_event("info", f"{player.name} hat Slack wieder online gebracht.")

    def tick(self, dt: float) -> None:
        """Per-tick: decay cooldowns + recompute active flags for UI."""
        room = self._room
        for sab in room.sabotages.values():
            if sab.cooldown_remaining > 0:
                sab.cooldown_remaining = max(0.0, sab.cooldown_remaining - dt)
            # Recompute active flag for UI:
            if sab.definition.id == "coffee_outage":
                sab.active = room.coffee_level == 0
            elif sab.definition.id == "mandatory_meeting":
                sab.active = room.meeting_active_for > 0
            elif sab.definition.id == "lights_out":
                sab.active = room.lights_off
            elif sab.definition.id == "comms_outage":
                sab.active = room.comms_down
            elif sab.definition.id == MELTDOWN_ID:
                sab.active = room.meltdown.active
            else:
                sab.active = False
        if room.meeting_active_for > 0:
            room.meeting_active_for = max(0.0, room.meeting_active_for - dt)

    # --- helpers used by serializer + neighbouring controllers --------------

    def has_typed_anchors(self) -> bool:
        """True if the loaded map has at least one anchor with ``object_type``
        set. Used as the gate for Tier 2.7's themed-object sabotage binding -
        maps that haven't been ported yet fall back to the legacy "from
        anywhere" path so editor maps stay playable.

        Both legacy ``task_anchors`` and Tier-4 ``map_objects`` count.
        """
        return bool(self._room.layout.typed_anchors)

    def object_type_for_task(self, task_id: str) -> str | None:
        return self._room.layout.task_object_types.get(task_id)

    def hint_for(self, sab_def: SabotageDefinition) -> str:
        """What to look for and in which room of this map, for the UI."""
        name = sab_def.object_hint or "passendes Terminal"
        rooms = self._room.layout.trigger_rooms(sab_def.trigger_object_types)
        return f"{name} ({', '.join(rooms)})" if rooms else name

    def trigger_spots(self, sabotage_id: str) -> list[tuple[float, float]]:
        """Reachable standing points where the sabotage can be triggered."""
        return self.object_anchors_for(sabotage_by_id(sabotage_id))

    def repair_spots(self, sabotage_id: str) -> list[tuple[float, float]]:
        """Reachable standing points for a repair. Never empty for a
        repairable sabotage, empty for all others."""
        if sabotage_id == MELTDOWN_ID:
            return [h.spot for h in self._room.layout.hotfix_spots]
        return list(self._room.layout.repair_spots.get(sabotage_id, ()))

    def object_anchors_for(self, sab_def: SabotageDefinition) -> list[tuple[float, float]]:
        """Standing point at every anchor matching this sabotage's allowed
        types. Used by client-facing public state so the UI can show hints and
        decide button availability without needing the sabotages module."""
        return list(self._room.layout.trigger_spots(sab_def.trigger_object_types))

    # --- private -------------------------------------------------------------

    def _near_object(self, player, sab_def: SabotageDefinition) -> bool:
        """Tier 2.7 rework: True iff the player stands within reach of any
        anchor (legacy ``task_anchor`` or Tier-4 ``map_object``) whose
        ``object_type`` matches one of the sabotage's allowed trigger types.
        Same anchor as the corresponding release task: sabotage looks like
        normal terminal work to outsiders."""
        if not sab_def.trigger_object_types:
            return True  # legacy sabotages without binding (defensive default)
        r2 = SABOTAGE_OBJECT_INTERACTION_RADIUS * SABOTAGE_OBJECT_INTERACTION_RADIUS
        return any(
            (player.x - x) ** 2 + (player.y - y) ** 2 <= r2
            for a in self._room.layout.anchors_for(sab_def.trigger_object_types)
            for x, y in (a.spot, a.center)
        )
