#!/usr/bin/env python3
"""Generate the synthesised sounds of the Godot client (standard library only).

Usage:
    python3 scripts/generate_sfx.py            # write all WAV files
    python3 scripts/generate_sfx.py --check    # only check levels of the files on disk
    python3 scripts/generate_sfx.py --music    # also cut the music loops (needs sox)

Output is deterministic: every sound has its own fixed noise seed. All sounds
written here are original work of this project; the music loops are cut from the
CC0 tracks in sounds/ (see sounds/CREDITS.md).
"""

from __future__ import annotations

import argparse
import math
import random
import struct
import subprocess
import sys
import wave
from array import array
from collections.abc import Callable
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
AUDIO = REPO / "godot-3d" / "assets" / "audio"
RATE = 22050
TAU = math.tau

Samples = list[float]
Shape = Callable[[float], float]


# --- Building blocks ---------------------------------------------------------


def silence(seconds: float) -> Samples:
    return [0.0] * int(seconds * RATE)


def sine(phase: float) -> float:
    return math.sin(TAU * phase)


def triangle(phase: float) -> float:
    return 4.0 * abs((phase % 1.0) - 0.5) - 1.0


def soft_saw(phase: float) -> float:
    """Saw with only six partials, so it stays free of aliasing at 22 kHz."""
    return 0.55 * sum(math.sin(TAU * phase * k) / k for k in range(1, 7))


def tone(
    seconds: float,
    start_hz: float,
    end_hz: float | None = None,
    shape: Shape = sine,
    attack: float = 0.005,
    decay: float | None = None,
    gain: float = 1.0,
) -> Samples:
    """Note with exponential glide, linear attack and exponential decay."""
    count = int(seconds * RATE)
    ratio = (end_hz or start_hz) / start_hz
    tau = decay or seconds / 4.0
    release = min(0.02, seconds / 4.0)
    out: Samples = []
    phase = 0.0
    for i in range(count):
        t = i / RATE
        phase += start_hz * ratio ** (i / count) / RATE
        env = min(1.0, t / attack) * math.exp(-t / tau) * min(1.0, (seconds - t) / release)
        out.append(gain * env * shape(phase))
    return out


def noise(seconds: float, seed: str, decay: float | None = None, gain: float = 1.0) -> Samples:
    rng = random.Random(seed)
    tau = decay or 1e9
    return [
        gain * rng.uniform(-1.0, 1.0) * math.exp(-i / RATE / tau)
        for i in range(int(seconds * RATE))
    ]


def lowpass(data: Samples, start_hz: float, end_hz: float | None = None) -> Samples:
    """Two cascaded one-pole filters with an optional cutoff glide."""
    ratio = (end_hz or start_hz) / start_hz
    a = b = 0.0
    out: Samples = []
    for i, x in enumerate(data):
        k = 1.0 - math.exp(-TAU * start_hz * ratio ** (i / len(data)) / RATE)
        a += k * (x - a)
        b += k * (a - b)
        out.append(b)
    return out


def highpass(data: Samples, hz: float) -> Samples:
    return [x - y for x, y in zip(data, lowpass(data, hz), strict=True)]


def fade(data: Samples, fade_in: float, fade_out: float) -> Samples:
    n_in, n_out = max(1, int(fade_in * RATE)), max(1, int(fade_out * RATE))
    last = len(data) - 1
    return [x * min(1.0, i / n_in, (last - i) / n_out) for i, x in enumerate(data)]


def add(target: Samples, part: Samples, at: float = 0.0, wrap: bool = False) -> None:
    """Mix part into target. With wrap the tail continues at the loop start."""
    offset = int(at * RATE)
    for i, x in enumerate(part):
        j = offset + i
        if wrap:
            target[j % len(target)] += x
        elif j < len(target):
            target[j] += x


def seamless(data: Samples, overlap: float) -> Samples:
    """Turn a texture into a loop: crossfade its tail into its head."""
    n = int(overlap * RATE)
    body = data[:-n]
    tail = data[-n:]
    for i in range(n):
        w = i / n
        body[i] = body[i] * math.sqrt(w) + tail[i] * math.sqrt(1.0 - w)
    return body


# --- One-shots ---------------------------------------------------------------


def sabotage() -> Samples:
    out = silence(0.9)
    for k in range(3):
        add(out, tone(0.16, 620 - 90 * k, 330 - 50 * k, soft_saw, decay=0.12), 0.13 * k)
    add(out, lowpass(noise(0.5, "sabotage", 0.14), 5200, 500), 0.38)
    add(out, tone(0.5, 130, 46, sine, decay=0.2, gain=1.1), 0.38)
    return out


