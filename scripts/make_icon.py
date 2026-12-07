#!/usr/bin/env python3
"""Generate a clean macOS AppIcon.icns for 主持计时 (MeetingHostTimer) using CoreGraphics via Swift or Pillow."""
import math
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ICONSET = ROOT / ".build" / "AppIcon.iconset"
ICNS_OUT = ROOT / ".build" / "AppIcon.icns"

SWIFT_DRAW = r'''
import AppKit

let size = CGSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()

guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }

// Background rounded squircle
let rect = CGRect(x: 64, y: 64, width: 896, height: 896)
let path = CGPath(roundedRect: rect, cornerWidth: 205, cornerHeight: 205, transform: nil)
ctx.saveGState()
ctx.addPath(path)
ctx.clip()

let colors = [
    NSColor(srgbRed: 0.14, green: 0.42, blue: 0.96, alpha: 1.0).cgColor,
    NSColor(srgbRed: 0.05, green: 0.62, blue: 0.72, alpha: 1.0).cgColor
] as CFArray
let space = CGColorSpaceCreateDeviceRGB()
let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0.0, 1.0])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 120, y: 960), end: CGPoint(x: 900, y: 64), options: [])

// Top glass highlight
let highlightColors = [
    NSColor.white.withAlphaComponent(0.36).cgColor,
    NSColor.white.withAlphaComponent(0.0).cgColor
] as CFArray
let hiGrad = CGGradient(colorsSpace: space, colors: highlightColors, locations: [0.0, 1.0])!
ctx.drawLinearGradient(hiGrad, start: CGPoint(x: 512, y: 960), end: CGPoint(x: 512, y: 460), options: [])
ctx.restoreGState()

// Subtle outer glass rim
ctx.addPath(path)
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.42).cgColor)
ctx.setLineWidth(14)
ctx.strokePath()

// Center translucent clock ring
let center = CGPoint(x: 512, y: 520)
let ringRadius: CGFloat = 270
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
ctx.setLineWidth(44)
ctx.addArc(center: center, radius: ringRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
ctx.strokePath()

// Active countdown arc (from 12 o'clock clockwise ~72%)
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
ctx.setLineCap(.round)
ctx.setLineWidth(44)
ctx.addArc(center: center, radius: ringRadius, startAngle: .pi / 2, endAngle: -.pi * 0.95, clockwise: true)
ctx.strokePath()

// Clock hands
ctx.setStrokeColor(NSColor.white.cgColor)
ctx.setLineWidth(34)
ctx.setLineCap(.round)
ctx.move(to: center)
ctx.addLine(to: CGPoint(x: center.x, y: center.y + 150))
ctx.strokePath()

ctx.setLineWidth(28)
ctx.move(to: center)
ctx.addLine(to: CGPoint(x: center.x + 115, y: center.y - 55))
ctx.strokePath()

// Center dot
ctx.setFillColor(NSColor.white.cgColor)
ctx.fillEllipse(in: CGRect(x: center.x - 24, y: center.y - 24, width: 48, height: 48))

// Dual-room indicator pills at bottom
let dotY: CGFloat = 175
let leftDot = CGRect(x: 422, y: dotY, width: 52, height: 52)
let rightDot = CGRect(x: 550, y: dotY, width: 52, height: 52)
ctx.setFillColor(NSColor(srgbRed: 0.99, green: 0.78, blue: 0.28, alpha: 1.0).cgColor)
ctx.fillEllipse(in: leftDot)
ctx.setFillColor(NSColor(srgbRed: 0.45, green: 0.96, blue: 0.78, alpha: 1.0).cgColor)
ctx.fillEllipse(in: rightDot)

image.unlockFocus()

let tiff = image.tiffRepresentation!
let rep = NSBitmapImageRep(data: tiff)!
let png = rep.representation(using: .png, properties: [:])!
let outPath = CommandLine.arguments[1]
try! png.write(to: URL(fileURLWithPath: outPath))
'''

def main():
    build_dir = ROOT / ".build"
    build_dir.mkdir(parents=True, exist_ok=True)
    swift_file = build_dir / "draw_icon.swift"
    swift_file.write_text(SWIFT_DRAW, encoding="utf-8")
    png_1024 = build_dir / "icon_1024.png"

    env = os.environ.copy()
    env["CLANG_MODULE_CACHE_PATH"] = "/tmp/mht-swift-module-cache"
    subprocess.run(
        ["swift", str(swift_file), str(png_1024)],
        check=True,
        env=env,
    )

    if ICONSET.exists():
        shutil.rmtree(ICONSET)
    ICONSET.mkdir(parents=True)

    import struct

    # Write standard Apple ICNS container directly (PNG-in-ICNS, works on all macOS versions)
    icns_types = [
        (b"icp4", 16),
        (b"icp5", 32),
        (b"icp6", 64),
        (b"ic07", 128),
        (b"ic08", 256),
        (b"ic09", 512),
        (b"ic10", 1024),
    ]
    chunks = bytearray()
    for ostype, px in icns_types:
        tmp_png = ICONSET / f"icns_{px}.png"
        subprocess.run(
            ["sips", "-s", "format", "png", "-z", str(px), str(px), str(png_1024), "--out", str(tmp_png)],
            check=True,
            stdout=subprocess.DEVNULL,
        )
        data = tmp_png.read_bytes()
        chunks += ostype + struct.pack(">I", len(data) + 8) + data

    total_len = len(chunks) + 8
    ICNS_OUT.write_bytes(b"icns" + struct.pack(">I", total_len) + bytes(chunks))
    print(f"Generated icon: {ICNS_OUT} ({total_len} bytes)")

if __name__ == "__main__":
    main()
