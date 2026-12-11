"""Breaching lance and demolition charge SFX for Asteroid Gobble (SFX Style Guide). Round 2.

Two versions (a, b) of each sound, one take each, for listening before takes are made.

Lance
tool_lance_fire        Aboard   heavy pneumatic shot through a steel launcher, recoil, 0.5 s
tool_lance_reel_loop   Aboard   cable paying out from the drum while the lance flies, seamless 1 s loop
tool_lance_hit         Contact  lance biting into the rock, the cable snapping taut, the drum braking
cpu_lance_fuse         Cockpit  1.5 s fuse (lance_round fuse_time), counted down on the panel
space_lance_blast      Outside  kept from round 1 (liked)

Charges
soft_charge_launch     Aboard   rack throwing a charge out: latch, gas pop, light steel ring. No sound when it sticks
cpu_charge_signal      Cockpit  detonation signal received, just before the blast
space_charge_blast     Outside  charges going off at a distance
space_charge_blast_contact Contact  the same on a rock the ship touches
space_rock_split       Outside  the rock parting along the charge line

Round 1 used plain sine "modes" for metal, which read as wood (short, hollow, no high ring).
Metal here goes through resonant filters excited by noise, with inharmonic partials in the
600 Hz to 4 kHz range and longer decays.
"""
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, lfilter, sosfiltfilt

SR = 48000
OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(20261211)


# ---------- helpers


def n(seconds):
	return int(seconds * SR)


def t_axis(seconds):
	return np.arange(n(seconds)) / SR


def lp(x, f, order=2):
	return sosfiltfilt(butter(order, f, "lowpass", fs=SR, output="sos"), x)


def hp(x, f, order=2):
	return sosfiltfilt(butter(order, f, "highpass", fs=SR, output="sos"), x)


def bp(x, lo, hi, order=2):
	return sosfiltfilt(butter(order, [lo, hi], "bandpass", fs=SR, output="sos"), x)


def noise(seconds):
	return rng.standard_normal(n(seconds))


def env_ad(seconds, attack, decay, power=1.0):
	"""Linear attack, exponential decay (time constant `decay`)."""
	t = t_axis(seconds)
	a = np.clip(t / max(attack, 1e-4), 0, 1) ** power
	d = np.exp(-np.maximum(t - attack, 0) / decay)
	return a * d


def place(buf, x, at):
	"""Adds a layer at `at` s. The layer's end gets a 20 ms fade, so a ring cut short never clicks."""
	i = n(at)
	end = min(len(buf), i + len(x))
	seg = x[:end - i].copy()
	f = min(n(0.02), len(seg))
	seg[-f:] *= np.linspace(1, 0, f)
	buf[i:end] += seg


def norm(x):
	return x / (np.abs(x).max() + 1e-12)


def thump(seconds, f0, f1, glide, decay, attack=0.002):
	"""Sine body whose pitch falls from f0 to f1. Kept as a minor layer under noise bodies."""
	t = t_axis(seconds)
	f = f1 + (f0 - f1) * np.exp(-t / glide)
	return np.sin(2 * np.pi * np.cumsum(f) / SR) * env_ad(seconds, attack, decay)


def resonator(x, f, decay):
	"""Two-pole resonant filter: rings at f, amplitude falls by e every `decay` s."""
	r = np.exp(-1 / (decay * SR))
	w = 2 * np.pi * f / SR
	return lfilter([1 - r], [1, -2 * r * np.cos(w), r * r], x)


def metal(seconds, freqs, decays, amps, strike=0.003, jitter=0.015):
	"""A steel part struck once: a short noise strike through inharmonic resonators."""
	ex = np.zeros(n(seconds))
	s = noise(strike) * np.linspace(1, 0, n(strike))
	ex[:len(s)] = s
	out = np.zeros_like(ex)
	for f, d, a in zip(freqs, decays, amps):
		out += a * norm(resonator(ex, f * (1 + jitter * rng.uniform(-1, 1)), d))
	return out


