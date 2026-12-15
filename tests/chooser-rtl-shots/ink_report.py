"""Reports where each screenshot has ink, band by band, without anyone opening it.

For every PNG under the given folder, splits the image into 12-pixel horizontal bands
and prints, for each band with ink, the leftmost and rightmost ink column. Ink is a
pixel at least 60 grey levels away from the band's most common grey level. Comparing
an English and a Hebrew shot's lines shows which elements changed sides.

Usage: python ink_report.py <shots folder>
"""
import collections
import pathlib
import sys

from PIL import Image, ImageOps

BAND = 12
CONTRAST = 60


def ink_bands(path):
    image = ImageOps.grayscale(Image.open(path))
    width, height = image.size
    pixels = image.load()
    for top in range(0, height, BAND):
        rows = range(top, min(top + BAND, height))
        background = collections.Counter(pixels[x, y] for y in rows for x in range(width)).most_common(1)[0][0]
        columns = [x for x in range(width) if any(abs(pixels[x, y] - background) >= CONTRAST for y in rows)]
        if columns:
            yield top, columns[0], columns[-1], width


def main(folder):
    for path in sorted(pathlib.Path(folder).rglob('*.png')):
        for top, left, right, width in ink_bands(path):
            print(f'{path.stem:20} y={top:4} ink x={left:4}..{right:4} of {width}')


if __name__ == '__main__':
    main(sys.argv[1])
