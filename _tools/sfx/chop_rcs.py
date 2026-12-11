"""RCS sounds for Asteroid Gobble, cut from Thibaut's recordings (9 Dec 2026).

Usage: python chop_rcs.py <output folder> [<source folder>, default ./source]. Needs numpy, scipy, ffmpeg.
Sources (in source/): RCS 1, RCS 2, RCS 3 (only its last 5 bursts: the earlier ones are saturated),
RCS 4 (short tap). Each source becomes mono from one channel: RCS 1's channels are out of phase,
so a mono mix would sound hollow.

Outputs, 48 kHz 16-bit mono:
- eng_rcs_puff_01..10: whole short bursts (attack, hiss, valve cut). Long bursts are shortened to
  MAX_PUFF by splicing their own valve cut onto the attack.
- eng_rcs_hold_loop_01..03: steady middles of the long bursts, made seamless with a crossfade.
- eng_rcs_release_01..05: the end of long bursts (last bit of steady hiss, valve cut, decay).
- eng_rcs_tap: RCS 4, trimmed.
Every file of one kind is brought to the same loudness (BS.1770), so takes don't jump in level.
"""
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import lfilter

SR = 48000
OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
SOURCE_DIR = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).parent / "source"
SRC = {
	"rcs1": str(SOURCE_DIR / "RCS 1.wav"),
	"rcs2": str(SOURCE_DIR / "RCS 2.wav"),
	"rcs3": str(SOURCE_DIR / "RCS 3 - Only use last 5 bursts.wav"),
	"rcs4": str(SOURCE_DIR / "RCS 4 - short tap.wav"),
}
CHANNEL = { "rcs1": 0, "rcs2": 1, "rcs3": None, "rcs4": 0 } # None: mix (channels match)
MAX_PUFF = 0.3 # s
PRE_ROLL = 0.003 # s kept before the onset
FADE_IN = 0.002
FADE_OUT = 0.02


def load(name):
	raw = subprocess.run(["ffmpeg", "-v", "error", "-i", SRC[name], "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"], capture_output=True).stdout
	x = np.frombuffer(raw, dtype=np.float32).reshape(-1, 2).astype(float)
	ch = CHANNEL[name]
	return x.mean(1) if ch is None else x[:, ch]


def k_weight(x):
	"""ITU-R BS.1770 K-weighting at 48 kHz."""
	b1 = [1.53512485958697, -2.69169618940638, 1.19839281085285]
	a1 = [1.0, -1.69065929318241, 0.73248077421585]
	b2 = [1.0, -2.0, 1.0]
	a2 = [1.0, -1.99004745483398, 0.99007225036621]
	return lfilter(b2, a2, lfilter(b1, a1, x))


def loudness(x):
	"""Mean K-weighted loudness, in LUFS, over the whole clip."""
	y = k_weight(x)
	return -0.691 + 10 * np.log10(np.mean(y ** 2) + 1e-12)


def max_momentary(x):
	"""Loudest 400 ms window (or the whole clip if shorter), in LUFS."""
	y = k_weight(x) ** 2
	w = int(0.4 * SR)

	if len(y) <= w:
		return -0.691 + 10 * np.log10(y.mean() + 1e-12)

	c = np.cumsum(np.concatenate([[0], y]))
	m = (c[w:] - c[:-w]) / w
	return -0.691 + 10 * np.log10(m.max() + 1e-12)


def envelope_db(x, win=0.005):
	w = int(win * SR)
	n = len(x) // w
	e = np.sqrt((x[: n * w].reshape(n, w) ** 2).mean(1))
	return 20 * np.log10(e + 1e-9), w