def click(seconds, lo, hi, decay):
	"""A tiny filtered impulse: relay, latch, solenoid."""
	return bp(noise(seconds), lo, hi, 2) * env_ad(seconds, 0.0003, decay)


def rattle(seconds, start, stop, rate, lo, hi, level):
	"""Loose bits knocking inside the hull: sparse small clicks thinning out."""
	out = np.zeros(n(seconds))
	tt = start
	while tt < stop:
		fade = 1 - (tt - start) / (stop - start)
		place(out, click(0.03, lo, hi, rng.uniform(0.003, 0.008)) * level * fade * rng.uniform(0.4, 1), tt)
		tt += rng.exponential(1 / rate)
	return out


def grains(seconds, start, stop, rate0, rate1, lo, hi, dur, level, decay_curve=1.0):
	"""Dense, irregular little bursts: crumbling, grinding, debris."""
	out = np.zeros(n(seconds))
	tt = start
	while tt < stop:
		k = (tt - start) / (stop - start)
		g = norm(bp(noise(dur * 3), lo, hi, 2) * env_ad(dur * 3, 0.001, dur * rng.uniform(0.5, 1.5))) * 0.25
		place(out, g * level * rng.uniform(0.2, 1) * (1 - k) ** decay_curve, tt)
		tt += rng.exponential(1 / (rate0 + (rate1 - rate0) * k))
	return out


def pip(seconds, f, level=1.0):
	"""A small cockpit speaker beep: square-ish tone, band-limited like a cheap speaker."""
	t = t_axis(seconds)
	x = np.sign(np.sin(2 * np.pi * f * t)) * 0.6 + np.sin(2 * np.pi * f * t) * 0.4
	e = np.clip(t / 0.003, 0, 1) * np.clip((seconds - t) / 0.006, 0, 1)
	return bp(x * e, 500, 5000, 2) * level


def finish(x, fade_out=0.03, peak_db=-1.0, top=8000):
	"""Soft highs, DC out, no silence in front, short fade at the end, peak at -1 dBFS."""
	x = lp(x, top, 2)
	x = hp(x, 25, 2)
	nz = np.flatnonzero(np.abs(x) > np.abs(x).max() * 1e-3)
	x = x[nz[0]:]
	f = n(fade_out)
	x[-f:] *= np.linspace(1, 0, f) ** 2
	return x / np.abs(x).max() * 10 ** (peak_db / 20)


def make_loop(fn, seconds, xfade=0.25):
	"""Renders seconds + xfade and folds the tail onto the head (equal power): a seamless loop."""
	x = lp(hp(fn(seconds + xfade + 0.2), 25), 8000)[n(0.1):]
	L, X = n(seconds), n(xfade)
	out = x[:L].copy()
	a = np.linspace(0, np.pi / 2, X)
	out[:X] = x[:X] * np.sin(a) + x[L:L + X] * np.cos(a)
	return out / np.abs(out).max() * 10 ** (-1 / 20)


def save(name, x):
	wavfile.write(OUT / f"{name}.wav", SR, (np.clip(x, -1, 1) * 32767).astype(np.int16))


# ---------- tool_lance_fire (Aboard)
# a: pneumatic cannon. Solenoid valve slams open, a hard blast of gas down a steel tube, the tube
#    rings, the mount kicks the hull, the breech clanks back.
# b: harder, brighter: the lance's steel butt is struck by a hammer piston (bright ring), a longer
#    gas blast with a hiss tail, a deeper hull kick, the breech re-latching at the end.


