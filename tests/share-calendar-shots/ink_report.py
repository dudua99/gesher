"""Reports where each screenshot has ink, band by band, without anyone opening it.

For every PNG under the given folder, drops the 8-pixel invisible frame border on each
side, splits the rest into 12-pixel horizontal bands and prints, for each band with
ink, its runs of ink columns (in the cropped image; runs closer than 6 columns are
joined). Ink is a pixel at least 60 grey levels away from the band's most common grey
level. Comparing
an English and a Hebrew shot's lines shows which elements changed sides.

Usage: python ink_report.py <shots folder>
"""
import collections
import pathlib
import sys

from PIL import Image, ImageOps

BAND = 12
CONTRAST = 60
BORDER = 8  # the dialog's invisible resize border, captured on the left, right and bottom
GAP = 6


def runs(columns):
    """Joins sorted ink columns into (first, last) runs."""
    joined = []
    for x in columns:
        if joined and x - joined[-1][1] < GAP:
            joined[-1][1] = x
        else:
            joined.append([x, x])
    return joined


def ink_bands(path):
    image = ImageOps.grayscale(Image.open(path))
    image = image.crop((BORDER, 0, image.width - BORDER, image.height - BORDER))
    width, height = image.size
    pixels = image.load()
    for top in range(0, height, BAND):
        rows = range(top, min(top + BAND, height))
        background = collections.Counter(pixels[x, y] for y in rows for x in range(width)).most_common(1)[0][0]
        columns = [x for x in range(width) if any(abs(pixels[x, y] - background) >= CONTRAST for y in rows)]
        if columns:
            yield top, runs(columns), width


def main(folder):
    root = pathlib.Path(folder)
    for path in sorted(root.rglob('*.png')):
        name = path.relative_to(root).with_suffix('').as_posix()
        for top, ink, width in ink_bands(path):
            spans = ' '.join(f'{first}..{last}' for first, last in ink)
            print(f'{name:34} y={top:4} of {width}: {spans}')


if __name__ == '__main__':
    main(sys.argv[1])
