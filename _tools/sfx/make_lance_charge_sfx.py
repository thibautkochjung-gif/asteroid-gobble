"""Breaching lance and demolition charge SFX for Asteroid Gobble (SFX Style Guide). Round 2.

Two versions (a, b) of each sound, one take each, for listening before takes are made.

Lance
tool_lance_fire        Aboard   heavy pneumatic shot through a steel launcher, recoil, 0.5 s
tool_lance_hit         Outside  lance driving into a rock at a distance: muffled thud (no cable on the lance)
cpu_lance_fuse         Cockpit  1.5 s fuse (lance_round fuse_time), counted down on the panel
space_lance_blast      Outside  kept from round 1 (liked)

Charges
(no sound when a charge is thrown or sticks)
cpu_charge_signal      Cockpit  detonation signal received, just before the blast
space_charge_blast     Outside  charges going off at a distance
space_charge_blast_contact Contact  the same on a rock the ship touches
space_rock_split       Outside  the rock parting along the charge line

Round 1 used plain sine "modes" for metal, which read as wood (short, hollow, no high ring).
Metal here goes through resonant filters excited by noise, with inharmonic partials in the
600 Hz to 4 kHz range and longer decays.
"""
import sys
import zlib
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


def drive(x, amount):
	"""Soft saturation: raises loudness at the same peak (used where a sound must be a tad louder)."""
	x = x / np.abs(x).max()
	return np.tanh(x * amount) / np.tanh(amount)


def finish(x, fade_out=0.03, peak_db=-1.0, top=8000):
	"""Soft highs, DC out, no silence in front, short fade at the end, peak at -1 dBFS."""
	x = lp(x, top, 2)
	x = hp(x, 25, 2)
	nz = np.flatnonzero(np.abs(x) > np.abs(x).max() * 1e-3)
	x = x[nz[0]:]
	f = n(fade_out)
	x[-f:] *= np.linspace(1, 0, f) ** 2
	return x / np.abs(x).max() * 10 ** (peak_db / 20)


def save(name, x):
	wavfile.write(OUT / f"{name}.wav", SR, (np.clip(x, -1, 1) * 32767).astype(np.int16))


# ---------- tool_lance_fire (Aboard)
# A compressed-air launcher, like a steel ball shot out of a steel tube: a low, round "thoomp"
# (the column of air in the tube popping out), the lance rolling and knocking down the barrel just
# before, a dull steel knock in the mount, a short sigh of air after. No bright ring: round 2's
# ringing tube was wrong for this.
# a: medium tube, quick round pop.
# b: wider, longer tube: deeper pop, valve chunk first, heavier hull kick, longer sigh.


def air_pop(seconds, f0, f1, decay):
	"""The air column leaving the tube: a resonant pop that drops in pitch, plus its pressure push."""
	t = t_axis(seconds)
	f = f1 + (f0 - f1) * np.exp(-t / 0.025)
	tone = np.sin(2 * np.pi * np.cumsum(f) / SR) * env_ad(seconds, 0.004, decay, power=0.7)
	push = lp(noise(seconds), f0 * 1.5, 4) * env_ad(seconds, 0.003, decay * 0.8)
	return tone + push * 0.8


def barrel_roll(seconds, start, length, rate, level):
	"""The lance knocking along the barrel as it's driven out: fast dull taps getting closer."""
	out = np.zeros(n(seconds))
	tt = start
	while tt < start + length:
		k = (tt - start) / length
		tap = lp(noise(0.02), 1400, 2) * env_ad(0.02, 0.0005, 0.002)
		place(out, tap * level * (0.4 + 0.6 * k) * rng.uniform(0.6, 1), tt)
		tt += 1 / (rate * (1 + 2 * k))
	return out


def lance_fire_a():
	L = 0.5
	out = np.zeros(n(L))
	place(out, barrel_roll(L, 0.0, 0.035, 220, 0.25), 0.0)
	place(out, air_pop(0.4, 150, 70, 0.06) * 1.0, 0.035)
	place(out, lp(noise(0.4), 110, 4) * env_ad(0.4, 0.006, 0.09) * 1.4, 0.035)
	knock = metal(0.15, [330, 760], [0.025, 0.015], [1, 0.4]) * 0.2
	place(out, knock, 0.036)
	sigh = bp(noise(0.3), 250, 1400, 2) * env_ad(0.3, 0.02, 0.06)
	place(out, sigh * 0.12, 0.06)
	return finish(out, 0.05, top=5000)


