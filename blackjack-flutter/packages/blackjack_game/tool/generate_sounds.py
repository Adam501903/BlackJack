"""Synthesizes the game's sound effects (no samples used). Run: python3 tool/generate_sounds.py"""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parent.parent / 'assets' / 'blackjack'


def card(rng, gain=1.0):
    """A card sliding over felt (filtered noise swelling up), ending in a short snap."""
    slide, total = 0.075, 0.13
    out, low, smooth = [], 0.0, 0.0
    for i in range(int(total * RATE)):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        low += 0.12 * (noise - low)
        smooth += 0.45 * ((noise - low) - smooth)
        swell = math.sin(math.pi * t / slide) ** 2 * 0.45 if t < slide else 0.0
        snap = math.exp(-(t - slide) / 0.009) if t >= slide else 0.0
        thud = math.sin(2 * math.pi * 190 * (t - slide)) * math.exp(-(t - slide) / 0.016) * 0.4 if t >= slide else 0.0
        out.append(gain * (smooth * (swell + snap) + thud))
    return out


def chip(rng, gain=1.0):
    """One clay chip hitting another: a few short inharmonic rings."""
    pitch = rng.uniform(0.93, 1.07)
    partials = [(2350, 1.0, 0.020), (3870, 0.8, 0.015), (5630, 0.5, 0.010), (7900, 0.3, 0.006)]
    return [
        gain * sum(a * math.sin(2 * math.pi * f * pitch * i / RATE) * math.exp(-i / RATE / d) for f, a, d in partials)
        for i in range(int(0.12 * RATE))
    ]


def mix(hits):
    out = [0.0] * max(int(at * RATE) + len(samples) for at, samples in hits)
    for at, samples in hits:
        start = int(at * RATE)
        for i, value in enumerate(samples):
            out[start + i] += value
    return out


def save(name, samples):
    scale = 0.7 * 32767 / max(abs(value) for value in samples)
    with wave.open(str(OUT / name), 'wb') as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(b''.join(struct.pack('<h', round(value * scale)) for value in samples))


rng = random.Random(21)
save('draw.wav', card(rng))
save('deal.wav', mix([(0.15 * i, card(rng, rng.uniform(0.8, 1.0))) for i in range(4)]))
save('chips.wav', mix([(at, chip(rng, gain)) for at, gain in [(0, 1.0), (0.055, 0.7), (0.1, 0.85), (0.17, 0.5), (0.215, 0.35)]]))