def burst_edges(x, around_start, around_end, after=0.05):
	"""Precise onset and valve cut of the burst roughly at [around_start, around_end] s."""
	a = int(max(around_start - 0.05, 0) * SR)
	b = int(min(around_end + after, len(x) / SR) * SR)
	seg = x[a:b]
	e, w = envelope_db(seg)
	steady = np.percentile(e, 80)
	on = np.argmax(e > steady - 25)
	above = np.where(e > steady - 12)[0]
	cut = above[-1] + 1
	floor = np.percentile(e, 5)
	tail = cut

	while tail < len(e) and e[tail] > floor + 4:
		tail += 1

	to_s = lambda i: (a + i * w) / SR
	return to_s(on), to_s(cut), to_s(min(tail + 2, len(e)))


def fade(y, fin=FADE_IN, fout=FADE_OUT):
	y = y.copy()
	i, o = int(fin * SR), int(fout * SR)

	if i > 0:
		y[:i] *= np.linspace(0, 1, i)

	if o > 0:
		y[-o:] *= np.linspace(1, 0, o)

	return y


def cut(x, t0, t1):
	return x[int(t0 * SR): int(t1 * SR)]


def make_puff(x, rough):
	on, valve, tail = burst_edges(x, *rough)
	start = on - PRE_ROLL
	clip = cut(x, start, tail)

	if valve - on > MAX_PUFF:
		# Keep the attack, then cross into the burst's own last 90 ms of hiss and its valve cut.
		xf = int(0.02 * SR)
		head = cut(x, start, on + MAX_PUFF - 0.09)
		end = cut(x, valve - 0.09 - xf / SR, tail)
		ramp = np.sqrt(np.linspace(0, 1, xf))
		mid = head[-xf:] * ramp[::-1] + end[:xf] * ramp
		clip = np.concatenate([head[:-xf], mid, end[xf:]])

	return fade(clip), on, valve, tail


def make_loop(x, t0, t1, length):
	"""Seamless loop from a steady stretch: the end is crossfaded into the start (equal power, uncorrelated noise)."""
	xf = int(0.25 * SR)
	n = int(length * SR)
	seg = cut(x, t0, t0 + length + xf / SR)
	assert len(seg) >= n + xf and t0 + length + xf / SR <= t1 + 1e-6, (t0, t1, length)
	loop = seg[:n].copy()
	ramp = np.linspace(0, 1, xf)
	loop[:xf] = seg[:xf] * np.sqrt(ramp) + seg[n:n + xf] * np.sqrt(1 - ramp)
	return loop


def steadiest(x, t0, t1, length, xf=0.25):
	"""Start time of the steadiest window of length+xf inside [t0, t1]."""
	e, w = envelope_db(cut(x, t0, t1), 0.02)
	k = int((length + xf) / 0.02)
	best, best_i = 1e9, 0

	for i in range(0, len(e) - k):
		v = np.std(e[i:i + k])

		if v < best:
			best, best_i = v, i

	return t0 + best_i * 0.02, best


def to_level(y, target, measure, peak_db=-1.0):
	g = 10 ** ((target - measure(y)) / 20)
	y = y * g
	peak = np.abs(y).max()
	ceiling = 10 ** (peak_db / 20)

	if peak > ceiling:
		y *= ceiling / peak # Never past the ceiling: this take ends up a bit quieter

	return y


def save(name, y):
	wavfile.write(OUT / f"{name}.wav", SR, (np.clip(y, -1, 1) * 32767).astype(np.int16))


src = { k: load(k) for k in SRC }
report = {}

# --- Puffs: RCS 1's short bursts (not the first two: limited flat) and RCS 3's last five
PUFF_ROUGH = [
	("rcs1", (0.90, 1.13)), ("rcs1", (2.74, 2.97)), ("rcs1", (6.16, 6.43)), ("rcs1", (6.63, 6.90)), ("rcs1", (7.04, 7.28)),
	("rcs3", (8.85, 9.06)), ("rcs3", (9.27, 9.45)), ("rcs3", (10.03, 10.61)), ("rcs3", (10.87, 11.02)), ("rcs3", (11.60, 12.05)),
]
PUFF_TARGET = -14.0 # Loudest moment, LUFS, in the file. The game turns it down (RcsSound)
puffs = []