def lance_fire_a():
	L = 0.55
	out = np.zeros(n(L))
	place(out, metal(0.05, [2300, 3600], [0.012, 0.008], [1, 0.6]) * 0.25, 0.0)
	blast = bp(noise(0.25), 180, 4500, 2) * env_ad(0.25, 0.002, 0.045)
	place(out, blast * 0.8, 0.004)
	punch = lp(noise(0.3), 220, 4) * env_ad(0.3, 0.003, 0.06)
	place(out, punch * 1.6, 0.004)
	place(out, thump(0.3, 75, 45, 0.02, 0.08) * 0.35, 0.004)
	tube = metal(0.5, [640, 1490, 2610, 3920], [0.22, 0.16, 0.1, 0.07], [1, 0.75, 0.5, 0.3])
	place(out, tube * 0.35, 0.005)
	clank = metal(0.3, [410, 980, 1870, 2950], [0.1, 0.08, 0.05, 0.035], [1, 0.7, 0.5, 0.3]) \
		+ lp(noise(0.3), 1500) * env_ad(0.3, 0.0005, 0.006) * 0.6
	place(out, clank * 0.4, 0.085)
	place(out, rattle(L, 0.11, 0.4, 30, 1500, 4000, 0.05), 0.0)
	return finish(out, 0.05)


def lance_fire_b():
	L = 0.6
	out = np.zeros(n(L))
	strike = metal(0.5, [880, 2070, 3310, 4720], [0.26, 0.18, 0.12, 0.08], [1, 0.8, 0.55, 0.35]) \
		+ hp(noise(0.5), 2000) * env_ad(0.5, 0.0003, 0.003) * 0.8
	place(out, strike * 0.45, 0.0)
	blast = bp(noise(0.35), 150, 3500, 2) * env_ad(0.35, 0.003, 0.06)
	place(out, blast * 0.75, 0.006)
	hiss = bp(noise(0.35), 1200, 5000, 2) * env_ad(0.35, 0.04, 0.09)
	place(out, hiss * 0.12, 0.05)
	punch = lp(noise(0.4), 160, 4) * env_ad(0.4, 0.004, 0.09)
	place(out, punch * 1.9, 0.006)
	place(out, thump(0.4, 65, 38, 0.03, 0.11) * 0.4, 0.006)
	latch = metal(0.2, [1250, 2900, 4100], [0.04, 0.03, 0.02], [1, 0.6, 0.3]) \
		+ lp(noise(0.2), 900) * env_ad(0.2, 0.0005, 0.008) * 0.7
	place(out, latch * 0.22, 0.38)
	place(out, latch * 0.16, 0.415)
	return finish(out, 0.05)


# ---------- tool_lance_reel_loop (Aboard, seamless 1 s)
# a: grappling-hook winch freewheeling: drum whir, pawl ratchet ticking fast, cable hissing
#    through the fairlead.
# b: braked drum, no ratchet: smoother whir with a bearing whine and the cable rubbing.

REEL_HZ = 24.0 # drum turns per second, whole number per loop


def reel_a(seconds):
	t = t_axis(seconds)
	rot = 0.5 + 0.5 * np.sin(2 * np.pi * REEL_HZ * t)
	whir = bp(noise(seconds), 300, 1400, 2) * (0.6 + 0.4 * rot)
	rumble = lp(noise(seconds), 140, 4) * (0.7 + 0.3 * rot)
	cable = bp(noise(seconds), 1800, 4500, 2) * 0.25
	out = whir * 0.5 + rumble * 1.2 + cable
	tick = metal(0.04, [2400, 3700], [0.006, 0.004], [1, 0.5]) + click(0.04, 600, 2000, 0.003)
	k = 0.0
	while k < seconds:
		place(out, tick * 0.6 * rng.uniform(0.8, 1.0), k)
		k += 1 / (REEL_HZ * 2) * (1 + 0.04 * rng.uniform(-1, 1))
	return out


def reel_b(seconds):
	t = t_axis(seconds)
	rot = 0.5 + 0.5 * np.sin(2 * np.pi * REEL_HZ * t)
	whir = bp(noise(seconds), 250, 1100, 2) * (0.55 + 0.45 * rot)
	rumble = lp(noise(seconds), 120, 4) * (0.6 + 0.4 * rot)
	whine = np.sin(2 * np.pi * 1032 * t) * 0.03 + np.sin(2 * np.pi * 2064 * t) * 0.012
	rub = bp(noise(seconds), 900, 3000, 2) * (0.5 + 0.5 * lp(np.abs(noise(seconds)), 6))
	return whir * 0.6 + rumble * 1.4 + whine + rub * 0.3


