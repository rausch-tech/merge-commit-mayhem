from typing import (
    Annotated,
    Any,
    Literal,
)

from pydantic import BaseModel, ConfigDict, Discriminator, Field
from pydantic.alias_generators import to_camel
from pydantic_core import to_json


def _camel_config() -> ConfigDict:
    return ConfigDict(
        alias_generator=to_camel,
        populate_by_name=True,
        extra="ignore",
    )


# --- incoming payloads ------------------------------------------------------


class JoinRoomPayload(BaseModel):
    model_config = _camel_config()
    room_code: str
    player_name: str


class StartGamePayload(BaseModel):
    model_config = _camel_config()
    demo: bool = False


class PlayerInputPayload(BaseModel):
    model_config = _camel_config()
    up: bool = False
    down: bool = False
    left: bool = False
    right: bool = False
    # Counts up with every input, comes back in private_state.me.
    seq: int = Field(default=0, ge=0)


class JoinRoom(BaseModel):
    model_config = _camel_config()
    type: Literal["join_room"]
    payload: JoinRoomPayload


class StartGame(BaseModel):
    model_config = _camel_config()
    type: Literal["start_game"]
    payload: StartGamePayload = Field(default_factory=StartGamePayload)


class PlayerInput(BaseModel):
    model_config = _camel_config()
    type: Literal["player_input"]
    payload: PlayerInputPayload


class TaskHoldStartPayload(BaseModel):
    model_config = _camel_config()
    task_id: str


class TaskHoldStopPayload(BaseModel):
    model_config = _camel_config()
    task_id: str


class TriggerSabotagePayload(BaseModel):
    model_config = _camel_config()
    sabotage_id: str


class ReturnToLobbyPayload(BaseModel):
    model_config = _camel_config()


class TaskHoldStart(BaseModel):
    model_config = _camel_config()
    type: Literal["task_hold_start"]
    payload: TaskHoldStartPayload


class TaskHoldStop(BaseModel):
    model_config = _camel_config()
    type: Literal["task_hold_stop"]
    payload: TaskHoldStopPayload


class TriggerSabotage(BaseModel):
    model_config = _camel_config()
    type: Literal["trigger_sabotage"]
    payload: TriggerSabotagePayload


class ReturnToLobby(BaseModel):
    model_config = _camel_config()
    type: Literal["return_to_lobby"]
    payload: ReturnToLobbyPayload = Field(default_factory=ReturnToLobbyPayload)


class CallEmergencyMeetingPayload(BaseModel):
    model_config = _camel_config()


class CastVotePayload(BaseModel):
    model_config = _camel_config()
    target_player_id: str


class SkipVotePayload(BaseModel):
    model_config = _camel_config()


class CallEmergencyMeeting(BaseModel):
    model_config = _camel_config()
    type: Literal["call_emergency_meeting"]
    payload: CallEmergencyMeetingPayload = Field(default_factory=CallEmergencyMeetingPayload)


class CastVote(BaseModel):
    model_config = _camel_config()
    type: Literal["cast_vote"]
    payload: CastVotePayload


class SkipVote(BaseModel):
    model_config = _camel_config()
    type: Literal["skip_vote"]
    payload: SkipVotePayload = Field(default_factory=SkipVotePayload)


class RejoinPayload(BaseModel):
    model_config = _camel_config()
    room_code: str
    player_id: str
    # Optional here, so that a client without one gets REJOIN_NOT_AVAILABLE
    # like for an unknown player instead of a validation error.
    rejoin_token: str | None = None


class Rejoin(BaseModel):
    model_config = _camel_config()
    type: Literal["rejoin"]
    payload: RejoinPayload


class TriggerTakedownPayload(BaseModel):
    model_config = _camel_config()
    target_player_id: str


class TriggerTakedown(BaseModel):
    model_config = _camel_config()
    type: Literal["trigger_takedown"]
    payload: TriggerTakedownPayload


class ReportBodyPayload(BaseModel):
    model_config = _camel_config()
    body_id: str


