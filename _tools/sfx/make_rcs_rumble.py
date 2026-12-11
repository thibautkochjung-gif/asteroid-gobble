"""RCS rumble loops for Asteroid Gobble (9 Dec 2026, replaces the puff / hold / release / tap set).

Usage: python make_rcs_rumble.py <output folder> [<source folder>, default ./source]. Needs numpy, scipy, ffmpeg.

One steady sound while any RCS nozzle fires: a low rumble carried by the hull, with the
compressed-air hiss of Thibaut's recordings (RCS 1 and RCS 2, their long bursts) sitting inside it.
No valve click at either end: the game fades the loop in and out.

- Rumble: noise shaped in the frequency domain over exactly one loop length, so it repeats with no
  seam. Mostly 30 to 180 Hz, a slow breathing in level, two faint hull resonances.
- Hiss: the steadiest stretch of a long burst, band-limited (hull: little above 5 kHz), its level
  flattened so the valve chatter and swells drop out, then looped with a crossfade.
- Mix: hiss about 14 dB under the rumble. Each loop at -16 LUFS (BS.1770), like the old hold loops.

Outputs, 48 kHz 16-bit mono: eng_rcs_rumble_loop_01..03, LOOP_LENGTH s each.
"""
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfiltfilt

SR = 48000
OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
SOURCE_DIR = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).parent / "source"
LOOP_LENGTH = 2.4 # s. The long bursts give about 2.8 s of steady hiss
XFADE = 0.25 # s, hiss loop seam
HISS_UNDER_RUMBLE = 14.0 # dB, RMS. Was 9: Thibaut wanted the rumble to lead
TARGET = -16.0 # LUFS, in the file. The game turns it down (RcsSound)
TAKES = [ # Hiss source and channel, the long burst it comes from (rough, s), rumble seed
	("RCS 1.wav", 0, (3.07, 6.04), 11),
	("RCS 2.wav", 1, (7.89, 10.82), 23),
	("RCS 2.wav", 1, (7.89, 10.82), 37), # Same stretch played backwards: hiss sounds the same, the waveform doesn't
]
REVERSED = 2 # Index of the take whose hiss runs backwards


def load(name, channel):
	path = str(SOURCE_DIR / name)
	raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"], capture_output=True).stdout
	return np.frombuffer(raw, dtype=np.float32).reshape(-1, 2).astype(float)[:, channel]


def k_weight(x):
	"""ITU-R BS.1770 K-weighting at 48 kHz."""
	from scipy.signal import lfilter
	b1 = [1.53512485958697, -2.69169618940638, 1.19839281085285]
	a1 = [1.0, -1.69065929318241, 0.73248077421585]
	b2 = [1.0, -2.0, 1.0]
	a2 = [1.0, -1.99004745483398, 0.99007225036621]
	return lfilter(b2, a2, lfilter(b1, a1, x))


def loudness(x):
	y = k_weight(np.concatenate([x, x])) # Twice round, so the filters' start-up doesn't count
	return -0.691 + 10 * np.log10(np.mean(y[len(x):] ** 2) + 1e-12)


def rms_db(x):
	return 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-12)


def envelope_db(x, win):
	w = int(win * SR)
	n = len(x) // w
	e = np.sqrt((x[: n * w].reshape(n, w) ** 2).mean(1))
	return 20 * np.log10(e + 1e-9)


def burst_span(x, t0, t1):
	"""Onset and valve cut of the burst roughly at [t0, t1] s, from its 5 ms envelope."""
	a = int(max(t0 - 0.05, 0) * SR)
	b = int((t1 + 0.05) * SR)
	e = envelope_db(x[a:b], 0.005)
	steady = np.percentile(e, 80)
	above = np.where(e > steady - 12)[0]
	to_s = lambda i: (a + i * int(0.005 * SR)) / SR
	return to_s(above[0]), to_s(above[-1] + 1)


def steadiest(x, t0, t1, length):
	"""Start of the window of `length` s inside [t0, t1] whose 20 ms envelope moves least."""
	e = envelope_db(x[int(t0 * SR): int(t1 * SR)], 0.02)
	k = int(length / 0.02)
	spreads = [np.std(e[i:i + k]) for i in range(len(e) - k)]
	return t0 + int(np.argmin(spreads)) * 0.02


def periodic_noise(n, shape, rng):
	"""Noise of n samples whose spectrum follows shape(freqs). Built with one FFT, so it loops exactly."""
	freqs = np.fft.rfftfreq(n, 1 / SR)
	spec = (rng.standard_normal(len(freqs)) + 1j * rng.standard_normal(len(freqs))) * shape(freqs)
	spec[0] = 0
	y = np.fft.irfft(spec, n)
	return y / np.sqrt(np.mean(y ** 2))


