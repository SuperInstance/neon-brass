"""Neon Brass look-dev (#49): faction portraits for the AI thinking panels, from
docs/concept/portrait_hackers.jpg and portrait_suits.jpg. Local processing only (Pillow).
Usage: python portraits.py <repo root> <out dir>; copy portrait_*.png to
game/assets/ui/neon_brass_concept/. Square head-and-shoulders crop, Lanczos to 512 px."""
import sys
from PIL import Image
R, OUT = sys.argv[1], sys.argv[2]
CROPS = {"hackers": (130, 70, 930, 870), "suits": (102, 90, 922, 910)}   # suits: inside the gear frame
for name, box in CROPS.items():
    im = Image.open(f"{R}/docs/concept/portrait_{name}.jpg").convert("RGB").crop(box)
    im.resize((512, 512), Image.LANCZOS).save(f"{OUT}/portrait_{name}.png", optimize=True)
    print(name, box)