class ReportBody(BaseModel):
    model_config = _camel_config()
    type: Literal["report_body"]
    payload: ReportBodyPayload


class SelectMapPayload(BaseModel):
    model_config = _camel_config()
    map_id: str


class SelectMap(BaseModel):
    model_config = _camel_config()
    type: Literal["select_map"]
    payload: SelectMapPayload


class LeaveRoomPayload(BaseModel):
    model_config = _camel_config()


class LeaveRoom(BaseModel):
    model_config = _camel_config()
    type: Literal["leave_room"]
    payload: LeaveRoomPayload = Field(default_factory=LeaveRoomPayload)


class AbortRoundPayload(BaseModel):
    model_config = _camel_config()


class AbortRound(BaseModel):
    model_config = _camel_config()
    type: Literal["abort_round"]
    payload: AbortRoundPayload = Field(default_factory=AbortRoundPayload)


class RepairSabotagePayload(BaseModel):
    model_config = _camel_config()
    sabotage_id: str


class RepairSabotage(BaseModel):
    model_config = _camel_config()
    type: Literal["repair_sabotage"]
    payload: RepairSabotagePayload


class UseVentPayload(BaseModel):
    model_config = _camel_config()
    target_vent_id: str


class UseVent(BaseModel):
    model_config = _camel_config()
    type: Literal["use_vent"]
    payload: UseVentPayload


class MiniGameInputPayload(BaseModel):
    model_config = _camel_config()
    action: str
    params: dict[str, Any] = Field(default_factory=dict)


class MiniGameInput(BaseModel):
    model_config = _camel_config()
    type: Literal["mini_game_input"]
    payload: MiniGameInputPayload


# --- Tier 3.5: lobby role preference + role ability --------------------------


class SetPreferredRolePayload(BaseModel):
    model_config = _camel_config()
    # None = "egal", any other value must be a valid release-team role id
    # (chaos preference is silently ignored server-side anyway).
    role: str | None = None


class SetPreferredRole(BaseModel):
    model_config = _camel_config()
    type: Literal["set_preferred_role"]
    payload: SetPreferredRolePayload


class UseAbilityPayload(BaseModel):
    model_config = _camel_config()


class UseAbility(BaseModel):
    model_config = _camel_config()
    type: Literal["use_ability"]
    payload: UseAbilityPayload = Field(default_factory=UseAbilityPayload)


# --- Tier 3.9.2: AI-NPC lobby controls --------------------------------------


class AddBotPayload(BaseModel):
    """Optional `name` lets the host pre-name the bot; default picks the
    next free curated name. Empty payload is the common path."""

    model_config = _camel_config()
    name: str | None = None


class AddBot(BaseModel):
    model_config = _camel_config()
    type: Literal["add_bot"]
    payload: AddBotPayload = Field(default_factory=AddBotPayload)


class RemoveBotPayload(BaseModel):
    model_config = _camel_config()
    bot_id: str


class RemoveBot(BaseModel):
    model_config = _camel_config()
    type: Literal["remove_bot"]
    payload: RemoveBotPayload


# --- chat + emotes ------------------------------------------------------------


class SendChatPayload(BaseModel):
    model_config = _camel_config()
    text: str


class SendChat(BaseModel):
    model_config = _camel_config()
    type: Literal["send_chat"]
    payload: SendChatPayload


class SendEmotePayload(BaseModel):
    model_config = _camel_config()
    emote: str


class SendEmote(BaseModel):
    model_config = _camel_config()
    type: Literal["send_emote"]
    payload: SendEmotePayload


IncomingMessage = Annotated[
    JoinRoom
    | Rejoin
    | StartGame
    | PlayerInput
    | TaskHoldStart
    | TaskHoldStop
    | TriggerSabotage
    | ReturnToLobby
    | CallEmergencyMeeting
    | CastVote
    | SkipVote
    | TriggerTakedown
    | ReportBody
    | SelectMap
    | LeaveRoom
    | AbortRound
    | RepairSabotage
    | UseVent
    | MiniGameInput
    | SetPreferredRole
    | UseAbility
    | AddBot
    | RemoveBot
    | SendChat
    | SendEmote,
    Discriminator("type"),
]


