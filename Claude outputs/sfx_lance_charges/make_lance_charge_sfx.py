"""Breaching lance and demolition charge SFX for Asteroid Gobble (SFX Style Guide).

Two versions (a, b) of each sound, one take each, for listening before takes are made.
tool_lance_fire            Aboard   heavy pneumatic shot and recoil through the mount, 0.5 s
space_lance_blast          Outside  lance going off inside a rock: buried quarry thud, 1 s
soft_charge_place          Contact  magnetic clunk, then an arming click, 0.4 s
space_charge_blast         Outside  charges going off at a distance: muffled thump, low rumble, 1 s
space_charge_blast_contact Contact  same blast on a rock the ship touches: crack, split, rattle, 1.2 s
space_rock_split           Outside  big rock splitting along the charge line: groan and deep crack, 1.5 s
"""
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt, sosfiltfilt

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


def thump(seconds, f0, f1, glide, decay, attack=0.002):
	"""Sine body whose pitch falls from f0 to f1: the low heart of a hit or a blast."""
	t = t_axis(seconds)
	f = f1 + (f0 - f1) * np.exp(-t / glide)
	ph = 2 * np.pi * np.cumsum(f) / SR
	return np.sin(ph) * env_ad(seconds, attack, decay)


def modal(seconds, freqs, decays, amps, jitter=0.0):
	"""Damped sines: a metal plate, a tube, a hull panel ringing."""
	t = t_axis(seconds)
	out = np.zeros_like(t)
	for f, d, a in zip(freqs, decays, amps):
		f = f * (1 + jitter * rng.uniform(-1, 1))
		out += a * np.sin(2 * np.pi * f * t + rng.uniform(0, 2 * np.pi)) * np.exp(-t / d)
	return out


def click(seconds, lo, hi, decay):
	"""A tiny filtered impulse: relay, latch, solenoid."""
	x = bp(noise(seconds), lo, hi, 2)
	return x * env_ad(seconds, 0.0003, decay)


def rattle(seconds, start, stop, rate, lo, hi, level):
	"""Loose bits knocking inside the hull: sparse small clicks thinning out."""
	out = np.zeros(n(seconds))
	tt = start
	while tt < stop:
		k = click(0.03, lo, hi, rng.uniform(0.003, 0.008))
		fade = 1 - (tt - start) / (stop - start)
		place(out, k * level * fade * rng.uniform(0.4, 1.0), tt)
		tt += rng.exponential(1 / rate)
	return out


def finish(x, fade_out=0.03, peak_db=-1.0, top=8000):
	"""Soft highs (hull), DC out, no silence in front, short fade at the end, peak at -1 dBFS."""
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
# a: air cannon. Valve snaps open, a short burst of pressure through the barrel, a low kick into
#    the mount, the mount's steel bracket ringing briefly.
# b: heavier piston launcher. A driver slams the lance out, the long tube booms, a tight
#    exhaust hiss after, the whole hull takes the recoil lower.


def lance_fire_a():
	L = 0.5
	out = np.zeros(n(L))
	place(out, click(0.02, 1500, 4000, 0.003) * 0.25, 0.0)
	burst = bp(noise(0.25), 120, 1400, 2) * env_ad(0.25, 0.004, 0.045)
	place(out, burst * 0.9, 0.006)
	place(out, thump(0.4, 90, 42, 0.03, 0.11) * 1.1, 0.008)
	ring = modal(0.48, [185, 420, 760, 1180], [0.09, 0.06, 0.04, 0.025], [0.35, 0.25, 0.15, 0.08])
	place(out, ring, 0.012)
	place(out, rattle(0.45, 0.08, 0.3, 35, 900, 2600, 0.08), 0.0)
	return finish(out, 0.05)