# ---------- tool_lance_hit (Contact, through the cable)
# a: dull bite into rock, then the cable snaps taut (a low steel twang) and the drum's brake
#    clamps with a clunk aboard.
# b: the lance grinds in for a moment (gritty crunch), shorter twang, heavier brake clunk.


def cable_twang(seconds, f, decay):
	t = t_axis(seconds)
	drift = 1 + 0.03 * np.exp(-t / 0.05)
	out = np.zeros_like(t)
	for k, a in zip(range(1, 7), [1, 0.6, 0.45, 0.3, 0.2, 0.12]):
		fk = f * k * (1 + 0.004 * k * k)
		out += a * np.sin(2 * np.pi * np.cumsum(fk * drift) / SR) * np.exp(-t / (decay / k ** 0.5))
	return out


def lance_hit_a():
	L = 0.7
	out = np.zeros(n(L))
	bite = lp(noise(0.15), 600, 2) * env_ad(0.15, 0.002, 0.025)
	place(out, bite * 0.9, 0.0)
	place(out, cable_twang(0.6, 62, 0.22) * 0.5, 0.02)
	brake = metal(0.3, [330, 820, 1560], [0.07, 0.05, 0.03], [1, 0.6, 0.3]) \
		+ lp(noise(0.3), 300, 4) * env_ad(0.3, 0.002, 0.04) * 1.2
	place(out, brake * 0.6, 0.04)
	return finish(out, 0.06, top=6000)


def lance_hit_b():
	L = 0.75
	out = np.zeros(n(L))
	crunch = grains(0.3, 0.0, 0.18, 300, 120, 200, 1600, 0.004, 1.0)
	place(out, crunch * 0.7, 0.0)
	place(out, lp(noise(0.2), 400, 4) * env_ad(0.2, 0.003, 0.04) * 1.2, 0.0)
	place(out, cable_twang(0.5, 74, 0.15) * 0.4, 0.12)
	brake = metal(0.35, [260, 690, 1340], [0.09, 0.06, 0.04], [1, 0.6, 0.3]) \
		+ lp(noise(0.35), 250, 4) * env_ad(0.35, 0.002, 0.06) * 1.6
	place(out, brake * 0.75, 0.14)
	return finish(out, 0.06, top=6000)


# ---------- cpu_lance_fuse (Cockpit, 1.5 s, ends where the blast comes in)
# a: a relay ticking on the panel, faster and faster.
# b: a tick-tock pair on two relay pitches, speeding up, last tick doubled.

FUSE = 1.5


def fuse_ticks(intervals_from, intervals_to):
	times = []
	tt = 0.0
	while tt < FUSE - 0.06:
		times.append(tt)
		k = tt / FUSE
		tt += intervals_from + (intervals_to - intervals_from) * k ** 1.5
	return times


def relay_tick(lo, hi):
	return click(0.04, lo, hi, 0.0025) + lp(noise(0.04), 300) * env_ad(0.04, 0.0005, 0.004) * 0.3


def fuse_a():
	out = np.zeros(n(FUSE))
	for tt in fuse_ticks(0.25, 0.06):
		place(out, relay_tick(1500, 4500) * rng.uniform(0.85, 1), tt)
	return finish(out, 0.01)


def fuse_b():
	out = np.zeros(n(FUSE))
	times = fuse_ticks(0.22, 0.07)
	for i, tt in enumerate(times):
		lo, hi = (1800, 5000) if i % 2 == 0 else (1100, 3200)
		place(out, relay_tick(lo, hi), tt)
	place(out, relay_tick(1800, 5000), times[-1] + 0.03)
	return finish(out, 0.01)


# ---------- soft_charge_launch (Aboard). No sound where the charge sticks.
# a: spring-latch mortar: latch trips (bright click), short gas pop, the small launch tube rings,
#    a light kick through the hull.
# b: the rack indexes the next charge (ratchet clack), then a tighter, drier pop and a lighter ring.


