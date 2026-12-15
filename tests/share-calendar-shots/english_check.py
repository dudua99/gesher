"""Checks that each English shot keeps upstream main's layout, without opening it.

The right-to-left fix must leave English choosers as they are. For each en-after-X.png
with en-before-X.png in the other folder, compares the two reduced to layout blocks, as
check_rtl_shots.py does for Hebrew: as is ("same") and mirrored. The English layout is
kept when "same" is the smaller distance.

Usage: python english_check.py <before folder> <after folder>   (exit 1 if any English
shot is closer to main's mirrored layout than to main's own)
"""
import pathlib
import sys

from PIL import Image, ImageChops, ImageOps, ImageStat

SIZE = (48, 96)  # the block size check_rtl_shots.py uses: text detail must not decide


def layout(path):
    return ImageOps.grayscale(Image.open(path)).resize(SIZE, Image.Resampling.BOX)


def distance(a, b):
    return ImageStat.Stat(ImageChops.difference(a, b)).mean[0]


def main(before, after):
    mirrored_count = 0
    for shot in sorted(pathlib.Path(after).glob('en-after-*.png')):
        scene = shot.name[len('en-after-'):-len('.png')]
        main_shot = pathlib.Path(before) / f'en-before-{scene}.png'
        if not main_shot.exists():
            continue
        now, then = layout(shot), layout(main_shot)
        same, mirrored = distance(now, then), distance(now, ImageOps.mirror(then))
        kept = same < mirrored
        mirrored_count += not kept
        print(f"{'SAME    ' if kept else 'MIRRORED'} en-{scene:24} same={same:6.2f} mirrored={mirrored:6.2f}")
    print(f'{mirrored_count} English screens not laid out as on main')
    return 1 if mirrored_count else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1], sys.argv[2]))