for i, (name, rough) in enumerate(PUFF_ROUGH, 1):
	clip, on, valve, tail = make_puff(src[name], rough)
	clip = to_level(clip, PUFF_TARGET, max_momentary)
	save(f"eng_rcs_puff_{i:02d}", clip)
	puffs.append(clip)
	report[f"eng_rcs_puff_{i:02d}"] = dict(src=name, onset=round(on, 3), valve=round(valve, 3), len=round(len(clip) / SR, 3), maxM=round(max_momentary(clip), 1), peak=round(20 * np.log10(np.abs(clip).max()), 1))

# --- Hold loops: the steady middles of the long bursts
LOOP_SOURCES = [("rcs1", (3.07, 6.04), 2.0), ("rcs2", (7.89, 10.82), 2.0)] # RCS 1's 1.35 s burst never settles (7.7 dB swing): left out
LOOP_TARGET = -16.0 # LUFS, in the file
loops = []

for i, (name, rough, length) in enumerate(LOOP_SOURCES, 1):
	x = src[name]
	on, valve, _ = burst_edges(x, *rough)
	t0, spread = steadiest(x, on + 0.08, valve - 0.08, length)
	loop = make_loop(x, t0, valve - 0.08, length)
	loop = to_level(loop, LOOP_TARGET, loudness)
	save(f"eng_rcs_hold_loop_{i:02d}", loop)
	loops.append(loop)
	jump = abs(loop[-1] - loop[0])
	report[f"eng_rcs_hold_loop_{i:02d}"] = dict(src=name, start=round(t0, 3), len=length, env_spread_db=round(spread, 2), I=round(loudness(loop), 1), peak=round(20 * np.log10(np.abs(loop).max()), 1), seam_jump=round(jump, 4), typical_step=round(np.abs(np.diff(loop)).mean(), 4))

# --- Releases: the end of each long burst
RELEASE_SOURCES = [ # Source, rough burst, how far past it to look for the tail (not into the next burst)
	("rcs1", (1.33, 2.68), 0.05), ("rcs1", (3.07, 6.04), 0.1), ("rcs2", (3.06, 3.91), 0.1), ("rcs2", (5.94, 6.69), 0.1), ("rcs2", (7.89, 10.82), 0.1),
]
RELEASE_LEAD = 0.06 # s of steady hiss kept before the valve cut, to cross from the loop
releases = []

for i, (name, rough, after) in enumerate(RELEASE_SOURCES, 1):
	x = src[name]
	on, valve, tail = burst_edges(x, *rough, after=after)
	clip = fade(cut(x, valve - RELEASE_LEAD, tail), fin=0.015)
	# Same gain as a loop from this source would get, so the hiss doesn't jump when the loop hands over
	lead = cut(x, valve - 0.5, valve - 0.05)
	clip = clip * 10 ** ((LOOP_TARGET - loudness(lead)) / 20)
	clip = clip * min(1.0, 10 ** (-1 / 20) / np.abs(clip).max())
	save(f"eng_rcs_release_{i:02d}", clip)
	releases.append(clip)
	report[f"eng_rcs_release_{i:02d}"] = dict(src=name, valve=round(valve, 3), len=round(len(clip) / SR, 3), peak=round(20 * np.log10(np.abs(clip).max()), 1))

# --- The tap (RCS 4)
x = src["rcs4"]
e, w = envelope_db(x)
on = np.argmax(e > e.max() - 30) * w / SR
floor = np.percentile(e, 5)
end_i = np.where(e > floor + 6)[0][-1]
tap = fade(cut(x, on - PRE_ROLL, (end_i + 4) * w / SR), fout=0.1)
TAP_TARGET = -14.0
tap = to_level(tap, TAP_TARGET, max_momentary)
save("eng_rcs_tap", tap)
report["eng_rcs_tap"] = dict(src="rcs4", onset=round(on, 3), len=round(len(tap) / SR, 3), maxM=round(max_momentary(tap), 1), peak=round(20 * np.log10(np.abs(tap).max()), 1))

print(json.dumps(report, indent=1))