def charge_launch_a():
	L = 0.4
	out = np.zeros(n(L))
	place(out, metal(0.05, [2800, 4300], [0.01, 0.007], [1, 0.5]) * 0.3, 0.0)
	pop = bp(noise(0.12), 250, 3500, 2) * env_ad(0.12, 0.0015, 0.02)
	place(out, pop * 0.8, 0.012)
	place(out, lp(noise(0.2), 200, 4) * env_ad(0.2, 0.002, 0.035) * 1.3, 0.012)
	tube = metal(0.35, [1120, 2540, 3980], [0.12, 0.08, 0.05], [1, 0.6, 0.35])
	place(out, tube * 0.3, 0.013)
	return finish(out, 0.04)


def charge_launch_b():
	L = 0.42
	out = np.zeros(n(L))
	ratchet = metal(0.06, [1900, 3100], [0.015, 0.01], [1, 0.6]) + click(0.06, 500, 1600, 0.004)
	place(out, ratchet * 0.25, 0.0)
	place(out, ratchet * 0.2, 0.045)
	pop = bp(noise(0.1), 400, 4000, 2) * env_ad(0.1, 0.001, 0.014)
	place(out, pop * 0.8, 0.11)
	place(out, lp(noise(0.2), 220, 4) * env_ad(0.2, 0.002, 0.03) * 1.1, 0.11)
	place(out, metal(0.3, [1480, 3270], [0.09, 0.06], [1, 0.5]) * 0.25, 0.111)
	return finish(out, 0.04)


# ---------- cpu_charge_signal (Cockpit). Plays on the hold, the blast comes right after.
# a: two quick rising pips from the panel speaker: "signal received".
# b: the transmitter relay clacks, a short squelch blip, then one pip.


def signal_a():
	out = np.zeros(n(0.24))
	place(out, pip(0.06, 1500), 0.0)
	place(out, pip(0.08, 2000), 0.09)
	return finish(out, 0.01, peak_db=-9.0, top=6000)


def signal_b():
	out = np.zeros(n(0.28))
	place(out, relay_tick(900, 3000) * 0.8, 0.0)
	sq = bp(noise(0.05), 1000, 4000, 2) * env_ad(0.05, 0.002, 0.012)
	place(out, sq * 0.35, 0.02)
	place(out, pip(0.12, 1750), 0.11)
	return finish(out, 0.01, peak_db=-9.0, top=6000)


# ---------- space_lance_blast (Outside), unchanged from round 1


def lance_blast_a():
	L = 1.1
	out = np.zeros(n(L))
	place(out, thump(L, 55, 30, 0.08, 0.22, attack=0.02) * 1.0, 0.0)
	place(out, lp(noise(L), 160, 4) * env_ad(L, 0.03, 0.12) * 0.6, 0.0)
	place(out, lp(noise(L), 90, 4) * env_ad(L, 0.12, 0.35) * 0.7, 0.05)
	return finish(out, 0.15, top=380)


def lance_blast_b():
	L = 1.15
	out = np.zeros(n(L))
	place(out, lp(noise(0.15), 350, 4) * env_ad(0.15, 0.008, 0.02) * 0.45, 0.0)
	place(out, thump(1.0, 62, 28, 0.06, 0.2, attack=0.018) * 1.1, 0.07)
	place(out, lp(noise(L), 110, 4) * env_ad(L, 0.1, 0.3) * 0.6, 0.09)
	for at in np.sort(rng.uniform(0.22, 0.85, 6)):
		k = thump(0.2, rng.uniform(80, 130), 50, 0.02, rng.uniform(0.03, 0.06), attack=0.008)
		place(out, k * rng.uniform(0.12, 0.25) * (1.2 - at), at)
	return finish(out, 0.15, top=380)


# ---------- space_charge_blast (Outside). Noise bodies, not tones: a thud, not a kick drum.
# a: one dense muffled thud and a short low rumble.
# b: the thud and then rock crumbling for a moment, felt in the lows.


