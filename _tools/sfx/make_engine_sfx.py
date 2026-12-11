"""Engine and thruster SFX for Asteroid Gobble (SFX Style Guide, "Engines and thrusters").

The RCS sounds are not made here any more: they're cut from recordings by chop_rcs.py.

Zone: Aboard. Heard through the hull: strong lows and low-mids, a short metallic ring, little above
8 kHz, dry. The burn loop variants are built on the reference main_thruster_burn_loop takes so they
sit next to the stock engine. Loops are made circularly (FFT filtering, modulations with a whole
number of cycles per loop), so they wrap without a click.
"""
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt, sosfiltfilt

SR = 48000
REF_DIR = Path(sys.argv[1])
OUT = Path(sys.argv[2])
OUT.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(20261209)


# ---------- helpers


def t_axis(seconds):
	return np.arange(int(seconds * SR)) / SR


def bp(x, lo, hi, order=2):
	return sosfilt(butter(order, [lo, hi], "bandpass", fs=SR, output="sos"), x)


def lp(x, f, order=2):
	return sosfilt(butter(order, f, "lowpass", fs=SR, output="sos"), x)


def hp(x, f, order=2):
	return sosfilt(butter(order, f, "highpass", fs=SR, output="sos"), x)


def circ_eq(x, gain_fn):
	"""Zero-phase EQ applied in the frequency domain: circular, so a loop stays seamless."""
	spec = np.fft.rfft(x)
	f = np.fft.rfftfreq(len(x), 1 / SR)
	return np.fft.irfft(spec * gain_fn(f), len(x))


def circ_conv(x, ir):
	n = len(x)
	return np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(ir, n), n)


def shelf(f, corner, gain_db, low=True):
	"""Smooth shelf gain curve (linear)."""
	g = 10 ** (gain_db / 20)
	w = 1 / (1 + (f / corner) ** 2) if low else 1 / (1 + (corner / np.maximum(f, 1e-3)) ** 2)
	return 1 + (g - 1) * w


def soft_top(f, corner=4500.0, order=3):
	"""The hull eats the highs."""
	return 1 / np.sqrt(1 + (f / corner) ** (2 * order))


def hull_ir(size=1.0, length=0.09, brightness=1.0):
	"""Short dry ring of a small steel hull: a few damped plate modes on top of a direct hit."""
	t = t_axis(length)
	ir = np.zeros_like(t)
	ir[0] = 1.0
	modes = [(173, 0.05, 0.10), (311, 0.035, 0.08), (547, 0.025, 0.06), (892, 0.018, 0.035), (1460, 0.012, 0.02 * brightness)]

	for freq, decay, amp in modes:
		ir += amp * np.sin(2 * np.pi * freq / size * t + rng.uniform(0, 6.28)) * np.exp(-t / decay)

	return ir


def through_hull(x, ring=0.6, corner=4200.0):
	wet = np.convolve(x, hull_ir())[: len(x)]
	y = (1 - ring) * x + ring * wet
	return lp(lp(y, corner, 2), corner * 1.3, 2)


def env_adsr(n, attack, release, hold_end=None):
	e = np.ones(n)
	a = max(int(attack * SR), 1)
	r = max(int(release * SR), 1)
	e[:a] = np.linspace(0, 1, a) ** 1.5
	end = n if hold_end is None else int(hold_end * SR)
	e[end - r:end] *= np.linspace(1, 0, r) ** 2
	e[end:] = 0
	return e


def damped_sine(seconds, freq, decay, start_freq=None):
	t = t_axis(seconds)
	f = freq if start_freq is None else freq + (start_freq - freq) * np.exp(-t / 0.02)
	phase = 2 * np.pi * np.cumsum(f) / SR
	return np.sin(phase) * np.exp(-t / decay)


def click(seconds, center, decay=0.004, noise=0.6):
	"""Solenoid or relay click: a damped ping plus a pinch of noise."""
	t = t_axis(seconds)
	ping = np.sin(2 * np.pi * center * t) * np.exp(-t / decay)
	grit = bp(rng.standard_normal(len(t)), center * 0.5, min(center * 1.8, 9000)) * np.exp(-t / (decay * 0.7))
	return ping + noise * grit / (np.abs(grit).max() + 1e-9)


def metal_clunk(seconds, size=1.0, weight=1.0):
	"""Heavy steel part landing on steel: low thump plus plate modes."""
	t = t_axis(seconds)
	y = weight * damped_sine(seconds, 62 / size, 0.07, start_freq=120 / size)
	modes = [(205, 0.12, 0.5), (388, 0.08, 0.4), (655, 0.06, 0.3), (1090, 0.035, 0.18), (1720, 0.02, 0.08)]

	for freq, decay, amp in modes:
		y += amp * np.sin(2 * np.pi * freq / size * t + rng.uniform(0, 6.28)) * np.exp(-t / decay)

	hit = lp(rng.standard_normal(len(t)), 1800) * np.exp(-t / 0.006)
	return y + 0.8 * hit