def band(f, lo, hi, order=4):
	"""Smooth band-pass magnitude: Butterworth-like skirts on both sides."""
	f = np.maximum(f, 1e-3)
	return 1 / np.sqrt(1 + (lo / f) ** (2 * order)) / np.sqrt(1 + (f / hi) ** (2 * order))


def peak(f, centre, q):
	f = np.maximum(f, 1e-3)
	return 1 / np.sqrt(1 + (q * (f / centre - centre / f)) ** 2)


def make_rumble(n, seed):
	rng = np.random.default_rng(seed)
	# Body: 30 to 180 Hz with a gentle tilt, so the bottom carries most of it
	body = periodic_noise(n, lambda f: band(f, 30, 180, 3) * (60 / np.maximum(f, 30)) ** 0.5, rng)
	# Hull resonances: faint, narrow
	ring = periodic_noise(n, lambda f: peak(f, 118, 9) + 0.6 * peak(f, 310, 12), rng)
	# Low-mid weight so it reads on small speakers too, well under the body
	mid = periodic_noise(n, lambda f: band(f, 180, 600, 2), rng)
	y = body + 0.25 * ring + 0.3 * mid
	# Slow breathing in level: whole cycles per loop, so the seam stays clean
	t = np.arange(n) / SR
	cycles = rng.integers(2, 4)
	phase = rng.uniform(0, 2 * np.pi)
	y *= 1 + 0.08 * np.sin(2 * np.pi * cycles * t / (n / SR) + phase)
	return y / np.sqrt(np.mean(y ** 2))


def make_hiss(x, start, n):
	"""A flattened, hull-filtered loop of the recorded hiss starting at `start` s."""
	xf = int(XFADE * SR)
	seg = x[int(start * SR): int(start * SR) + n + xf].copy()
	assert len(seg) == n + xf, (start, len(seg), n + xf)
	# Through the hull: no rumble of its own (the rumble layer has that), little above 5 kHz
	seg = sosfiltfilt(butter(2, 250, "highpass", fs=SR, output="sos"), seg)
	seg = sosfiltfilt(butter(4, 5000, "lowpass", fs=SR, output="sos"), seg)
	# Flatten the level: divide by a smoothed envelope (40 ms), so chatter and swells drop out
	w = int(0.04 * SR)
	power = np.convolve(seg ** 2, np.ones(w) / w, mode="same")
	env = np.sqrt(np.maximum(power, 1e-12))
	seg = seg / env * np.median(env)
	# Seam: the end crossfades into the start (equal power, uncorrelated noise)
	loop = seg[:n].copy()
	ramp = np.linspace(0, 1, xf)
	loop[:xf] = seg[:xf] * np.sqrt(ramp) + seg[n:n + xf] * np.sqrt(1 - ramp)
	return loop / np.sqrt(np.mean(loop ** 2))


def save(name, y):
	wavfile.write(OUT / f"{name}.wav", SR, (np.clip(y, -1, 1) * 32767).astype(np.int16))


n = int(LOOP_LENGTH * SR)
report = {}

for i, (name, channel, rough, seed) in enumerate(TAKES, 1):
	x = load(name, channel)
	on, valve = burst_span(x, *rough)
	start = steadiest(x, on + 0.08, valve - 0.08, LOOP_LENGTH + XFADE)

	if i - 1 == REVERSED:
		x = x[::-1].copy()
		start = len(x) / SR - start - LOOP_LENGTH - XFADE

	hiss = make_hiss(x, start, n)
	rumble = make_rumble(n, seed)
	y = rumble + hiss * 10 ** (-HISS_UNDER_RUMBLE / 20)
	y *= 10 ** ((TARGET - loudness(y)) / 20)
	peak_db = 20 * np.log10(np.abs(y).max())

	if peak_db > -1.0:
		y *= 10 ** ((-1.0 - peak_db) / 20)

	file = f"eng_rcs_rumble_loop_{i:02d}"
	save(file, y)
	seam = abs(y[-1] - y[0])
	report[file] = dict(src=name, hiss_start=round(start, 3), I=round(loudness(y), 1), peak=round(20 * np.log10(np.abs(y).max()), 1), seam_jump=round(seam, 4), typical_step=round(np.abs(np.diff(y)).mean(), 4), env_spread_db=round(float(np.std(envelope_db(y, 0.05))), 2))

print(json.dumps(report, indent=1))