class _IncomingEnvelope(BaseModel):
    """Wrapper to trigger Pydantic's discriminated-union validation."""

    model_config = _camel_config()
    root: IncomingMessage


def parse_incoming(raw: dict[str, Any]) -> IncomingMessage:
    # Pydantic resolves the discriminated union from the raw dict - mypy
    # can't follow that flow through ``_IncomingEnvelope``, so suppress the
    # arg-type complaint here. Round-trip behaviour is covered by
    # tests/test_protocol.py.
    return _IncomingEnvelope(root=raw).root  # type: ignore[arg-type]


# --- outgoing messages ------------------------------------------------------


class RoomJoinedMsg(BaseModel):
    model_config = _camel_config()
    room_code: str
    player_id: str
    is_host: bool
    # The only message that ever carries it, and only to its owner.
    rejoin_token: str
    # A language model reads the meeting chat, so that bots can answer.
    bot_chat_model: bool = False
    # plus "map", see encode()


class LobbyStateMsg(BaseModel):
    model_config = _camel_config()
    room_code: str
    players: list[dict[str, Any]]
    available_maps: list[dict[str, Any]] = Field(default_factory=list)
    selected_map_id: str = ""
    # plus "map" if this client does not have it yet, see encode()


class MeetingBody(BaseModel):
    model_config = _camel_config()
    victim_name: str
    x: float
    y: float
    room: str


class MeetingRecentEvent(BaseModel):
    model_config = _camel_config()
    severity: str
    message: str
    seq: int


class MeetingAlive(BaseModel):
    model_config = _camel_config()
    id: str
    name: str


class MeetingContext(BaseModel):
    """Tier 3.6: discussion fuel block embedded in `meeting`. Keys are
    camelCase on the wire (the frontend reads `reporterName`, `recentEvents`).
    Modelling this explicitly keeps the alias generator authoritative - manual
    dict-building was drifting from the rest of the protocol."""

    model_config = _camel_config()
    reporter_name: str = ""
    body: MeetingBody | None = None
    recent_events: list[MeetingRecentEvent] = Field(default_factory=list)
    alive: list[MeetingAlive] = Field(default_factory=list)


class GameStateMsg(BaseModel):
    """Per-viewer snapshot. Documents and types the wire shape.

    The server sends the dict from ``GameRoom.public_state_for`` as it is, see
    ``encode_game_state``. This model used to sit in between and silently
    dropped every key it did not know. tests/test_wire_state.py keeps model and
    dict in step.
    """

    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True, extra="forbid")
    # Server ticks of 50 ms. Two frames may carry the same one.
    tick: int = 0
    phase: str
    remaining_seconds: int
    release_progress: int = 0
    pipeline_stability: int = 100
    coffee_level: int = 100
    incidents: int = 0
    players: list[dict[str, Any]]
    tasks: list[dict[str, Any]] = Field(default_factory=list)
    sabotages: list[dict[str, Any]] = Field(default_factory=list)
    meeting: dict[str, Any] | None = None
    events: list[dict[str, Any]] = Field(default_factory=list)
    bodies: list[dict[str, Any]] = Field(default_factory=list)
    roster: list[dict[str, Any]] = Field(default_factory=list)
    meltdown: dict[str, Any] | None = None
    lights_off: bool = False
    comms_down: bool = False
    sabotage_panels: list[dict[str, Any]] = Field(default_factory=list)
    vents: list[dict[str, Any]] = Field(default_factory=list)
    final_summary: dict[str, Any] | None = None