def place(dest, src, at):
	i = int(at * SR)
	n = min(len(src), len(dest) - i)

	if n > 0:
		dest[i:i + n] += src[:n]


def normalize(x, peak_db=-1.0):
	return x / (np.abs(x).max() + 1e-12) * 10 ** (peak_db / 20)


def rms_db(x):
	return 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-12)


def match_rms(x, target_db, peak_db=-1.0):
	"""Bring to the reference loudness, but never past the peak ceiling."""
	y = x * 10 ** ((target_db - rms_db(x)) / 20)
	peak = np.abs(y).max()
	ceiling = 10 ** (peak_db / 20)

	if peak > ceiling:
		y = soft_limit(y, ceiling)

	return y


def soft_limit(x, ceiling):
	return ceiling * np.tanh(x / ceiling)


def trim_start(x, floor_db=-60.0):
	idx = np.argmax(np.abs(x) > 10 ** (floor_db / 20))
	return x[idx:]


def fade_tail(x, seconds=0.01):
	n = int(seconds * SR)
	x = x.copy()
	x[-n:] *= np.linspace(1, 0, n)
	return x


def save(name, x):
	data = np.clip(x, -1, 1)
	wavfile.write(OUT / f"{name}.wav", SR, (data * 32767).astype(np.int16))
	return data


def periodic_noise(n):
	return rng.standard_normal(n)


def periodic_pulses(n, count, width, jitter=0.35, seed=None):
	"""A train of smooth pulses spread unevenly over the loop, wrapped circularly."""
	r = np.random.default_rng(seed)
	env = np.zeros(n)
	idx = np.arange(n)
	spacing = n / count

	for k in range(count):
		center = (k + r.uniform(-jitter, jitter)) * spacing
		d = np.minimum(np.abs(idx - center), n - np.abs(idx - center))
		env += r.uniform(0.5, 1.0) * np.exp(-0.5 * (d / (width * SR)) ** 2)

	return env


def periodic_lfo(n, cycles, depth, phase=0.0):
	return 1 + depth * np.sin(2 * np.pi * cycles * np.arange(n) / n + phase)


def check_loop(name, x):
	jump = abs(x[0] - x[-1])
	step = np.abs(np.diff(x)).mean()
	return f"{name}: loop seam jump {jump:.4f} (typical step {step:.4f})"


report = []


def load_ref(k):
	_, x = wavfile.read(REF_DIR / f"main_thruster_burn_loop_0{k}.wav")
	return x.astype(float) / 32768


REF_RMS = np.mean([rms_db(load_ref(k)) for k in (1, 2, 3)])
report.append(f"reference burn loop RMS {REF_RMS:.1f} dBFS")


# ---------- eng_sputter (3 takes, 1.5 s)


def burn_texture(n, r):
	"""A short stretch of roar in the reference's colour: mostly under 1 kHz."""
	x = r.standard_normal(n)
	low = lp(x, 160, 2) * 3.0
	mid = bp(x, 160, 900, 2)
	top = bp(x, 900, 2500, 2) * 0.2
	return low + mid + top


def sputter(take):
	r = np.random.default_rng(300 + take)
	total = 1.5
	n = int(total * SR)
	y = np.zeros(n)
	at = 0.0
	strength = 1.0
	bursts = r.integers(4, 6)

	for b in range(bursts):
		length = r.uniform(0.12, 0.3) * (1.0 - 0.1 * b)
		m = int((length + 0.06) * SR)
		roar = burn_texture(m, r)
		roar /= np.abs(roar).max()
		shape = env_adsr(m, 0.012, 0.05, hold_end=length + 0.05)
		shape *= 1 + 0.35 * np.sin(2 * np.pi * r.uniform(14, 22) * np.arange(m) / SR) # Coughing flutter
		burst = roar * shape * strength
		whump = damped_sine(0.18, r.uniform(48, 60), 0.06, start_freq=110) * strength * 0.9
		place(y, burst, at)
		place(y, whump, at)
		at += length + r.uniform(0.08, 0.22)
		strength *= r.uniform(0.62, 0.8)

		if at > 1.2:
			break

	# The valve closes on nothing: a dry click, then silence.
	click_at = min(at + 0.1, 1.4)
	place(y, 0.32 * click(0.03, r.uniform(1600, 2000), decay=0.003), click_at)
	place(y, 0.25 * damped_sine(0.06, 140, 0.015), click_at)
	y = through_hull(y, ring=0.5, corner=3200)
	return fade_tail(normalize(trim_start(y)), 0.02)


sputters = [save(f"eng_sputter_0{k}", sputter(k)) for k in range(1, 4)]


