# Dev tool: puts the Collier room captures on one board, same scale, with the numbers under each.
# Run after collier_rooms_capture.tscn. Writes captures/board.png.
import json
import sys
from PIL import Image, ImageDraw, ImageFont

FOLDER = sys.argv[1] if len(sys.argv) > 1 else "captures"
ROWS = [
	("0_current", "Current"),
	("a_spine", "A · Long spine"),
	("b_broad", "B · Broad body"),
	("c_short_deck", "C · Short deck"),
	("d_shoulders", "D · Shoulders"),
]
CROP = (410, 230, 1520, 690)
LABEL_W, GAP = 330, 10
BG = (13, 17, 23)
INK = (219, 209, 178)
DIM = (150, 145, 130)

stats = json.load(open(f"{FOLDER}/stats.json"))
base = stats["0_current"]
cell_w, cell_h = CROP[2] - CROP[0], CROP[3] - CROP[1]
board = Image.new("RGB", (LABEL_W + cell_w + GAP * 2, (cell_h + GAP) * len(ROWS) + GAP), BG)
draw = ImageDraw.Draw(board)
title = ImageFont.truetype("DejaVuSans-Bold.ttf", 26)
small = ImageFont.truetype("DejaVuSans.ttf", 17)

for row, (name, label) in enumerate(ROWS):
	top = GAP + row * (cell_h + GAP)
	board.paste(Image.open(f"{FOLDER}/{name}.png").convert("RGB").crop(CROP), (LABEL_W + GAP, top))
	s = stats[name]
	lines = [
		f"Ore bins: {s['bin_area']:,} px² (x{s['bin_area'] / base['bin_area']:.1f})",
		f"Biggest room: {s['biggest']:,} px²",
		f"Well deck: {s['deck']:,} px² (x{s['deck'] / base['deck']:.2f})",
		f"Length: +{s['length_change']} px" if s["length_change"] else "Length: unchanged",
		f"{s['rooms']} slots",
	]
	draw.text((GAP + 6, top + 120), label, fill=INK, font=title)
	y = top + 165

	for line in lines:
		draw.text((GAP + 6, y), line, fill=DIM, font=small)
		y += 26

board.save(f"{FOLDER}/board.png")
print("ok", board.size)