class PrivateRoleMsg(BaseModel):
    model_config = _camel_config()
    role: str
    team: str
    description: str
    available_sabotages: list[str] = Field(default_factory=list)
    # Tier 3.5: role-card metadata for the intro modal + HUD.
    title: str = ""
    short_blurb: str = ""
    strength_categories: list[str] = Field(default_factory=list)
    weak_categories: list[str] = Field(default_factory=list)
    ability_id: str | None = None
    ability_label: str = ""
    ability_hint: str = ""
    max_coffee: float = 100.0
    assigned_task_ids: list[str] = Field(default_factory=list)
    # Display titles + rooms for the assigned tasks (so the role-intro modal
    # doesn't need a parallel task lookup table).
    assigned_tasks: list[dict[str, Any]] = Field(default_factory=list)


class PrivateStateMsg(BaseModel):
    model_config = _camel_config()
    takedown_cooldown_remaining: float = 0.0
    # Tier 3.5: own coffee energy + ability gate. Per-viewer only (would
    # leak strategy if broadcast to all).
    coffee_energy: float = 100.0
    coffee_max: float = 100.0
    ability_used: bool = False
    # Line-of-sight radius in px, 0 = unlimited (ghosts, meetings).
    vision_radius: float = 0.0
    in_lava: bool = False
    # px/s the server moves this player with right now, 0 = held in place.
    move_speed: float = 0.0
    # {x, y, seq, ticks, bits}: own position and the input that led there.
    me: dict[str, float] | None = None
    # Ids of the other chaos agents, always empty for the release team.
    chaos_mates: list[str] = Field(default_factory=list)


class ErrorMsg(BaseModel):
    model_config = _camel_config()
    code: str
    message: str


class GameEndedMsg(BaseModel):
    model_config = _camel_config()
    winner: str
    reason: str
    players: list[
        dict[str, Any]
    ]  # each: {id, name, role, team, completedTasks, triggeredSabotages}


class VotingResultMsg(BaseModel):
    model_config = _camel_config()
    removed_player_id: str = ""
    removed_player_name: str = ""
    was_chaos_agent: bool = False
    tie: bool = False
    skipped: bool = False
    # Tier 3.6.5: optional one-liner shown under the voting toast and in the
    # endscreen postmortem. Empty when nobody was eliminated (skip / tie).
    last_words: str = ""


class MiniGameStartedMsg(BaseModel):
    model_config = _camel_config()
    task_id: str
    mini_game_id: str
    title: str
    view: dict[str, Any]


class MiniGameStateMsg(BaseModel):
    model_config = _camel_config()
    task_id: str
    view: dict[str, Any]


class MiniGameCompletedMsg(BaseModel):
    model_config = _camel_config()
    task_id: str
    success: bool
    reason: str = ""


class ChatMessageMsg(BaseModel):
    model_config = _camel_config()
    seq: int
    player_id: str
    name: str
    color: str
    text: str
    is_ghost: bool = False
    is_bot: bool = False


def encode(type_: str, payload: BaseModel, map_json: str | None = None) -> str:
    """Serialize a payload model into the ``{type, payload}`` wire frame. A map
    is by far the largest part of a frame, so it comes in serialized."""
    body = payload.model_dump_json(by_alias=True)
    if map_json is not None:
        body = f'{body[:-1]},"map":{map_json}}}'
    return f'{{"type":"{type_}","payload":{body}}}'


SharedFields = dict[tuple[str, ...], str]


def encode_game_state(state: dict[str, Any], base: dict[str, Any], shared: SharedFields) -> str:
    """Build a ``game_state`` frame from ``GameRoom.public_state_for``.

    Most values are the very objects from ``base``, the same for all viewers of
    a tick. Those are serialized once and kept in ``shared``, only what was
    filtered for this viewer is serialized per frame.
    """
    own = {key: value for key, value in state.items() if value is not base.get(key)}
    own_keys = tuple(own)
    common = shared.get(own_keys)
    if common is None:
        common = to_json({k: v for k, v in state.items() if k not in own}).decode()[1:-1]
        shared[own_keys] = common
    fields = ",".join(part for part in (common, to_json(own).decode()[1:-1]) if part)
    return f'{{"type":"game_state","payload":{{{fields}}}}}'