def meltdown_start() -> Samples:
    """Two-tone siren over a sub drop."""
    out = silence(2.6)
    for k in range(4):
        add(out, tone(0.30, 466, 480, soft_saw, attack=0.02, decay=0.6, gain=0.7), 0.6 * k)
        add(out, tone(0.30, 349, 340, soft_saw, attack=0.02, decay=0.6, gain=0.7), 0.6 * k + 0.3)
    add(out, tone(2.5, 90, 32, sine, attack=0.01, decay=1.1, gain=1.0))
    add(out, lowpass(noise(2.5, "meltdown", 0.9, 1.6), 900, 120))
    return fade(out, 0.002, 0.35)


def meltdown_tick() -> Samples:
    out = silence(0.16)
    add(out, tone(0.15, 1175, shape=triangle, attack=0.001, decay=0.03))
    add(out, tone(0.12, 196, 98, attack=0.001, decay=0.04, gain=0.8))
    return out


def meltdown_resolved() -> Samples:
    """Steam hiss that gives way to a rising major arpeggio."""
    out = silence(2.0)
    add(out, highpass(fade(noise(1.2, "steam", 0.45, 0.5), 0.05, 0.3), 1800))
    for k, hz in enumerate((294.0, 370.0, 440.0, 587.3)):
        add(out, tone(1.3, hz, shape=triangle, decay=0.35, gain=0.6), 0.25 + 0.11 * k)
        add(out, tone(1.0, hz * 2, decay=0.2, gain=0.2), 0.25 + 0.11 * k)
    return fade(out, 0.002, 0.2)


def body_found() -> Samples:
    """Dissonant stab with a heavy hit."""
    out = silence(1.5)
    for hz in (146.8, 155.6, 220.0, 311.1):
        add(out, tone(1.4, hz, hz * 0.97, soft_saw, attack=0.003, decay=0.4, gain=0.5))
    add(out, tone(0.7, 110, 38, attack=0.002, decay=0.2, gain=1.2))
    add(out, lowpass(noise(0.3, "body", 0.05), 3000, 400))
    return fade(out, 0.001, 0.2)


def vote() -> Samples:
    """Rubber stamp on paper."""
    out = silence(0.28)
    add(out, tone(0.2, 190, 70, attack=0.001, decay=0.05, gain=1.2))
    add(out, lowpass(noise(0.12, "vote", 0.02, 1.4), 2600))
    add(out, tone(0.1, 880, attack=0.002, decay=0.03, gain=0.25), 0.07)
    return out


def chat() -> Samples:
    out = silence(0.17)
    add(out, tone(0.07, 660, attack=0.004, decay=0.03))
    add(out, tone(0.10, 990, attack=0.004, decay=0.035), 0.06)
    return out


def emote() -> Samples:
    out = silence(0.2)
    add(out, tone(0.18, 310, 900, attack=0.003, decay=0.07))
    return out


def vent() -> Samples:
    """Sheet metal clank, then a rush of air."""
    out = silence(0.8)
    for hz, gain in ((411.0, 0.5), (673.0, 0.4), (1129.0, 0.3), (1787.0, 0.2)):
        add(out, tone(0.35, hz, attack=0.001, decay=0.07, gain=gain))
        add(out, tone(0.25, hz * 0.93, attack=0.001, decay=0.05, gain=gain * 0.6), 0.5)
    rush = lowpass(noise(0.65, "vent"), 500, 2600)
    add(out, fade(rush, 0.25, 0.3), 0.06)
    return out


def repair() -> Samples:
    """Ratchet clicks and a confirming ping."""
    out = silence(0.75)
    for k in range(5):
        add(out, highpass(noise(0.03, f"ratchet{k}", 0.006), 1200), 0.055 * k)
        add(out, tone(0.04, 520 + 30 * k, attack=0.001, decay=0.01, gain=0.6), 0.055 * k)
    add(out, tone(0.4, 784, shape=triangle, decay=0.1, gain=0.7), 0.31)
    add(out, tone(0.4, 1175, decay=0.09, gain=0.35), 0.31)
    return out


def win() -> Samples:
    out = silence(2.6)
    melody = (
        (0.0, 392.0),
        (0.15, 523.3),
        (0.3, 659.3),
        (0.45, 784.0),
        (0.75, 659.3),
        (0.9, 1046.5),
    )
    for at, hz in melody:
        add(out, tone(0.9, hz, shape=triangle, decay=0.25, gain=0.6), at)
    for hz in (130.8, 261.6, 329.6, 392.0):
        add(out, tone(1.6, hz, shape=soft_saw, attack=0.02, decay=0.5, gain=0.35), 0.9)
    return fade(out, 0.002, 0.3)


