#!/usr/bin/env python3
"""Generate Trap Tower's launcher icon (godot/assets/icon.png).

Design: Icon B from the simple v2 package (user picked Opening +
Icon B, 16 Dec 2026): flat orange field, black round-head hero
mid-jump over four purple spikes toward a white arch door, zero
text. Geometry is the make_v2.py icon_b() drawing (512x512):
spikes(96, 430, 4, 56, 56), hero(208, 360, 180),
door(378, 430, 110, 200).

The PNG is a build artifact, NOT committed (the snapshot-push path
is UTF-8 text only). CI runs this script before the Godot import
step; local developers run it once after checkout. Standard
library only (no Pillow), deterministic output. The raster rules
below reproduce the reference mockup pixel-for-pixel (verified
against icon_candidate_b.png: 0 differing pixels): spikes are
point-in-triangle, ellipses are row spans, hero limbs are
wide-line quads with truncated perpendicular offsets, and the
two arch side points match the reference pieslice raster.

Usage: python3 tools/make_icon.py [--out PATH]
"""

import argparse
import math
import struct
import sys
import zlib
from pathlib import Path

W, H = 512, 512
ORANGE = (232, 135, 30)   # E8871E
PURPLE = (43, 10, 138)    # 2B0A8A
WHITE = (255, 255, 255)
BLACK = (0, 0, 0)


def _png_chunk(kind: bytes, data: bytes) -> bytes:
    return (
        struct.pack(">I", len(data))
        + kind
        + data
        + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    )


class Canvas:
    def __init__(self) -> None:
        self.px = [[ORANGE] * W for _ in range(H)]

    def set(self, x: int, y: int, col) -> None:
        if 0 <= x < W and 0 <= y < H:
            self.px[y][x] = col

    def span(self, y: int, x0: int, x1: int, col) -> None:
        for x in range(max(0, x0), min(W - 1, x1) + 1):
            self.px[y][x] = col

    def rect(self, x0: int, y0: int, x1: int, y1: int, col) -> None:
        for y in range(y0, y1 + 1):
            self.span(y, x0, x1, col)

    def triangle(self, a, b, c, col) -> None:
        def sign(px, py, p, q):
            return (px - q[0]) * (p[1] - q[1]) - (p[0] - q[0]) * (py - q[1])

        min_x = int(min(a[0], b[0], c[0]))
        max_x = int(max(a[0], b[0], c[0]))
        min_y = int(min(a[1], b[1], c[1]))
        max_y = int(max(a[1], b[1], c[1]))
        for y in range(min_y, max_y + 1):
            for x in range(min_x, max_x + 1):
                d1 = sign(x, y, a, b)
                d2 = sign(x, y, b, c)
                d3 = sign(x, y, c, a)
                neg = d1 < 0 or d2 < 0 or d3 < 0
                pos = d1 > 0 or d2 > 0 or d3 > 0
                if not (neg and pos):
                    self.set(x, y, col)

    def ellipse_rows(self, cx, cy, rx, ry, col, mode, ymax=None) -> None:
        for y in range(H):
            if ymax is not None and y > ymax:
                continue
            t = (y - cy) / ry
            if abs(t) > 1:
                continue
            dx = rx * math.sqrt(1.0 - t * t)
            if mode == "round":
                lo = round(cx - dx)
                hi = round(cx + dx)
            else:  # ceil/floor
                lo = math.ceil(cx - dx)
                hi = math.floor(cx + dx)
            if hi >= lo:
                self.span(y, lo, hi, col)

    def wide_line(self, a, b, width, col) -> None:
        ax, ay = int(a[0]), int(a[1])
        bx, by = int(b[0]), int(b[1])
        dx, dy = bx - ax, by - ay
        length = math.hypot(dx, dy)
        nx = int(-dy / length * (width / 2.0))
        ny = int(dx / length * (width / 2.0))
        quad = [(ax + nx, ay + ny), (bx + nx, by + ny),
                (bx - nx, by - ny), (ax - nx, ay - ny)]
        for y in range(H):
            xs = []
            for i in range(4):
                x1, y1 = quad[i]
                x2, y2 = quad[(i + 1) % 4]
                if (y1 <= y < y2) or (y2 <= y < y1):
                    xs.append(x1 + (y - y1) * (x2 - x1) / (y2 - y1))
            xs.sort()
            for i in range(0, len(xs) - 1, 2):
                lo = round(xs[i])
                hi = round(xs[i + 1])
                if hi >= lo:
                    self.span(y, lo, hi, col)
        for x, y in quad:
            self.set(x, y, col)


def render() -> bytes:
    c = Canvas()
    # Four purple spikes: spikes(96, 430, 4, 56, 56).
    for i in range(4):
        sx = 96 + i * 56
        c.triangle((sx, 430), (sx + 28, 374), (sx + 56, 430), PURPLE)
    # White arch door: door(378, 430, 110, 200) — rect + arch cap.
    c.rect(323, 285, 433, 430, WHITE)
    c.ellipse_rows(378, 285, 55.4, 55.45, WHITE, "ceil_floor", ymax=285)
    # Arch side points of the reference pieslice raster.
    c.set(323, 278, WHITE)
    c.set(433, 278, WHITE)
    # Hero mid-jump: hero(208, 360, 180), limb width 19.
    c.ellipse_rows(207.5, 208.5, 28.4, 28.8, BLACK, "round")
    for a, b in [((208, 231.84), (208, 284.4)),
                 ((208, 246.24), (168.4, 285.84)),
                 ((208, 246.24), (247.6, 285.84)),
                 ((208, 284.4), (172, 360)),
                 ((208, 284.4), (244, 360))]:
        c.wide_line(a, b, 19, BLACK)
    # Door knob.
    c.ellipse_rows(402, 340, 5.0, 5.5, PURPLE, "round")

    rows = []
    for y in range(H):
        row = bytearray()
        for x in range(W):
            row += bytes(c.px[y][x])
        rows.append(b"\x00" + bytes(row))
    raw = b"".join(rows)
    ihdr = struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", zlib.compress(raw, level=9))
        + _png_chunk(b"IEND", b"")
    )


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=None)
    args = ap.parse_args()
    out = (
        Path(args.out)
        if args.out
        else Path(__file__).resolve().parent.parent / "godot" / "assets" / "icon.png"
    )
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(render())
    print(f"icon written: {out} ({out.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