# ---------- Burn loop variants, built on the three reference takes


def smooth_env(x, seconds):
	"""Circular moving-average envelope of |x|."""
	n = len(x)
	w = int(seconds * SR)
	kernel = np.zeros(n)
	kernel[:w] = 1 / w
	kernel = np.roll(kernel, -w // 2)
	return circ_conv(np.abs(x), kernel)


def hammer(ref, k):
	n = len(ref)
	r = np.random.default_rng(400 + k)
	y = circ_eq(ref, lambda f: shelf(f, 140, 5.0) * shelf(f, 1800, -4.0, low=False))
	# Uneven combustion pulses: a big chamber thumping, about 7 a second, never quite even.
	pulses = periodic_pulses(n, 28, 0.03, jitter=0.3, seed=410 + k)
	pulses /= pulses.max()
	thump = circ_eq(periodic_noise(n), lambda f: np.exp(-0.5 * (np.log(np.maximum(f, 1) / 55) / 0.35) ** 2))
	thump /= np.abs(thump).max()
	rumble = circ_eq(periodic_noise(n), lambda f: np.exp(-0.5 * (np.log(np.maximum(f, 1) / 38) / 0.4) ** 2))
	rumble /= np.abs(rumble).max()
	y = y / np.abs(y).max()
	y = y * (0.85 + 0.25 * pulses) + 0.45 * thump * pulses + 0.35 * rumble
	# Rough: a slow wobble in the roar (2 and 5 cycles per loop).
	y *= periodic_lfo(n, 2, 0.06, r.uniform(0, 6)) * periodic_lfo(n, 5, 0.04, r.uniform(0, 6))
	return match_rms(y, REF_RMS + 1.0)


def econ(ref, k):
	n = len(ref)
	r = np.random.default_rng(500 + k)
	y = circ_eq(ref, lambda f: shelf(f, 180, -9.0) * shelf(f, 2200, -2.0, low=False))
	# Lean-burn flutter: a quick, slightly irregular wobble (two close rates beat against each other).
	flutter = periodic_lfo(n, 4 * 11, 0.10, r.uniform(0, 6)) * periodic_lfo(n, 4 * 13, 0.06, r.uniform(0, 6))
	y = y * flutter
	return match_rms(y, REF_RMS - 2.0)


def breacher(ref, k):
	n = len(ref)
	r = np.random.default_rng(600 + k)
	y = circ_eq(ref, lambda f: shelf(f, 2000, 2.5, low=False) * soft_top(f, 6500))
	y = y / np.abs(y).max()
	# Crackle and small pops, heard from far away and through the hull: low-mid, no sizzle.
	pops = np.zeros(n)

	for _ in range(int(4 * r.uniform(9, 13))):
		at = r.integers(0, n)
		length = r.uniform(0.008, 0.03)
		m = int(length * SR)
		pop = r.standard_normal(m) * np.exp(-np.arange(m) / (m * 0.25))
		pop = bp(pop, r.uniform(250, 500), r.uniform(1400, 2600), 2)
		pop += 0.6 * damped_sine(length, r.uniform(90, 160), length * 0.4)
		idx = (np.arange(m) + at) % n
		pops[idx] += r.uniform(0.3, 1.0) * pop

	crackle = np.zeros(n)
	sparks = r.random(n) < 260 / SR
	crackle[sparks] = r.uniform(-1, 1, sparks.sum())
	crackle = circ_eq(crackle, lambda f: np.exp(-0.5 * (np.log(np.maximum(f, 1) / 1300) / 0.55) ** 2))
	pops = circ_conv(pops, hull_ir(length=0.05))
	y = y + 0.35 * pops / np.abs(pops).max() + 0.25 * crackle / np.abs(crackle).max()
	y = circ_eq(y, lambda f: soft_top(f, 4000, 4))
	return match_rms(y, REF_RMS + 0.5)


def aria(ref, k):
	n = len(ref)
	# Even: divide out most of the level wobble, then roll the lows and the grit off a little.
	env = smooth_env(ref, 0.06)
	steady = ref / (env / env.mean()) ** 0.75
	y = circ_eq(steady, lambda f: shelf(f, 110, -4.0) * soft_top(f, 3200, 2))
	return match_rms(y, REF_RMS - 1.0)


variants = {"hammer": hammer, "econ": econ, "breacher": breacher, "aria": aria}
burns = {}

for name, fn in variants.items():
	for k in (1, 2, 3):
		x = save(f"eng_burn_loop_{name}_0{k}", fn(load_ref(k), k))
		burns[f"{name}_0{k}"] = x
		report.append(check_loop(f"eng_burn_loop_{name}_0{k}", x) + f", RMS {rms_db(x):.1f}")


# ---------- eng_vector_gimbal (3 takes, 0.3 s)


def gimbal(take):
	r = np.random.default_rng(700 + take)
	total = 0.32
	n = int(total * SR)
	t = t_axis(total)
	run = r.uniform(0.19, 0.24)
	# Motor speed: spins up fast, holds, coasts to a stop.
	speed = np.clip(t / 0.03, 0, 1) * np.clip((run - t) / 0.05, 0, 1)
	f0 = r.uniform(240, 300) * (0.75 + 0.25 * speed)
	phase = 2 * np.pi * np.cumsum(f0) / SR
	motor = sum(a * np.sin(h * phase) for h, a in [(1, 1.0), (2, 0.5), (3, 0.35), (5, 0.15)])
	teeth = 1 + 0.5 * np.sign(np.sin(phase * r.uniform(0.27, 0.33))) # Gear mesh buzz
	whine = np.sin(2 * np.pi * np.cumsum(f0 * 4.2) / SR) * 0.12
	grit = bp(r.standard_normal(n), 600, 2500) * 0.15
	y = (motor * teeth * 0.4 + whine + grit) * speed
	# Soft stop against the end of travel.
	place(y, 0.35 * damped_sine(0.06, 150, 0.012, start_freq=240), run)
	place(y, 0.12 * click(0.02, 1200, decay=0.003, noise=0.2), run)
	y = through_hull(y, ring=0.5, corner=4200)
	return fade_tail(normalize(trim_start(y)), 0.02)


gimbals = [save(f"eng_vector_gimbal_0{k}", gimbal(k)) for k in range(1, 4)]


# ---------- eng_reverser_close / eng_reverser_open (0.6 s)


def hydraulic(seconds, rising, r):
	n = int(seconds * SR)
	t = t_axis(seconds)
	flow = bp(r.standard_normal(n), 350, 1600, 2)
	flow /= np.abs(flow).max()
	ramp = t / seconds if rising else 1 - t / seconds
	pump = np.sin(2 * np.pi * np.cumsum(95 + 25 * ramp) / SR) + 0.4 * np.sin(2 * np.pi * np.cumsum(190 + 50 * ramp) / SR)
	shape = np.clip(t / 0.03, 0, 1) * (0.4 + 0.6 * ramp)
	return (0.45 * flow + 0.5 * pump) * shape


def reverser_close():
	r = np.random.default_rng(801)
	y = np.zeros(int(0.6 * SR))
	push = 0.36
	place(y, 0.55 * hydraulic(push, True, r), 0.0)
	place(y, 1.0 * metal_clunk(0.25, size=1.0, weight=1.2), push)
	y = through_hull(y, ring=0.45, corner=5000)
	return fade_tail(normalize(trim_start(y)), 0.02)


def reverser_open():
	r = np.random.default_rng(802)
	y = np.zeros(int(0.6 * SR))
	release = 0.34
	hiss = hydraulic(release, False, r)
	hiss = 0.4 * hiss + 0.25 * bp(r.standard_normal(len(hiss)), 900, 3000) * np.linspace(1, 0, len(hiss)) ** 2
	place(y, hiss, 0.0)
	place(y, 0.6 * metal_clunk(0.2, size=0.8, weight=0.5), release)
	y = through_hull(y, ring=0.45, corner=5000)
	return fade_tail(normalize(trim_start(y)), 0.02)


rev_close = save("eng_reverser_close", reverser_close())
rev_open = save("eng_reverser_open", reverser_open())


# ---------- eng_drop_tank_jettison (0.5 s, Contact)


def bolt_pop(r):
	m = int(0.05 * SR)
	burst = r.standard_normal(m) * np.exp(-np.arange(m) / (0.004 * SR))
	burst = lp(burst, 3500, 2)
	return burst + 0.9 * damped_sine(0.05, r.uniform(85, 105), 0.014, start_freq=220)


def jettison():
	r = np.random.default_rng(901)
	total = 0.5
	n = int(total * SR)
	y = np.zeros(n)
	place(y, bolt_pop(r), 0.0)
	place(y, 0.85 * bolt_pop(r), r.uniform(0.035, 0.05))
	# The mounts let go: a short shudder through the frame, fading to nothing.
	t = t_axis(0.3)
	shudder = sum(a * np.sin(2 * np.pi * f * t + r.uniform(0, 6)) for f, a in [(118, 1.0), (241, 0.6), (433, 0.35), (710, 0.15)])
	shudder *= (1 + 0.6 * np.sin(2 * np.pi * 24 * t)) * np.exp(-t / 0.07)
	place(y, 0.45 * shudder, 0.06)
	y = np.convolve(y, hull_ir(length=0.08, brightness=1.4))[:n] * 0.6 + y * 0.4
	y = lp(lp(y, 4500, 2), 5500, 2)
	return fade_tail(normalize(trim_start(y)), 0.03)


jet = save("eng_drop_tank_jettison", jettison())

print("\n".join(report))