def lance_fire_b():
	L = 0.6
	out = np.zeros(n(L))
	chunk = lp(noise(0.08), 600, 2) * env_ad(0.08, 0.0005, 0.006) + metal(0.08, [240, 540], [0.02, 0.012], [1, 0.4]) * 0.5
	place(out, chunk * 0.3, 0.0)
	place(out, barrel_roll(L, 0.02, 0.045, 160, 0.22), 0.0)
	place(out, air_pop(0.5, 110, 48, 0.08) * 1.0, 0.065)
	place(out, lp(noise(0.5), 90, 4) * env_ad(0.5, 0.008, 0.12) * 1.6, 0.065)
	place(out, metal(0.15, [270, 640], [0.03, 0.018], [1, 0.4]) * 0.18, 0.066)
	sigh = bp(noise(0.4), 200, 1100, 2) * env_ad(0.4, 0.03, 0.09)
	place(out, sigh * 0.14, 0.1)
	return finish(out, 0.05, top=5000)


# Round 5, same vibe, four more directions:
# c: tighter and punchier: short roll, hard round pop, almost no sigh.
# d: big bore, like a mortar: very deep pop, longer rumbling roll, slow exhale.
# e: two stages: the valve lets pressure build for a moment (short rising hiss), then the pop.
# f: hollow open tube: the pop rings at the tube's two low resonances, a dull knock as the lance
#    leaves the muzzle, then the mount thunks back.


def lance_fire_c():
	L = 0.4
	out = np.zeros(n(L))
	place(out, barrel_roll(L, 0.0, 0.02, 300, 0.2), 0.0)
	place(out, air_pop(0.3, 170, 75, 0.04) * 1.0, 0.02)
	place(out, lp(noise(0.3), 140, 4) * env_ad(0.3, 0.003, 0.05) * 1.6, 0.02)
	place(out, metal(0.12, [360, 820], [0.02, 0.012], [1, 0.4]) * 0.22, 0.021)
	place(out, bp(noise(0.15), 300, 1500, 2) * env_ad(0.15, 0.01, 0.03) * 0.06, 0.04)
	return finish(out, 0.05, top=5000)


def lance_fire_d():
	L = 0.75
	out = np.zeros(n(L))
	roll = barrel_roll(L, 0.0, 0.07, 120, 0.25) + lp(noise(L), 200, 4) * env_ad(L, 0.06, 0.02) * 0.3
	place(out, roll, 0.0)
	place(out, air_pop(0.6, 85, 36, 0.11) * 1.0, 0.07)
	place(out, lp(noise(0.6), 70, 4) * env_ad(0.6, 0.01, 0.16) * 1.8, 0.07)
	place(out, metal(0.2, [210, 500], [0.04, 0.025], [1, 0.4]) * 0.15, 0.071)
	place(out, bp(noise(0.55), 150, 900, 2) * env_ad(0.55, 0.06, 0.14) * 0.16, 0.1)
	return finish(out, 0.06, top=4500)


def lance_fire_e():
	L = 0.6
	out = np.zeros(n(L))
	place(out, lp(noise(0.08), 500, 2) * env_ad(0.08, 0.0005, 0.005) * 0.3, 0.0)
	t = t_axis(0.09)
	build = bp(noise(0.09), 400, 2500, 2) * (t / 0.09) ** 2
	place(out, build * 0.15, 0.005)
	place(out, barrel_roll(L, 0.07, 0.03, 220, 0.2), 0.0)
	place(out, air_pop(0.45, 130, 55, 0.07) * 1.0, 0.1)
	place(out, lp(noise(0.45), 100, 4) * env_ad(0.45, 0.005, 0.1) * 1.5, 0.1)
	place(out, metal(0.15, [300, 700], [0.025, 0.015], [1, 0.4]) * 0.18, 0.101)
	place(out, bp(noise(0.3), 250, 1300, 2) * env_ad(0.3, 0.02, 0.06) * 0.1, 0.12)
	return finish(out, 0.05, top=5000)


def lance_fire_f():
	L = 0.6
	out = np.zeros(n(L))
	place(out, barrel_roll(L, 0.0, 0.035, 200, 0.22), 0.0)
	ex = lp(noise(0.5), 600, 2) * env_ad(0.5, 0.003, 0.012)
	hollow = norm(resonator(ex, 95, 0.045)) + 0.5 * norm(resonator(ex, 285, 0.025))
	place(out, hollow * 0.9, 0.035)
	place(out, air_pop(0.4, 140, 60, 0.05) * 0.6, 0.035)
	place(out, lp(noise(0.4), 110, 4) * env_ad(0.4, 0.005, 0.08) * 1.2, 0.035)
	tock = lp(noise(0.1), 900, 2) * env_ad(0.1, 0.0005, 0.004) + metal(0.1, [420, 950], [0.02, 0.012], [1, 0.4]) * 0.4
	place(out, tock * 0.25, 0.05)
	thunk = lp(noise(0.2), 250, 4) * env_ad(0.2, 0.002, 0.03) + metal(0.2, [180, 430], [0.04, 0.025], [1, 0.4]) * 0.3
	place(out, thunk * 0.7, 0.15)
	return finish(out, 0.05, top=5000)


