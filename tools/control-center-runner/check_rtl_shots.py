"""Checks that Hebrew screenshots are laid out right-to-left, without opening them.

A right-to-left screen is the English screen's layout mirrored (header, cards and icons
change sides). A capture that skips the window's mirror keeps the English layout instead.
For each he-X.png with en-X.png beside it, compares the Hebrew screen, reduced to its
layout blocks, with the English one as is and mirrored.

Usage: python tools/control-center-runner/check_rtl_shots.py <shots folder>   (exit 1 if any Hebrew screen is not right-to-left)
"""
import pathlib
import sys

from PIL import Image, ImageChops, ImageOps, ImageStat

SIZE = (48, 96)  # blocks only: text detail must not decide


def layout(path):
    return ImageOps.grayscale(Image.open(path)).resize(SIZE, Image.Resampling.BOX)


def distance(a, b):
    return ImageStat.Stat(ImageChops.difference(a, b)).mean[0]


def main(folder):
    folder = pathlib.Path(folder)
    bad = 0
    for he in sorted(folder.glob('he-*.png')):
        en = he.with_name('en-' + he.name[3:])
        if not en.exists():
            continue
        h, e = layout(he), layout(en)
        same, mirrored = distance(h, e), distance(h, ImageOps.mirror(e))
        rtl = mirrored < same
        bad += not rtl
        print(f"{'RTL ' if rtl else 'LTR!'} {he.name:28} same={same:6.2f} mirrored={mirrored:6.2f}")
    print(f'{bad} Hebrew screens not right-to-left')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1]))