def charge_blast_a():
	L = 0.9
	out = np.zeros(n(L))
	place(out, lp(noise(L), 300, 4) * env_ad(L, 0.008, 0.045) * 1.0, 0.0)
	place(out, lp(noise(L), 140, 4) * env_ad(L, 0.012, 0.1) * 1.4, 0.0)
	place(out, lp(noise(L), 70, 4) * env_ad(L, 0.04, 0.22) * 1.2, 0.01)
	place(out, thump(0.4, 70, 45, 0.02, 0.06, attack=0.01) * 0.25, 0.0)
	return finish(out, 0.1, top=400)


def charge_blast_b():
	L = 1.0
	out = np.zeros(n(L))
	place(out, lp(noise(L), 320, 4) * env_ad(L, 0.007, 0.04) * 1.0, 0.0)
	place(out, lp(noise(L), 150, 4) * env_ad(L, 0.01, 0.09) * 1.4, 0.0)
	place(out, lp(noise(L), 75, 4) * env_ad(L, 0.04, 0.18) * 1.0, 0.01)
	place(out, grains(L, 0.08, 0.7, 120, 30, 40, 300, 0.01, 0.6, 1.5), 0.0)
	return finish(out, 0.1, top=400)


# ---------- space_charge_blast_contact (Contact)
# a: hard crack through the hull, a short steel boom (dense, not ringing like a bell), rock
#    crunching, loose parts rattling.
# b: two cracks a few ms apart (two charges), a heavier boom, debris pelting the hull.


def hull_hit(seconds, base, decay):
	return metal(seconds, [base, base * 2.13, base * 3.41, base * 5.02, base * 7.3],
			[decay, decay * 0.8, decay * 0.6, decay * 0.45, decay * 0.3], [1, 0.8, 0.6, 0.4, 0.25], strike=0.006)


def charge_contact_a():
	L = 1.2
	out = np.zeros(n(L))
	place(out, lp(noise(0.08), 7000, 2) * env_ad(0.08, 0.0003, 0.006) * 1.0, 0.0)
	place(out, lp(noise(L), 180, 4) * env_ad(L, 0.002, 0.12) * 2.2, 0.0)
	place(out, lp(noise(L), 80, 4) * env_ad(L, 0.02, 0.3) * 1.2, 0.01)
	place(out, hull_hit(0.6, 140, 0.15) * 0.35, 0.001)
	place(out, grains(L, 0.01, 0.45, 400, 60, 300, 2500, 0.005, 0.35, 1.2), 0.0)
	place(out, rattle(L, 0.12, 0.95, 28, 1200, 3800, 0.1), 0.0)
	return finish(out, 0.1)


def charge_contact_b():
	L = 1.25
	out = np.zeros(n(L))
	for at, lvl in ((0.0, 0.9), (0.028, 1.0)):
		place(out, lp(noise(0.08), 6000, 2) * env_ad(0.08, 0.0003, 0.007) * lvl, at)
	place(out, lp(noise(L), 150, 4) * env_ad(L, 0.003, 0.16) * 2.6, 0.0)
	place(out, lp(noise(L), 70, 4) * env_ad(L, 0.03, 0.35) * 1.3, 0.02)
	place(out, hull_hit(0.6, 105, 0.18) * 0.35, 0.03)
	for at in np.sort(rng.uniform(0.15, 1.0, 16)):
		k = hull_hit(0.15, rng.uniform(300, 600), 0.03) * 0.5 + lp(noise(0.15), 500) * env_ad(0.15, 0.0005, 0.006)
		place(out, k * rng.uniform(0.08, 0.22) * (1.15 - at), at)
	return finish(out, 0.1)


# ---------- space_rock_split (Outside). Plays with the charge blast, so it's the parting, not
# another blast: irregular low grinding as the halves slide apart.
# a: a deep crack, then a grinding crumble that thins out.
# b: a long low groan (rock shearing) with grit, slowing and fading.


