"""Chat, emotes, busy flag."""

import pytest

from app.game.balance import CHAT_MAX_LENGTH, EMOTE_SECONDS
from app.game.controllers.social import EMOTES, clean_text
from app.game.game_room import GameRoom, GameRoomError
from app.game.models import Phase
from tests.conftest import place, started_room, team


@pytest.fixture
def clock(monkeypatch):
    now = [1000.0]
    monkeypatch.setattr("app.game.controllers.social.time.monotonic", lambda: now[0])
    return now


def _code(call, *args) -> str:
    with pytest.raises(GameRoomError) as exc:
        call(*args)
    return exc.value.code


def test_lobby_chat_reaches_everyone_trimmed(clock):
    room = GameRoom(code="CHAT")
    a, b = room.add_player("a"), room.add_player("b")
    room.post_chat(a.id, "  Hallo\n\n zusammen " + "x" * 500)
    (entry,) = room.drain_pending_chat()
    assert entry.text.startswith("Hallo zusammen x")
    assert len(entry.text) == CHAT_MAX_LENGTH
    assert entry.recipient_ids == {a.id, b.id}
    assert room.drain_pending_chat() == []


def test_blank_message_is_dropped_without_using_the_rate_limit(clock):
    room = GameRoom(code="CHAT")
    a = room.add_player("a")
    assert room.post_chat(a.id, " \n\t ") is None
    assert room.post_chat(a.id, "jetzt") is not None


def test_rate_limit(clock):
    room = GameRoom(code="CHAT")
    a = room.add_player("a")
    room.post_chat(a.id, "eins")
    clock[0] += 0.5
    assert _code(room.post_chat, a.id, "zwei") == "CHAT_RATE_LIMIT"
    clock[0] += 0.6
    assert room.post_chat(a.id, "drei") is not None


def test_living_players_cannot_chat_during_play(clock):
    room = started_room(6)
    assert _code(room.post_chat, next(iter(room.players)), "psst") == "CHAT_NOT_ALLOWED"


@pytest.mark.parametrize("phase", [Phase.PLAYING, Phase.MEETING])
def test_ghost_chat_only_reaches_ghosts(clock, phase):
    room = started_room(6)
    ghost, other = team(room, "release_team")[:2]
    ghost.is_alive = other.is_alive = False
    room.phase = phase
    entry = room.post_chat(ghost.id, "Es war die Beraterin")
    assert entry.is_ghost is True
    assert entry.recipient_ids == {ghost.id, other.id}
    living = next(p for p in room.players.values() if p.is_alive)
    assert room.social.chat_history_for(living.id) == []
    assert room.social.chat_history_for(other.id) == [entry]


def test_everyone_talks_again_after_the_round(clock):
    room = started_room(6)
    ghost = team(room, "release_team")[0]
    ghost.is_alive = False
    room.phase = Phase.ENDED
    entry = room.post_chat(ghost.id, "gg")
    assert entry.is_ghost is False
    assert entry.recipient_ids == set(room.players)


def test_clean_text_strips_invisible_characters():
    assert clean_text("a\u202eb\x00c") == "a b c"
    assert clean_text("Käse  \U0001f525 läuft") == "Käse \U0001f525 läuft"


def test_emote_shows_for_a_while():
    room = started_room(6)
    player = next(iter(room.players.values()))
    room.send_emote(player.id, "sus")

    def emote():
        rows = room.public_state()["players"]
        return next(p["emote"] for p in rows if p["id"] == player.id)

    assert emote() == "sus"
    for _ in range(round(EMOTE_SECONDS / 0.05) + 1):
        room.tick(0.05)
    assert emote() is None


def test_emote_rules():
    assert EMOTES == ("thumbs_up", "thumbs_down", "sus", "coffee", "fire", "help")
    room = started_room(6)
    player = next(iter(room.players.values()))
    assert _code(room.send_emote, player.id, "dance") == "UNKNOWN_EMOTE"
    player.is_alive = False
    assert _code(room.send_emote, player.id, "sus") == "PLAYER_ELIMINATED"
    room.phase = Phase.MEETING
    assert _code(room.send_emote, player.id, "sus") == "WRONG_PHASE"


def test_busy_while_working_and_after_mark_until_moving():
    room = started_room(6)
    worker, faker = team(room, "release_team")[:2]
    task_id = next(iter(room.tasks))
    place(worker, room.layout.task_spots[task_id])
    room.apply_task_hold_start(worker.id, task_id)
    room.mark_busy(faker.id, 5.0)
    assert room.social.is_busy(worker.id) and room.social.is_busy(faker.id)
    faker.input_state.right = True
    room.tick(0.05)
    assert not room.social.is_busy(faker.id)
    room.apply_task_hold_stop(worker.id, task_id)
    assert not room.social.is_busy(worker.id)
