#!/usr/bin/env python3
"""Draws the app icon and the Safari extension icons: the red shield with a
white cross that the Chrome extension of Your Adblocker uses.

Writes the app icon set (iOS and macOS) into App/Sources/Assets.xcassets and
the extension icons into WebExtension/js/static/images. Standard library only.
"""
import json
import os
import struct
import zlib

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
RED = (229, 72, 77)
WHITE = (255, 255, 255)

# Outline of the shield in a 512-unit square, measured from the Chrome icon.
LEFT = [(256, 38), (69, 112), (69, 260), (76, 300), (90, 340), (114, 380), (151, 420), (194, 450), (227, 465), (256, 473)]
SHIELD = LEFT + [(512 - x, y) for x, y in reversed(LEFT[:-1])]
CROSS = [((177, 177), (335, 335)), ((335, 177), (177, 335))]
CROSS_HALF_WIDTH = 25


def inside_polygon(x, y, polygon):
    inside = False
    j = len(polygon) - 1
    for i in range(len(polygon)):
        xi, yi = polygon[i]
        xj, yj = polygon[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


def distance_to_segment(px, py, a, b):
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return ((px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2) ** 0.5


def shield_colour(x, y):
    """Colour of the shield artwork at a point in the 512-unit square, or None."""
    if not inside_polygon(x, y, SHIELD):
        return None
    for a, b in CROSS:
        if distance_to_segment(x, y, a, b) <= CROSS_HALF_WIDTH:
            return WHITE
    return RED


def in_rounded_square(x, y, size, radius):
    cx = min(max(x, radius), size - radius)
    cy = min(max(y, radius), size - radius)
    return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2


def sample(u, v, style):
    """(r, g, b, a) at a point of the unit square for one icon style."""
    if style == "plain":            # transparent background, shield fills the square
        colour = shield_colour(u * 512, v * 512)
        return (*colour, 255) if colour else (0, 0, 0, 0)
    if style == "ios":              # full white square; the system rounds the corners
        scale = 0.70
    else:                           # "mac": white rounded square with a margin
        if not in_rounded_square(u, v, 1.0, 0.0) or not in_rounded_square((u - 0.1) / 0.8, (v - 0.1) / 0.8, 1.0, 0.225):
            return (0, 0, 0, 0)
        scale = 0.56
    x = (u - 0.5) / scale * 512 + 256
    y = (v - 0.5) / scale * 512 + 256
    colour = shield_colour(x, y) if 0 <= x <= 512 and 0 <= y <= 512 else None
    return (*(colour or WHITE), 255)


def render(size, style):
    n = 4 if size <= 256 else 3
    rows = []
    for py in range(size):
        row = bytearray([0])
        for px in range(size):
            total = [0, 0, 0, 0]
            for sy in range(n):
                for sx in range(n):
                    r, g, b, a = sample((px + (sx + 0.5) / n) / size, (py + (sy + 0.5) / n) / size, style)
                    total[0] += r * a
                    total[1] += g * a
                    total[2] += b * a
                    total[3] += a
            if total[3]:
                row += bytes([round(total[0] / total[3]), round(total[1] / total[3]), round(total[2] / total[3]), round(total[3] / (n * n))])
            else:
                row += bytes(4)
        rows.append(bytes(row))
    return b"".join(rows)


def write_png(path, size, style):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(render(size, style), 9)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as file:
        file.write(png)


def main():
    extension = os.path.join(ROOT, "WebExtension", "js", "static", "images")
    for size in (16, 32, 48, 96, 128, 256, 512):
        write_png(os.path.join(extension, f"icon-{size}.png"), size, "plain")

    catalog = os.path.join(ROOT, "App", "Sources", "Assets.xcassets")
    icon_set = os.path.join(catalog, "AppIcon.appiconset")
    images = [{"filename": "ios-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}]
    write_png(os.path.join(icon_set, "ios-1024.png"), 1024, "ios")
    for points in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            pixels = points * scale
            name = f"mac-{pixels}.png"
            if not os.path.exists(os.path.join(icon_set, name)):
                write_png(os.path.join(icon_set, name), pixels, "mac")
            images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{points}x{points}"})
    with open(os.path.join(icon_set, "Contents.json"), "w") as file:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, file, indent=2)
    with open(os.path.join(catalog, "Contents.json"), "w") as file:
        json.dump({"info": {"author": "xcode", "version": 1}}, file, indent=2)
    print("wrote", os.path.normpath(icon_set), "and", os.path.normpath(extension))


if __name__ == "__main__":
    main()