# Round 6: variations on d (the mortar), each moving one or two things.
# d2: a touch deeper still, shorter roll, shorter exhale: the same shot, quicker.
# d3: heavier recoil: the mount thunks back a beat after the pop, longer sub.
# d4: rougher roll down the barrel (irregular, grittier), dull knock at the muzzle.
# d5: dry: no exhale, the pop stops tighter.


def mortar(roll_len=0.07, roll_rate=120, roll_level=0.25, rough=0.0, f0=85, f1=36, pop_decay=0.11,
		sub=1.8, sub_decay=0.16, knock=0.15, sigh=0.16, sigh_decay=0.14, recoil=0.0, L=0.75):
	out = np.zeros(n(L))
	roll = barrel_roll(L, 0.0, roll_len, roll_rate, roll_level) \
		+ lp(noise(L), 200, 4) * env_ad(L, roll_len * 0.85, 0.02) * 0.3
	if rough > 0:
		roll += grains(L, 0.0, roll_len, 400, 200, 80, 900, 0.004, rough, 0.0)
	place(out, roll, 0.0)
	place(out, air_pop(L - roll_len, f0, f1, pop_decay) * 1.0, roll_len)
	place(out, lp(noise(L - roll_len), 70, 4) * env_ad(L - roll_len, 0.01, sub_decay) * sub, roll_len)
	place(out, metal(0.2, [210, 500], [0.04, 0.025], [1, 0.4]) * knock, roll_len + 0.001)
	if sigh > 0:
		place(out, bp(noise(L - roll_len), 150, 900, 2) * env_ad(L - roll_len, 0.06, sigh_decay) * sigh, roll_len + 0.03)
	if recoil > 0:
		th = lp(noise(0.3), 220, 4) * env_ad(0.3, 0.002, 0.035) + metal(0.3, [160, 380], [0.05, 0.03], [1, 0.4]) * 0.3
		place(out, th * recoil, roll_len + 0.13)
	return finish(out, 0.06, top=4500)


def lance_fire_d2():
	return mortar(roll_len=0.05, f0=78, f1=32, sigh_decay=0.09, L=0.65)


def lance_fire_d3():
	return mortar(sub=2.3, sub_decay=0.2, recoil=0.9, L=0.85)


def lance_fire_d4():
	return mortar(roll_len=0.08, roll_rate=100, roll_level=0.3, rough=0.6, knock=0.3)


def lance_fire_d5():
	return mortar(sigh=0.0, pop_decay=0.08, sub_decay=0.12, L=0.6)


EXTRA = {
	"tool_lance_fire_c": lance_fire_c,
	"tool_lance_fire_d": lance_fire_d,
	"tool_lance_fire_e": lance_fire_e,
	"tool_lance_fire_f": lance_fire_f,
	"tool_lance_fire_d2": lance_fire_d2,
	"tool_lance_fire_d3": lance_fire_d3,
	"tool_lance_fire_d4": lance_fire_d4,
	"tool_lance_fire_d5": lance_fire_d5,
}


# ---------- tool_lance_hit (Outside: under ~400 Hz, no crisp attack)
# The lance has no cable: the hit happens on a rock away from the ship, so it is only felt.
# a: one short dull thud.
# b: a thud, then a brief muffled crunch as the lance bores in.


def lance_hit_a():
	L = 0.45
	out = np.zeros(n(L))
	place(out, lp(noise(L), 300, 4) * env_ad(L, 0.008, 0.035) * 1.0, 0.0)
	place(out, lp(noise(L), 120, 4) * env_ad(L, 0.01, 0.07) * 1.2, 0.0)
	return finish(out, 0.08, top=400)


def lance_hit_b():
	L = 0.5
	out = np.zeros(n(L))
	place(out, lp(noise(L), 280, 4) * env_ad(L, 0.008, 0.03) * 1.0, 0.0)
	place(out, lp(noise(L), 110, 4) * env_ad(L, 0.01, 0.06) * 1.1, 0.0)
	place(out, grains(L, 0.03, 0.28, 250, 80, 60, 350, 0.008, 1.2, 1.0), 0.0)
	return finish(out, 0.08, top=400)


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
	return finish(drive(finish(out, 0.15, top=380), 2.2), 0.15, top=380)