def lose() -> Samples:
    out = silence(2.6)
    for at, hz in ((0.0, 392.0), (0.3, 370.0), (0.6, 349.2), (0.9, 311.1)):
        add(out, tone(0.6, hz, hz * 0.98, soft_saw, attack=0.02, decay=0.3, gain=0.5), at)
    for hz in (77.8, 155.6, 185.0, 220.0):
        add(out, tone(1.5, hz, hz * 0.94, soft_saw, attack=0.03, decay=0.6, gain=0.4), 1.0)
    return fade(out, 0.002, 0.4)


# --- Loops -------------------------------------------------------------------

BEAT = 0.5  # 120 bpm


def tension_loop() -> Samples:
    """Eight seconds of driving bass, heartbeat kick and a nagging alarm note."""
    out = silence(16 * BEAT)
    roots = (82.4, 82.4, 87.3, 77.8)  # E minor, the drone of the game track is an E
    for beat in range(16):
        root = roots[beat // 4]
        at = beat * BEAT
        add(out, tone(0.3, 120, 42, attack=0.002, decay=0.09, gain=1.1), at, True)
        for step in range(4):
            accent = 0.55 if step in (0, 3) else 0.35
            note = tone(0.12, root, shape=soft_saw, attack=0.004, decay=0.07, gain=accent)
            add(out, note, at + step * BEAT / 4, True)
            hat = highpass(noise(0.04, f"hat{beat}{step}", 0.01, 0.22), 4000)
            add(out, hat, at + step * BEAT / 4, True)
        if beat % 4 in (2, 3):
            add(
                out,
                tone(0.4, root * 8, shape=triangle, attack=0.02, decay=0.16, gain=0.16),
                at,
                True,
            )
    for bar, root in enumerate(roots):
        pad = tone(2.4, root * 2, shape=soft_saw, attack=0.4, decay=4.0, gain=0.16)
        add(out, fade(pad, 0.3, 0.6), bar * 4 * BEAT, True)
        add(out, fade([x * 0.8 for x in pad], 0.3, 0.6), bar * 4 * BEAT + 0.02, True)
    return out


def meeting_loop() -> Samples:
    """Wall clock over a low, uneasy drone."""
    out = silence(16 * BEAT)
    for beat in range(16):
        hz = 1900 if beat % 2 == 0 else 1500
        add(out, tone(0.05, hz, attack=0.001, decay=0.008, gain=0.5), beat * BEAT, True)
        add(out, highpass(noise(0.03, f"clock{beat}", 0.004, 0.4), 2000), beat * BEAT, True)
    for at, chord in ((0.0, (82.4, 123.5, 196.0)), (4.0, (77.8, 116.5, 185.0))):
        for hz in chord:
            pad = fade(tone(5.0, hz, shape=triangle, attack=0.9, decay=30.0, gain=0.22), 0.9, 1.0)
            add(out, pad, at, True)
    for at, hz in ((1.0, 493.9), (3.0, 392.0), (5.0, 466.2), (6.5, 370.0)):
        add(out, tone(1.4, hz, shape=triangle, attack=0.01, decay=0.35, gain=0.14), at, True)
    return out


def lava_loop() -> Samples:
    """Deep rumble with slow bubbles."""
    raw = lowpass(noise(7.2, "lava", gain=9.0), 110)
    rng = random.Random("bubbles")
    for _ in range(34):
        hz = rng.uniform(70, 190)
        at = rng.uniform(0.0, 6.9)
        add(raw, tone(0.16, hz, hz * 2.1, attack=0.02, decay=0.06, gain=rng.uniform(0.15, 0.5)), at)
    return seamless(raw, 1.2)


# name -> (generator, peak level in dBFS, is a loop)
SOUNDS: dict[str, tuple[Callable[[], Samples], float, bool]] = {
    "event/sabotage": (sabotage, -3.0, False),
    "event/meltdown_start": (meltdown_start, -2.0, False),
    "event/meltdown_tick": (meltdown_tick, -4.0, False),
    "event/meltdown_resolved": (meltdown_resolved, -3.0, False),
    "event/body_found": (body_found, -2.0, False),
    "event/vote": (vote, -3.0, False),
    "event/chat": (chat, -6.0, False),
    "event/emote": (emote, -6.0, False),
    "event/vent": (vent, -3.0, False),
    "event/repair": (repair, -4.0, False),
    "event/win": (win, -3.0, False),
    "event/lose": (lose, -3.0, False),
    "music/tension_loop": (tension_loop, -3.0, True),
    "music/meeting_loop": (meeting_loop, -4.0, True),
    "music/lava_loop": (lava_loop, -4.0, True),
}


# --- Output and checks -------------------------------------------------------


def write_wav(path: Path, data: Samples, peak_db: float, loop: bool) -> None:
    mean = sum(data) / len(data)
    data = [x - mean for x in data]
    if not loop:
        data = fade(data, 0.001, 0.01)
    peak = max(abs(x) for x in data)
    scale = 10 ** (peak_db / 20) / peak * 32767
    pcm = array("h", (round(x * scale) for x in data))
    if sys.byteorder == "big":
        pcm.byteswap()
    body = pcm.tobytes()
    chunks = b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, RATE, RATE * 2, 2, 16)
    if loop:
        # Godot reads the loop range from the "smpl" chunk, no import setting needed.
        head = struct.pack("<9I", 0, 0, 1_000_000_000 // RATE, 60, 0, 0, 0, 1, 0)
        smpl = head + struct.pack("<6I", 0, 0, 0, len(pcm) - 1, 0, 0)
        chunks += b"smpl" + struct.pack("<I", len(smpl)) + smpl
    chunks += b"data" + struct.pack("<I", len(body)) + body
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks)


