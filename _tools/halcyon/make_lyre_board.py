# Dev tool: puts the six Lyre captures on one board (close-up left, in the field right, one row per
# proposal) and writes captures/lyre_board.png. Run after lyre_capture.tscn.
import sys
from PIL import Image, ImageDraw, ImageFont

FOLDER = sys.argv[1] if len(sys.argv) > 1 else "captures"
ROWS = [("a_lyre", "A · Lyre"), ("b_bezel", "B · Bezel"), ("c_orchid", "C · Orchid")]
CELL_W, CELL_H, LABEL_H, GAP = 960, 540, 44, 12
BG = (13, 10, 18)
INK = (227, 207, 159)

board = Image.new("RGB", (CELL_W * 2 + GAP * 3, (CELL_H + LABEL_H + GAP) * len(ROWS) + GAP), BG)
draw = ImageDraw.Draw(board)

try:
	font = ImageFont.truetype("DejaVuSerif.ttf", 26)
except OSError:
	font = ImageFont.load_default()

for row, (name, label) in enumerate(ROWS):
	top = GAP + row * (CELL_H + LABEL_H + GAP)
	draw.text((GAP, top + 8), label, fill=INK, font=font)

	for column, kind in enumerate(["close", "field"]):
		image = Image.open(f"{FOLDER}/lyre_{name}_{kind}.png").convert("RGB")
		# Keep the aspect: scale to fill the cell, then crop the middle
		scale = max(CELL_W / image.width, CELL_H / image.height)
		image = image.resize((round(image.width * scale), round(image.height * scale)), Image.NEAREST)
		left = (image.width - CELL_W) // 2
		upper = (image.height - CELL_H) // 2
		image = image.crop((left, upper, left + CELL_W, upper + CELL_H))
		board.paste(image, (GAP + column * (CELL_W + GAP), top + LABEL_H))

board.save(f"{FOLDER}/lyre_board.png")
print("ok", board.size)
