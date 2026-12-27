"""Cuts the weapon sounds out of CC0 recordings (see StrikeAR/Resources/Sounds/SOURCES.md).

    pip install numpy        # also needs ffmpeg
    npm pack game-sound-effects@0.2.6 && tar xzf game-sound-effects-0.2.6.tgz
    python Scripts/assets/build_sounds.py package/public/sounds/opengameart
"""
import argparse
import os
import subprocess
import wave

import numpy as np

RATE = 44_100
OUT = "StrikeAR/Resources/Sounds"

# weapon: recording, shots of it, playback speed, seconds, room tail level, punch, loudness (RMS of the first 0.1 s)
SHOTS = {
    "vx4": ("gunshot-2", (0, 1, 4), 0.94, 0.65, 0.10, 0.5, 0.30),
    "k9": ("gunshot-4", (0, 1, 2), 1.04, 0.40, 0.06, 0.3, 0.25),
    "raptor": ("gunshot-1", (0, 1, 2), 0.82, 1.50, 0.22, 0.9, 0.36),
    "p12": ("gunshot-3", (0, 1, 2), 1.00, 0.55, 0.10, 0.4, 0.27),
    "triad": ("gunshot-2", (2, 3, 0), 1.10, 0.50, 0.08, 0.4, 0.29),
    "breach": ("gunshot-1", (1, 2, 0), 0.68, 1.30, 0.30, 1.4, 0.38),
    "atlas": ("gunshot-2", (3, 4, 1), 0.80, 0.70, 0.12, 0.8, 0.31),
    "lynx": ("gunshot-1", (2, 0, 1), 1.06, 0.95, 0.16, 0.6, 0.33),
    "magnus": ("gunshot-3", (1, 2, 0), 0.74, 0.90, 0.18, 1.0, 0.34),
    "wasp": ("gunshot-4", (2, 0, 1), 1.24, 0.32, 0.05, 0.2, 0.23),
}
# cue: recording, start, end, peak
HANDLING = {
    "magazineOut": ("reload-2", 0.0, 0.40, 0.45),
    "magazineIn": ("reload-2", 0.87, 1.34, 0.60),
    "reloadComplete": ("reload-4", 0.0, 0.43, 0.65),
    "weaponSwitch": ("reload-1", 0.0, 0.49, 0.40),
    "dryFire": ("reload-3", 0.0, 0.16, 0.45),
}


def load(folder, name):
    command = ["ffmpeg", "-v", "error", "-i", os.path.join(folder, name + ".mp3"), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"]
    return np.frombuffer(subprocess.run(command, capture_output=True, check=True).stdout, np.float32).astype(float)


def onsets(x):
    """Start of every shot: loud after at least 60 ms of quiet."""
    loud = np.flatnonzero(np.abs(x) > 0.25 * np.abs(x).max())
    starts = [loud[0]] + [b for a, b in zip(loud, loud[1:]) if b - a > 0.06 * RATE]
    return [max(0, s - int(0.002 * RATE)) for s in starts]


def low_pass(x, frequency):
    spectrum = np.fft.rfft(x, 2 * len(x))
    f = np.fft.rfftfreq(2 * len(x), 1 / RATE)
    return np.fft.irfft(spectrum / (1 + (f / frequency) ** 4), 2 * len(x))[: len(x)]


def fade(x, out=0.05):
    n = min(len(x), int(out * RATE))
    x = x.copy()
    x[-n:] *= np.cos(np.linspace(0, np.pi / 2, n)) ** 2
    return x


def shot(x, speed, seconds, tail, punch, loudness, rng):
    n = int(seconds * RATE)
    y = np.interp(np.arange(int(len(x) / speed)) * speed, np.arange(len(x)), x)
    # Phone speakers cannot play deep bass; it would only use up the headroom.
    y = fade((y - low_pass(y, 110))[:n], 0.08)
    y = np.pad(y, (0, n - len(y)))
    # Indoor reflections: decaying noise, duller than the shot itself.
    t = np.arange(n) / RATE
    room = low_pass(rng.normal(size=n) * np.exp(-t / (seconds * 0.17)) * (t > 0.012), 2600)
    echo = np.fft.irfft(np.fft.rfft(y, 2 * n) * np.fft.rfft(room, 2 * n), 2 * n)[:n]
    y = y / np.abs(y).max() + tail * echo / np.abs(echo).max() + punch * low_pass(y, 420) / np.abs(y).max()
    # Louder without clipping, as a close shot saturates a microphone.
    window = int(0.1 * RATE)
    gain = 1.0
    for _ in range(40):
        level = np.sqrt(np.mean(np.tanh(y[:window] * gain) ** 2))
        gain *= (loudness / level) ** 0.7
    return fade(np.tanh(y * gain) * 0.95, 0.12)


def save(name, x):
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())
    print(f"{name}: {len(x) / RATE:.2f} s, peak {np.abs(x).max():.2f}")


parser = argparse.ArgumentParser()
parser.add_argument("folder")
folder = parser.parse_args().folder
for weapon, (source, picks, *settings) in SHOTS.items():
    x = load(folder, source)
    starts = onsets(x) + [len(x)]
    for i, pick in enumerate(picks):
        a, b = starts[pick], starts[pick + 1]
        save(f"shot_{weapon}_{i + 1}", shot(x[a : b - int(0.012 * RATE)], *settings, np.random.default_rng(i)))
for cue, (source, start, end, peak) in HANDLING.items():
    x = load(folder, source)[int(start * RATE) : int(end * RATE)]
    save(cue, fade(x / np.abs(x).max() * peak, 0.03))
