"""Bake four CC0 vehicle recordings into one crank-synchronous texture bank.
Offline only. Requires Python with NumPy, SciPy and ffmpeg on PATH.
Pass a directory containing the three MP3s listed below, named by sound ID.
Provenance and processing notes are in CREDITS.md. No network access at runtime.
"""
import argparse
import hashlib
from pathlib import Path
import subprocess

import numpy as np
from scipy import signal

# Canonical Freesound HQ previews, verified before decoding.
SOURCES = {
    # https://cdn.freesound.org/previews/433/433584_5618682-hq.mp3
    433584: "b5968ab90cf9d3a55be298fbd8ac8634b29823692f174d5202a4c9a42c32202b",
    # https://cdn.freesound.org/previews/33/33192_21830-hq.mp3
    33192: "5f1820e55a9189fe9e4b7f765dc5b06feeb364c75130036d600a0f2a69e43a0e",
    # https://cdn.freesound.org/previews/487/487553_9945386-hq.mp3
    487553: "2887403c4f76019c2b426e4de199a1580fc51b4b30ffd10170fee79c64104cd1",
}
RATE = 24000
PULSES = 64
SAMPLES = 256
OUTPUT = Path(__file__).resolve().parents[1] / "assets/audio/evo_i4.bin"


def decode(folder, sound_id):
    path = folder / f"{sound_id}.mp3"
    if hashlib.sha256(path.read_bytes()).hexdigest() != SOURCES[sound_id]:
        raise ValueError(f"Unexpected source file {path}")
    pcm = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(path),
                                   "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"])
    return np.frombuffer(pcm, "<f4").astype(float)


def loop(x, start, end, pulse_hz, tracked_order, band, fade=12):
    """Extract a stable part of a rev, then resample by firing angle, not time."""
    x = x[round(start * RATE):round(end * RATE)]
    centre = tracked_order * pulse_hz
    sos = signal.butter(3, [centre * .87, centre * 1.13], fs=RATE, btype="bandpass", output="sos")
    analytic = signal.hilbert(signal.sosfiltfilt(sos, x))
    angle = np.unwrap(np.angle(analytic)) / (2 * np.pi * tracked_order)
    angle = signal.savgol_filter(angle, 1921, 2)
    # Avoid filter edge transients. Crossfade the last pulses onto the first
    # at matching crank angles so no join is audible even at steady throttle.
    begin = round(angle[960]) - .16
    phase = begin + np.arange((PULSES + fade) * SAMPLES) / SAMPLES
    if np.min(np.diff(angle)) <= 0 or phase[-1] > angle[-720]:
        raise ValueError(f"Check pitch tracking at {start}s: {angle[-720]-begin:.1f} pulses")
    sos = signal.butter(3, band, fs=RATE, btype="bandpass", output="sos")
    y = np.interp(phase, angle, signal.sosfiltfilt(sos, x))
    k = fade * SAMPLES
    w = np.sin(np.linspace(0, np.pi / 2, k)) ** 2
    y[:k] = y[:k] * w + y[-k:] * (1 - w)
    y = y[:-k]
    y -= np.mean(y)
    # Limit upper orders before playback at high RPM and tame isolated peaks.
    f = np.fft.rfft(y)
    order = np.arange(len(f)) / PULSES
    f *= np.clip((36 - order) / 12, 0, 1)
    y = np.fft.irfft(f)
    y = np.tanh(y / (3.5 * np.std(y)))
    y -= y.mean()
    print(f"{start:5.2f}s  join {abs(y[-1]-y[0])/np.std(np.diff(y)):.2f} x RMS derivative")
    return y * (.20 / y.std())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    folder = parser.parse_args().directory
    tail, race, intake = (decode(folder, key) for key in (433584, 33192, 487553))
    layers = [
        loop(tail, 5.20, 7.20, 47, 1, [66, 1620]),
        loop(tail, 16.52, 17.51, 93, 2, [132, 3050]),
        loop(race, 8.57, 9.40, 148, 2, [215, 4600]),
        loop(intake, 11.94, 12.84, 90, 1, [268, 2900], fade=6),
    ]
    bank = np.column_stack(layers).astype("<f4")
    if not np.isfinite(bank).all() or np.max(np.abs(bank)) > 1.0:
        raise ValueError("Invalid sample range")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_bytes(bank.tobytes())


if __name__ == "__main__":
    main()
