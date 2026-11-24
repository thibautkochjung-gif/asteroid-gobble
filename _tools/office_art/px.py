import numpy as np
from PIL import Image, ImageDraw

W, H = 640, 360


def hexc(h):
	h = h.lstrip("#")
	return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def ramp(dark, light, n):
	a, b = hexc(dark), hexc(light)
	return [a + (b - a) * i / (n - 1) for i in range(n)]


PALETTE = np.array(
	[hexc("#07060b"), hexc("#0f0e12")]
	+ ramp("#151417", "#3b3833", 4)
	+ ramp("#4a463f", "#b3a99a", 5)
	+ ramp("#c9bfae", "#f2ead9", 2)
	+ ramp("#3a1d12", "#9a5536", 4)
	+ ramp("#5a420c", "#f5cc5c", 5)
	+ ramp("#0b1a0a", "#c4f0a0", 6)
	+ ramp("#0c1622", "#7fb3cc", 5)
	+ ramp("#120c1f", "#4a3266", 4)
	+ ramp("#7a2a0c", "#ff8a5c", 3)
	+ ramp("#5a4628", "#e6cc94", 4)
	+ [hexc("#fff4d6")]
)

BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16 - 0.47


class Canvas:
	def __init__(self, w=W, h=H):
		self.w, self.h = w, h
		self.alb = np.zeros((h, w, 3))
		self.face = np.ones((h, w))
		self.emis = np.zeros((h, w, 3))
		self.unlit = np.zeros((h, w), bool)
		self.ink = np.zeros((h, w), bool)
		self.lights = []
		yy, xx = np.mgrid[0:h, 0:w]
		self.xx, self.yy = xx, yy
		self.rng = np.random.default_rng(7)
		self.group = None
		self.groups = {}

	def mask(self, pts=None, rect=None, ellipse=None, line=None, width=1):
		img = Image.new("L", (self.w, self.h), 0)
		d = ImageDraw.Draw(img)
		if pts is not None:
			d.polygon([tuple(map(float, p)) for p in pts], fill=255)
		if rect is not None:
			x0, y0, x1, y1 = rect
			d.rectangle([x0, y0, x1 - 1, y1 - 1], fill=255)
		if ellipse is not None:
			d.ellipse(ellipse, fill=255)
		if line is not None:
			d.line([tuple(map(float, p)) for p in line], fill=255, width=width)
		return np.array(img) > 127

	def paint(self, m, col, face=1.0, emis=None, unlit=False, noise=0.0, grad=None):
		for name, other in self.groups.items():
			if name != self.group:
				self.groups[name] = other & ~m
		if self.group:
			self.groups[self.group] = self.groups.get(self.group, np.zeros(m.shape, bool)) | m
		c = hexc(col) if isinstance(col, str) else np.array(col)
		base = np.broadcast_to(c, (self.h, self.w, 3)).copy()
		if noise:
			n = self.rng.normal(0, noise, (self.h, self.w))[..., None]
			base = base * (1 + n)
		if grad is not None:
			# grad: (axis, start, end, f0, f1) brightness along an axis
			axis, s, e, f0, f1 = grad
			t = np.clip(((self.yy if axis == "y" else self.xx) - s) / max(e - s, 1), 0, 1)
			base = base * (f0 + (f1 - f0) * t)[..., None]
		self.alb[m] = base[m]
		self.face[m] = face
		self.unlit[m] = unlit
		self.ink[m] = False
		if emis is not None:
			e = hexc(emis) if isinstance(emis, str) else np.array(emis)
			self.emis[m] = e
		else:
			self.emis[m] = 0

	def poly(self, pts, col, face=1.0, outline=True, **kw):
		m = self.mask(pts=pts)
		self.paint(m, col, face, **kw)
		if outline:
			self.outline(pts)
		return m

	def rect(self, x0, y0, x1, y1, col, face=1.0, outline=False, **kw):
		m = self.mask(rect=(x0, y0, x1, y1))
		self.paint(m, col, face, **kw)
		if outline:
			self.outline([(x0, y0), (x1 - 1, y0), (x1 - 1, y1 - 1), (x0, y1 - 1)])
		return m

	def outline(self, pts):
		m = self.mask(line=list(pts) + [pts[0]], width=1)
		self.ink |= m

	def line(self, pts, col, width=1, emis=None, unlit=False, face=1.0):
		m = self.mask(line=pts, width=width)
		self.paint(m, col, face, emis=emis, unlit=unlit)
		return m

	def px(self, x, y, col, emis=None):
		x, y = int(x), int(y)
		if 0 <= x < self.w and 0 <= y < self.h:
			self.alb[y, x] = hexc(col)
			self.ink[y, x] = False
			self.unlit[y, x] = emis is not None
			if emis is not None:
				self.emis[y, x] = hexc(emis)

	def light(self, x, y, col, radius, power=1.0, ystretch=1.0):
		self.lights.append((x, y, hexc(col), radius, power, ystretch))

	def render(self, ambient=0.28, ambient_col="#9aa0c0", dither=0.055, glow=True, post=None):
		lightmap = np.broadcast_to(hexc(ambient_col) * ambient, (self.h, self.w, 3)).copy()
		for x, y, c, r, p, ys in self.lights:
			d2 = ((self.xx - x) ** 2 + ((self.yy - y) / ys) ** 2) / r ** 2
			lightmap += c[None, None, :] * (p / (1 + d2 * 3))[..., None] * np.exp(-d2 * 0.6)[..., None]
		out = self.alb * lightmap * self.face[..., None] * 1.25
		out[self.unlit] = self.alb[self.unlit]
		out += self.emis
		if glow:
			e = self.emis.copy()
			from PIL import ImageFilter
			for rad, amt in ((3, 0.35), (10, 0.25)):
				img = Image.fromarray((np.clip(e, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(rad))
				out += np.array(img) / 255 * amt
		out[self.ink] = hexc("#0b0a0d")
		if post is not None:
			out = post(out)
		return self.quantize(out, dither)

	def quantize(self, img, dither):
		t = BAYER[self.yy % 4, self.xx % 4][..., None] * dither
		img = np.clip(img + t, 0, 1)
		flat = img.reshape(-1, 3)
		# perceptual-ish weights
		wgt = np.array([0.35, 0.45, 0.2])
		d = (((flat[:, None, :] - PALETTE[None, :, :]) ** 2) * wgt).sum(-1)
		idx = d.argmin(1)
		return PALETTE[idx].reshape(self.h, self.w, 3)


def save(img, path, scale=2):
	im = Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8))
	im = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
	im.save(path)
