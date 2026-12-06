#!/usr/bin/env python3
"""Synthesizes WebCross Pocket's 2.9 s launch sound to assets/launch.wav.

Aligned with WebCrossMotion's 2900 ms timeline and Haptic.launch beats:
  0.12 s  centre ignition pulse
  0.34 s  equatorial horizon sweep left & right
  0.96 s  dual-orbit convergence swell
  1.32 s  meridian pierce + OrbitalMark precision lock chord (D5 + A5 + E6)
  1.86 s  WebCross Pocket wordmark reveal shimmer
  2.28 s  110° warm sheen stereo sweep (-0.55 → +0.55)

Stays in the app's D-major sonic family, 44.1 kHz stereo 16-bit PCM, well under
Android SoundPool's 1 MB limit (~570 KB). Needs numpy only when regenerating.
"""

from pathlib import Path
import wave

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parent / "assets" / "launch.wav"
RNG = np.random.default_rng(20261202)

NOTE = {
    "D4": 293.66,
    "A4": 440.00,
    "D5": 587.33,
    "E5": 659.26,
    "F#5": 739.99,
    "A5": 880.00,
    "B5": 987.77,
    "D6": 1174.66,
    "E6": 1318.51,
    "F#6": 1479.98,
    "A6": 1760.00,
    "D7": 2349.32,
}


def silence(length: float) -> np.ndarray:
    return np.zeros((2, int(RATE * length)))


def times(length: float) -> np.ndarray:
    return np.arange(int(RATE * length)) / RATE


def pan(mono: np.ndarray, position: float) -> np.ndarray:
    angle = (position + 1.0) * np.pi / 4.0
    return np.stack([mono * np.cos(angle), mono * np.sin(angle)])


def sweep_pan(mono: np.ndarray, p0: float, p1: float) -> np.ndarray:
    angle = (np.linspace(p0, p1, len(mono)) + 1.0) * np.pi / 4.0
    return np.stack([mono * np.cos(angle), mono * np.sin(angle)])


def place(mix: np.ndarray, sound: np.ndarray, at: float) -> None:
    start = int(RATE * at)
    end = min(mix.shape[1], start + sound.shape[1])
    if end > start:
        mix[:, start:end] += sound[:, : end - start]


def attack(t: np.ndarray, seconds: float) -> np.ndarray:
    x = np.clip(t / max(seconds, 1e-4), 0.0, 1.0)
    return np.sin(x * np.pi / 2.0) ** 2


def partials(freq: float, length: float, ratios, *, decay: float, strike: float = 0.003, glide=None) -> np.ndarray:
    t = times(length)
    if glide is not None:
        to, over = glide
        x = np.clip(t / max(over, 1e-4), 0.0, 1.0)
        ease = x * x * (3.0 - 2.0 * x)
        f = freq + (to - freq) * ease
        phase = 2.0 * np.pi * np.cumsum(f) / RATE
    else:
        phase = 2.0 * np.pi * freq * t
    out = np.zeros_like(t)
    for ratio, level, speed in ratios:
        out += level * np.sin(ratio * phase + RNG.uniform(0.0, 2.0 * np.pi)) * np.exp(-t / (decay * speed))
    end = np.clip((length - t) / 0.04, 0.0, 1.0)
    return out * attack(t, strike) * end


def chime(freq: float, length: float = 1.2, decay: float = 0.42, **kw) -> np.ndarray:
    # Precision optical glass bell: clean harmonic overtones with subtle metallic shimmer.
    return partials(
        freq,
        length,
        [(1.0, 1.0, 1.0), (2.0, 0.30, 0.58), (3.0, 0.14, 0.32), (5.4, 0.05, 0.14), (0.5, 0.06, 1.2)],
        decay=decay,
        **kw,
    )


def click_tone(freq: float, length: float = 0.22, decay: float = 0.045) -> np.ndarray:
    # Mechanical lens-detent transient.
    return partials(
        freq,
        length,
        [(1.0, 1.0, 1.0), (2.4, 0.42, 0.45), (4.8, 0.18, 0.2)],
        decay=decay,
        strike=0.0012,
    )


def pad(freqs, length: float, rise: float, fall: float) -> np.ndarray:
    t = times(length)
    out = np.zeros_like(t)
    for freq in freqs:
        for detune in (-0.5, 0.5):
            out += np.sin(2.0 * np.pi * (freq + detune) * t + RNG.uniform(0.0, 2.0 * np.pi))
    env = attack(t, rise) * np.clip((fall - t) / max(fall - rise, 1e-3), 0.0, 1.0) ** 1.45
    return out / (2.0 * len(freqs)) * env


def air_sweep(length: float, rise: float, f0: float, f1: float) -> np.ndarray:
    n = int(RATE * length)
    t = times(length)
    noise = RNG.standard_normal(n)
    spec = np.fft.rfft(noise)
    f = np.fft.rfftfreq(n, 1.0 / RATE)
    band = (f / max(f0, 1.0)) ** 2 / (1.0 + (f / max(f0, 1.0)) ** 2) / (1.0 + (f / max(f1, 1.0)) ** 2)
    shaped = np.fft.irfft(spec * band, n)
    env = attack(t, rise) * np.clip((length - t) / max(length - rise, 1e-3), 0.0, 1.0) ** 1.6
    out = shaped * env
    return out / (np.max(np.abs(out)) or 1.0)