def lance_fire_b():
	L = 0.55
	out = np.zeros(n(L))
	place(out, click(0.02, 800, 2500, 0.004) * 0.3, 0.0)
	slam = lp(noise(0.06), 2500, 2) * env_ad(0.06, 0.001, 0.008)
	place(out, slam * 0.8, 0.012)
	t = t_axis(0.45)
	tube = sum(np.sin(2 * np.pi * 118 * k * t) * np.exp(-t / (0.12 / k)) / k for k in range(1, 5))
	place(out, tube * 0.35, 0.014)
	place(out, thump(0.5, 70, 34, 0.05, 0.15) * 1.3, 0.014)
	hiss = bp(noise(0.3), 500, 2800, 2) * env_ad(0.3, 0.03, 0.07)
	place(out, hiss * 0.12, 0.05)
	clunk = modal(0.2, [140, 310], [0.05, 0.035], [0.3, 0.2]) + lp(noise(0.2), 900) * env_ad(0.2, 0.001, 0.01) * 0.3
	place(out, clunk, 0.16)
	return finish(out, 0.06, top=7000)


# ---------- space_lance_blast (Outside: under ~400 Hz, no crisp attack)
# a: one buried heave, like a quarry blast felt through the ground, rumble settling.
# b: a muffled crack first, then the heave a beat later, and low knocks of the rock breaking up.


def lance_blast_a():
	L = 1.1
	out = np.zeros(n(L))
	place(out, thump(L, 55, 30, 0.08, 0.22, attack=0.02) * 1.0, 0.0)
	body = lp(noise(L), 160, 4) * env_ad(L, 0.03, 0.12)
	place(out, body * 0.6, 0.0)
	rumble = lp(noise(L), 90, 4) * env_ad(L, 0.12, 0.35)
	place(out, rumble * 0.7, 0.05)
	return finish(out, 0.15, top=380)


def lance_blast_b():
	L = 1.15
	out = np.zeros(n(L))
	pre = lp(noise(0.15), 350, 4) * env_ad(0.15, 0.008, 0.02)
	place(out, pre * 0.45, 0.0)
	place(out, thump(1.0, 62, 28, 0.06, 0.2, attack=0.018) * 1.1, 0.07)
	rumble = lp(noise(L), 110, 4) * env_ad(L, 0.1, 0.3)
	place(out, rumble * 0.6, 0.09)
	for at in np.sort(rng.uniform(0.22, 0.85, 6)):
		k = thump(0.2, rng.uniform(80, 130), 50, 0.02, rng.uniform(0.03, 0.06), attack=0.008)
		place(out, k * rng.uniform(0.12, 0.25) * (1.2 - at), at)
	return finish(out, 0.15, top=380)


# ---------- soft_charge_place (Contact)
# a: magnet slapping onto rock (dull clunk, short steel ring), then a relay-type arming click.
# b: heavier clamp-on thunk with grit, then a two-stage toggle snap and a faint transformer hum.


def charge_place_a():
	L = 0.42
	out = np.zeros(n(L))
	hit = lp(noise(0.05), 1800, 2) * env_ad(0.05, 0.0005, 0.006)
	place(out, hit * 0.8, 0.0)
	place(out, thump(0.15, 160, 95, 0.01, 0.035) * 0.8, 0.0)
	place(out, modal(0.15, [520, 1150, 1900], [0.03, 0.02, 0.012], [0.25, 0.15, 0.08]), 0.001)
	place(out, click(0.03, 2000, 4500, 0.0025) * 0.5, 0.24)
	place(out, click(0.03, 1500, 3500, 0.003) * 0.35, 0.252)
	return finish(out, 0.03)


def charge_place_b():
	L = 0.45
	out = np.zeros(n(L))
	hit = lp(noise(0.06), 1200, 2) * env_ad(0.06, 0.0005, 0.01)
	place(out, hit * 0.9, 0.0)
	place(out, thump(0.2, 120, 70, 0.012, 0.05) * 1.0, 0.0)
	grit = bp(noise(0.08), 1200, 4000, 2) * env_ad(0.08, 0.002, 0.018)
	place(out, grit * 0.15, 0.004)
	place(out, modal(0.15, [380, 870], [0.03, 0.02], [0.2, 0.1]), 0.001)
	place(out, click(0.03, 1200, 3000, 0.003) * 0.4, 0.2)
	place(out, click(0.03, 1800, 4200, 0.002) * 0.55, 0.235)
	t = t_axis(0.16)
	hum = (np.sin(2 * np.pi * 100 * t) + 0.4 * np.sin(2 * np.pi * 200 * t)) * env_ad(0.16, 0.02, 0.06)
	place(out, hum * 0.05, 0.24)
	return finish(out, 0.03)