def rock_split_a():
	L = 1.4
	out = np.zeros(n(L))
	place(out, lp(noise(0.5), 200, 4) * env_ad(0.5, 0.006, 0.05) * 1.0, 0.0)
	place(out, grains(L, 0.04, 1.3, 260, 25, 40, 350, 0.012, 1.0, 1.2), 0.0)
	place(out, lp(noise(L), 60, 4) * env_ad(L, 0.1, 0.4) * 0.5, 0.0)
	return finish(out, 0.15, top=400)


def rock_split_b():
	L = 1.5
	out = np.zeros(n(L))
	place(out, lp(noise(0.5), 220, 4) * env_ad(0.5, 0.006, 0.04) * 0.8, 0.0)
	ex = lp(noise(1.4), 400, 2) * (0.4 + lp(np.abs(noise(1.4)), 12) * 3)
	groan = sum(a * norm(resonator(ex, f, 0.08)) for f, a in ((52, 1.0), (97, 0.7), (161, 0.4), (240, 0.2)))
	t = t_axis(1.4)
	groan *= np.clip(t / 0.08, 0, 1) * np.exp(-t / 0.45)
	place(out, groan * 0.8, 0.03)
	place(out, grains(L, 0.05, 1.0, 120, 20, 60, 380, 0.01, 0.4, 1.5), 0.0)
	return finish(out, 0.15, top=400)


SOUNDS = {
	"tool_lance_fire": (lance_fire_a, lance_fire_b),
	"tool_lance_hit": (lance_hit_a, lance_hit_b),
	"cpu_lance_fuse": (fuse_a, fuse_b),
	"space_lance_blast": (lance_blast_a, lance_blast_b),
	"soft_charge_launch": (charge_launch_a, charge_launch_b),
	"cpu_charge_signal": (signal_a, signal_b),
	"space_charge_blast": (charge_blast_a, charge_blast_b),
	"space_charge_blast_contact": (charge_contact_a, charge_contact_b),
	"space_rock_split": (rock_split_a, rock_split_b),
}

made = {}
for name, (fa, fb) in SOUNDS.items():
	for tag, fn in (("a", fa), ("b", fb)):
		x = fn()
		save(f"{name}_{tag}", x)
		made[f"{name}_{tag}"] = x
for tag, fn in (("a", reel_a), ("b", reel_b)):
	x = make_loop(fn, 1.0)
	save(f"tool_lance_reel_loop_{tag}", x)
	made[f"tool_lance_reel_loop_{tag}"] = x


# ---------- listening sequences, at rough in-game levels
# Lance: fire, cable pays out for 0.6 s of flight, hit, 1.5 s fuse, blast.
# Charges: two throws, a pause, hold: signal, blast and split. Then the same with the ship on the rock.


def seq(parts, length):
	out = np.zeros(n(length))
	for x, at, db in parts:
		place(out, x * 10 ** (db / 20), at)
	return out


for tag in ("a", "b"):
	m = lambda k: made[f"{k}_{tag}"]
	reel = m("tool_lance_reel_loop")[:n(0.62)].copy()
	reel[:n(0.03)] *= np.linspace(0, 1, n(0.03))
	hit_at = 0.2 + 0.08 + 0.6
	lance = seq([
		(m("tool_lance_fire"), 0.2, 0), (reel, 0.28, -10), (m("tool_lance_hit"), hit_at, -3),
		(m("cpu_lance_fuse"), hit_at, -8), (m("space_lance_blast"), hit_at + FUSE, -6),
	], hit_at + FUSE + 1.4)
	save(f"preview_lance_sequence_{tag}", lance)
	sig = len(m("cpu_charge_signal")) / SR
	ch = seq([
		(m("soft_charge_launch"), 0.2, -2), (m("soft_charge_launch"), 1.0, -3),
		(m("cpu_charge_signal"), 2.2, -6), (m("space_charge_blast"), 2.2 + sig, -6),
		(m("space_rock_split"), 2.2 + sig, -9),
		(m("cpu_charge_signal"), 4.2, -6), (m("space_charge_blast_contact"), 4.2 + sig, 0),
		(m("space_rock_split"), 4.2 + sig, -9),
	], 6.2)
	save(f"preview_charges_sequence_{tag}", ch)

print("ok", len(made))