def check_wav(path: Path, loop: bool) -> list[str]:
    if not path.exists():
        return ["missing"]
    with wave.open(str(path)) as handle:
        pcm = array("h", handle.readframes(handle.getnframes()))
    peak = max(abs(x) for x in pcm) / 32768
    rms = math.sqrt(sum(x * x for x in pcm) / len(pcm)) / 32768
    # A loop may not jump at its seam more than it does anywhere else.
    step = max(abs(a - b) for a, b in zip(pcm, pcm[1:], strict=False))
    seam = abs(pcm[0] - pcm[-1])
    problems = []
    if peak >= 0.99:
        problems.append("clips")
    if rms < 0.02:
        problems.append("nearly silent")
    if loop and seam > step:
        problems.append("click at loop seam")
    if not loop and max(abs(pcm[0]), abs(pcm[-1])) > 700:
        problems.append("click at start or end")
    print(
        f"{path.relative_to(AUDIO)}: {len(pcm) / RATE:.2f} s, "
        f"peak {20 * math.log10(peak):.1f} dB, rms {20 * math.log10(max(rms, 1e-9)):.1f} dB"
        + (f"  FAILED: {', '.join(problems)}" if problems else "")
    )
    return problems


# --- Music -------------------------------------------------------------------

MUSIC_RATE = 44100

# target -> (source, start, end, crossfade in seconds, peak dB). Track one runs at
# 72 bpm, so 80 s are exactly 24 bars and a short splice is inaudible.
MUSIC = {
    "music/lobby_loop.ogg": ("Cyberpunk Moonlight Sonata v2.mp3", 5.387, 85.387, 0.06, -3.0),
    "music/game_loop.ogg": ("MyVeryOwnDeadShip.ogg", 131.007, 221.220, 2.5, -3.0),
}


def cut_music(
    target: Path, source: Path, start: float, end: float, xfade: float, db: float
) -> None:
    raw_format = ["-t", "raw", "-e", "signed", "-b", "16", "-r", str(MUSIC_RATE), "-c", "2"]
    trim = ["trim", str(start), str(end - start + xfade)]
    raw = subprocess.run(
        ["sox", str(source), *raw_format, "-", *trim, "norm", str(db)],
        check=True,
        capture_output=True,
    ).stdout
    pcm = array("h", raw)
    frames = round((end - start) * MUSIC_RATE)
    overlap = len(pcm) // 2 - frames
    out = pcm[: frames * 2]
    for i in range(overlap):
        w = i / overlap
        for c in (0, 1):
            tail = pcm[(frames + i) * 2 + c]
            mixed = out[i * 2 + c] * math.sqrt(w) + tail * math.sqrt(1.0 - w)
            out[i * 2 + c] = max(-32767, min(32767, round(mixed)))
    target.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["sox", *raw_format, "-", "-C", "1", str(target)], input=out.tobytes(), check=True
    )
    print(
        f"{target.relative_to(AUDIO)}: {frames / MUSIC_RATE:.1f} s, {target.stat().st_size} bytes"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="only check existing files")
    parser.add_argument("--music", action="store_true", help="also cut the music loops (sox)")
    args = parser.parse_args()
    failed = 0
    for name, (generate, peak_db, loop) in SOUNDS.items():
        path = AUDIO / f"{name}.wav"
        if not args.check:
            write_wav(path, generate(), peak_db, loop)
        failed += bool(check_wav(path, loop))
    if args.music and not args.check:
        for name, (source, start, end, xfade, db) in MUSIC.items():
            cut_music(AUDIO / name, REPO / "sounds" / source, start, end, xfade, db)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