# ---------- space_charge_blast (Outside)
# Tighter and shorter than the lance blast (charges sit on the surface, the lance is buried).
# a: one deep thump, short low rumble.
# b: a slightly harder thump with a quick second pulse (two charges, a few ms apart).


def charge_blast_a():
	L = 1.0
	out = np.zeros(n(L))
	place(out, thump(L, 75, 38, 0.04, 0.13, attack=0.012) * 1.0, 0.0)
	body = lp(noise(L), 220, 4) * env_ad(L, 0.012, 0.06)
	place(out, body * 0.5, 0.0)
	rumble = lp(noise(L), 100, 4) * env_ad(L, 0.06, 0.25)
	place(out, rumble * 0.45, 0.03)
	return finish(out, 0.12, top=400)


def charge_blast_b():
	L = 1.0
	out = np.zeros(n(L))
	place(out, thump(L, 85, 40, 0.03, 0.11, attack=0.01) * 0.9, 0.0)
	place(out, thump(L, 80, 38, 0.03, 0.12, attack=0.01) * 0.7, 0.045)
	body = lp(noise(L), 260, 4) * env_ad(L, 0.01, 0.07)
	place(out, body * 0.55, 0.0)
	rumble = lp(noise(L), 120, 4) * env_ad(L, 0.08, 0.22)
	place(out, rumble * 0.4, 0.05)
	return finish(out, 0.12, top=400)


# ---------- space_charge_blast_contact (Contact)
# a: hard crack through the hull, the hull boom and ring like a steel tank, the rock tearing,
#    loose parts rattling.
# b: darker: thick boom, less ring, the rock groaning as it parts, debris knocking on the hull.


def charge_contact_a():
	L = 1.25
	out = np.zeros(n(L))
	crack = lp(noise(0.08), 6000, 2) * env_ad(0.08, 0.0004, 0.008)
	place(out, crack * 1.0, 0.0)
	place(out, thump(L, 110, 42, 0.03, 0.18, attack=0.002) * 1.2, 0.0)
	hull = modal(1.2, [112, 236, 371, 559, 823, 1240], [0.45, 0.35, 0.25, 0.18, 0.12, 0.07],
			[0.35, 0.3, 0.22, 0.15, 0.1, 0.05], jitter=0.02)
	place(out, hull * 0.7, 0.002)
	for at in np.sort(rng.uniform(0.02, 0.4, 14)):
		g = bp(noise(0.05), 300, 2500, 2) * env_ad(0.05, 0.001, rng.uniform(0.005, 0.015))
		place(out, g * rng.uniform(0.1, 0.3) * (1 - at * 2), at)
	place(out, rattle(L, 0.15, 1.05, 30, 1000, 3200, 0.12), 0.0)
	return finish(out, 0.12)


def charge_contact_b():
	L = 1.25
	out = np.zeros(n(L))
	crack = lp(noise(0.08), 4000, 2) * env_ad(0.08, 0.0005, 0.012)
	place(out, crack * 0.9, 0.0)
	place(out, thump(L, 85, 33, 0.05, 0.24, attack=0.003) * 1.4, 0.0)
	hull = modal(0.8, [88, 190, 300, 455], [0.3, 0.22, 0.15, 0.1], [0.3, 0.2, 0.12, 0.06], jitter=0.02)
	place(out, hull * 0.5, 0.003)
	t = t_axis(0.8)
	f = 95 + 25 * np.sin(2 * np.pi * 1.3 * t) + 10 * lp(rng.standard_normal(len(t)), 8)
	groan = bp(noise(0.8), 60, 400, 2) * np.sin(2 * np.pi * np.cumsum(f) / SR)
	groan *= np.sin(np.pi * np.clip(t / 0.8, 0, 1)) ** 1.5
	place(out, groan * 0.35, 0.12)
	for at in np.sort(rng.uniform(0.25, 1.0, 7)):
		k = thump(0.12, rng.uniform(150, 240), 110, 0.01, 0.025) + click(0.12, 600, 1800, 0.004) * 0.6
		place(out, k * rng.uniform(0.15, 0.3), at)
	place(out, rattle(L, 0.2, 0.9, 14, 900, 2400, 0.08), 0.0)
	return finish(out, 0.12, top=6500)