def room(mix: np.ndarray, wet: float, size: float) -> np.ndarray:
    n = int(RATE * size)
    t = np.arange(n) / RATE
    out = np.zeros((2, mix.shape[1] + n))
    for side in range(2):
        noise = RNG.standard_normal(n) * np.exp(-t / (size / 6.2))
        spec = np.fft.rfft(noise)
        f = np.fft.rfftfreq(n, 1.0 / RATE)
        spec /= 1.0 + (f / 5800.0) ** 2
        ir = np.fft.irfft(spec, n)
        pre = int(RATE * 0.010)
        ir[:pre] *= np.linspace(0.0, 1.0, pre)
        ir /= np.sqrt(np.sum(ir**2)) or 1.0
        size_fft = 1 << (mix.shape[1] + n).bit_length()
        conv = np.fft.irfft(np.fft.rfft(mix[side], size_fft) * np.fft.rfft(ir, size_fft), size_fft)
        out[side] = conv[: mix.shape[1] + n]
    dry = np.zeros_like(out)
    dry[:, : mix.shape[1]] = mix
    return dry + out * wet


def finish(mix: np.ndarray, peak_db: float, tail: float) -> np.ndarray:
    n = mix.shape[1]
    f = np.fft.rfftfreq(n, 1.0 / RATE)
    hp = 1.0 / (1.0 + (140.0 / np.maximum(f, 1.0)) ** 4)
    mix = np.stack([np.fft.irfft(np.fft.rfft(side) * hp, n) for side in mix])
    end = min(n, int(RATE * tail))
    mix = mix[:, :end]
    fade = int(RATE * 0.07)
    mix[:, -fade:] *= np.linspace(1.0, 0.0, fade) ** 2
    fade_in = int(RATE * 0.002)
    mix[:, :fade_in] *= np.linspace(0.0, 1.0, fade_in)
    return mix / (np.max(np.abs(mix)) or 1.0) * 10 ** (peak_db / 20.0)


def synthesize() -> np.ndarray:
    mix = silence(3.6)

    # 0.12 s: optical focus ignition ping.
    place(mix, pan(click_tone(NOTE["A5"], 0.22, 0.04) * 0.16, 0.0), 0.12)

    # 0.34 s: equatorial horizon splits left and right simultaneously.
    place(mix, sweep_pan(air_sweep(0.42, 0.06, 1400, 6800) * 0.10, 0.0, -0.65), 0.33)
    place(mix, sweep_pan(air_sweep(0.42, 0.06, 1400, 6800) * 0.10, 0.0, 0.65), 0.33)
    place(mix, pan(chime(NOTE["D6"], 0.45, 0.11, glide=(NOTE["E6"], 0.07)) * 0.22, 0.0), 0.34)

    # 0.56–1.30 s: dual-orbit motion converging from left & right toward the core.
    place(mix, sweep_pan(air_sweep(0.68, 0.32, 700, 4200) * 0.08, -0.58, 0.0), 0.58)
    place(mix, sweep_pan(air_sweep(0.68, 0.32, 700, 4200) * 0.08, 0.58, 0.0), 0.60)
    place(mix, pan(pad([NOTE["D4"], NOTE["A4"], NOTE["D5"]], 0.48, 0.34, 0.46) * 0.16, 0.0), 0.90)

    # 1.32 s: meridian pierce + OrbitalMark lock-on (crisp detent + warm D-add9 chime chord).
    place(mix, pan(click_tone(NOTE["D5"], 0.26, 0.05) * 0.34, 0.0), 1.32)
    lock_chord = (
        chime(NOTE["D5"], 1.7, 0.62) * 0.46
        + chime(NOTE["A5"], 1.7, 0.52) * 0.36
        + chime(NOTE["E6"], 1.7, 0.40) * 0.24
        + chime(NOTE["F#5"], 1.7, 0.48) * 0.18
    )
    place(mix, pan(lock_chord * 0.72, 0.0), 1.32)

    # 1.84–2.16 s: WebCross Pocket wordmark letters lifting along baseline.
    for idx, (at, note_name) in enumerate(
        ((1.84, "D6"), (1.92, "E6"), (2.00, "F#6"), (2.09, "A6"))
    ):
        place(mix, pan(chime(NOTE[note_name], 0.45, 0.11) * 0.14, -0.24 + 0.16 * idx), at)

    # 2.28–2.76 s: 110° warm sheen sweeping left → right across mark and wordmark.
    place(mix, sweep_pan(air_sweep(0.46, 0.18, 2200, 7600) * 0.045, -0.55, 0.55), 2.28)
    for at, note_name, pos, level in (
        (2.36, "F#6", -0.45, 0.11),
        (2.49, "A6", 0.0, 0.10),
        (2.62, "D7", 0.45, 0.08),
    ):
        place(mix, pan(chime(NOTE[note_name], 0.85, 0.32) * level, pos), at)

    # 3.20 s * 44100 * 4 bytes ≈ 564 KB (< 1 MB Android SoundPool ceiling).
    return finish(room(mix, 0.20, 1.15), -14.0, 3.20)


def main() -> None:
    OUT.parent.mkdir(parents=True, exist_ok=True)
    audio = synthesize()
    pcm = np.round(np.clip(audio.T, -1.0, 1.0) * 32767.0).astype("<i2")
    with wave.open(str(OUT), "wb") as handle:
        handle.setnchannels(2)
        handle.setsampwidth(2)
        handle.setframerate(RATE)
        handle.writeframes(pcm.tobytes())
    size = OUT.stat().st_size
    assert size < 1_000_000, f"launch.wav too large for SoundPool: {size} bytes"
    print(f"Wrote {OUT} ({size} bytes)")


if __name__ == "__main__":
    main()