def lance_blast_b():
	L = 1.15
	out = np.zeros(n(L))
	place(out, lp(noise(0.15), 350, 4) * env_ad(0.15, 0.008, 0.02) * 0.45, 0.0)
	place(out, thump(1.0, 62, 28, 0.06, 0.2, attack=0.018) * 1.1, 0.07)
	place(out, lp(noise(L), 110, 4) * env_ad(L, 0.1, 0.3) * 0.6, 0.09)
	for at in np.sort(rng.uniform(0.22, 0.85, 6)):
		k = thump(0.2, rng.uniform(80, 130), 50, 0.02, rng.uniform(0.03, 0.06), attack=0.008)
		place(out, k * rng.uniform(0.12, 0.25) * (1.2 - at), at)
	return finish(drive(finish(out, 0.15, top=380), 2.2), 0.15, top=380)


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
	"cpu_charge_signal": (signal_a, signal_b),
	"space_charge_blast": (charge_blast_a, charge_blast_b),
	"space_charge_blast_contact": (charge_contact_a, charge_contact_b),
	"space_rock_split": (rock_split_a, rock_split_b),
}

made = {}
for name, (fa, fb) in SOUNDS.items():
	for tag, fn in (("a", fa), ("b", fb)):
		# Each sound gets its own seed: changing one sound never changes the others.
		rng = np.random.default_rng(zlib.crc32(f"{name}_{tag}".encode()))
		x = fn()
		save(f"{name}_{tag}", x)
		made[f"{name}_{tag}"] = x


for name, fn in EXTRA.items():
	rng = np.random.default_rng(zlib.crc32(name.encode()))
	x = fn()
	save(name, x)
	made[name] = x


# ---------- listening sequences, at rough in-game levels
# Lance: fire, 0.6 s of flight, hit, 1.5 s fuse, blast.
# Charges: hold: signal, blast and split. Then the same with the ship on the rock.


def seq(parts, length):
	out = np.zeros(n(length))
	for x, at, db in parts:
		place(out, x * 10 ** (db / 20), at)
	return out


for tag in ("a", "b"):
	m = lambda k: made[f"{k}_{tag}"]
	hit_at = 0.2 + 0.08 + 0.6
	lance = seq([
		(m("tool_lance_fire"), 0.2, 0), (m("tool_lance_hit"), hit_at, -8),
		(m("cpu_lance_fuse"), hit_at, -8), (m("space_lance_blast"), hit_at + FUSE, -6),
	], hit_at + FUSE + 1.4)
	save(f"preview_lance_sequence_{tag}", lance)
	sig = len(m("cpu_charge_signal")) / SR
	ch = seq([
		(m("cpu_charge_signal"), 0.2, -6), (m("space_charge_blast"), 0.2 + sig, -6),
		(m("space_rock_split"), 0.2 + sig, -9),
		(m("cpu_charge_signal"), 2.2, -6), (m("space_charge_blast_contact"), 2.2 + sig, 0),
		(m("space_rock_split"), 2.2 + sig, -9),
	], 4.2)
	save(f"preview_charges_sequence_{tag}", ch)

print("ok", len(made))


# ---------- final set for the game (python make_lance_charge_sfx.py <out> --final)
# Picked by Thibaut on 11 Dec 2026. Takes are numbered as in Ship/Sounds. The blasts get a second
# render of A and of B (another seed: same recipe, different grain), so 4 takes each.

if len(sys.argv) > 2 and sys.argv[2] == "--final":
	FINAL = OUT / "final"
	FINAL.mkdir(exist_ok=True)
	picks = [
		("tool_lance_fire_01", "tool_lance_fire_d", lance_fire_d),
		("tool_lance_fire_02", "tool_lance_fire_d2", lance_fire_d2),
		("tool_lance_fire_03", "tool_lance_fire_d4", lance_fire_d4),
		("tool_lance_fire_04", "tool_lance_fire_d5", lance_fire_d5),
		("tool_lance_hit_01", "tool_lance_hit_a", lance_hit_a),
		("tool_lance_hit_02", "tool_lance_hit_b", lance_hit_b),
		("cpu_lance_fuse", "cpu_lance_fuse_a", fuse_a),
		("space_lance_blast_01", "space_lance_blast_a", lance_blast_a),
		("space_lance_blast_02", "space_lance_blast_b", lance_blast_b),
		("space_lance_blast_03", "space_lance_blast_a_take2", lance_blast_a),
		("space_lance_blast_04", "space_lance_blast_b_take2", lance_blast_b),
		("cpu_charge_signal", "cpu_charge_signal_a", signal_a),
		("space_charge_blast_01", "space_charge_blast_a", charge_blast_a),
		("space_charge_blast_02", "space_charge_blast_b", charge_blast_b),
		("space_charge_blast_03", "space_charge_blast_a_take2", charge_blast_a),
		("space_charge_blast_04", "space_charge_blast_b_take2", charge_blast_b),
	]
	for file_name, seed_name, fn in picks:
		rng = np.random.default_rng(zlib.crc32(seed_name.encode()))
		x = fn()
		wavfile.write(FINAL / f"{file_name}.wav", SR, (np.clip(x, -1, 1) * 32767).astype(np.int16))
	print("final", len(picks))