# ---------- space_rock_split (Outside)
# Stick-slip groan: rock grinding on itself as a train of tiny irregular pulses through low
# resonances, then the deep crack.
# a: the groan builds, then the crack lets go, rumble after.
# b: the crack comes first, then the halves grind apart, the groan slowing and fading.


def stick_slip(seconds, rate0, rate1, f_res):
	out = np.zeros(n(seconds))
	tt = 0.0
	while tt < seconds:
		r = rate0 + (rate1 - rate0) * tt / seconds
		i = n(tt)
		if i < len(out):
			out[i] += rng.uniform(0.5, 1.0)
		tt += rng.uniform(0.5, 1.5) / r
	res = sum(bp(out, f * 0.85, f * 1.15, 2) * a for f, a in f_res)
	return res + lp(out, 200, 2) * 0.3


def rock_split_a():
	L = 1.6
	out = np.zeros(n(L))
	t = t_axis(1.5)
	g = stick_slip(1.5, 18, 45, [(70, 1.0), (130, 0.6), (210, 0.3)])
	g *= np.clip(t / 0.75, 0, 1) ** 2 * np.exp(-np.maximum(t - 0.78, 0) / 0.12)
	place(out, g / np.abs(g).max() * 0.5, 0.0)
	place(out, thump(0.9, 60, 30, 0.05, 0.2, attack=0.015) * 1.0, 0.75)
	body = lp(noise(0.9), 200, 4) * env_ad(0.9, 0.015, 0.07)
	place(out, body * 0.4, 0.75)
	rumble = lp(noise(0.85), 90, 4) * env_ad(0.85, 0.05, 0.25)
	place(out, rumble * 0.4, 0.78)
	return finish(out, 0.15, top=400)


def rock_split_b():
	L = 1.6
	out = np.zeros(n(L))
	place(out, thump(0.8, 65, 32, 0.04, 0.17, attack=0.014) * 1.0, 0.0)
	body = lp(noise(0.4), 230, 4) * env_ad(0.4, 0.014, 0.05)
	place(out, body * 0.4, 0.0)
	t = t_axis(1.35)
	g = stick_slip(1.35, 40, 9, [(60, 1.0), (115, 0.6), (190, 0.25)])
	g *= np.clip(t / 0.1, 0, 1) * np.exp(-t / 0.6)
	place(out, g / np.abs(g).max() * 0.55, 0.15)
	return finish(out, 0.15, top=400)


SOUNDS = {
	"tool_lance_fire": (lance_fire_a, lance_fire_b),
	"space_lance_blast": (lance_blast_a, lance_blast_b),
	"soft_charge_place": (charge_place_a, charge_place_b),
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


# ---------- listening sequences: each tool as it plays in game, at relative in-game levels
# Lance: fire, 1.5 s fuse (lance_round fuse_time), blast. Charges: place, place, 1.2 s, blast far,
# then the same with the ship touching the rock, then the split.

def seq(parts, length):
	out = np.zeros(n(length))
	for x, at, db in parts:
		place(out, x * 10 ** (db / 20), at)
	return out


for tag in ("a", "b"):
	m = lambda k: made[f"{k}_{tag}"]
	lance = seq([(m("tool_lance_fire"), 0.2, 0), (m("space_lance_blast"), 0.7 + 1.5, -6)], 4.0)
	save(f"preview_lance_sequence_{tag}", lance)
	ch = seq([
		(m("soft_charge_place"), 0.2, 0), (m("soft_charge_place"), 1.0, -1),
		(m("space_charge_blast"), 2.4, -6), (m("space_rock_split"), 2.5, -8),
		(m("space_charge_blast_contact"), 4.6, 0),
	], 6.3)
	save(f"preview_charges_sequence_{tag}", ch)

print("ok", len(made))
