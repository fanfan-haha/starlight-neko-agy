#!/usr/bin/env python3
"""Render animated WebP wallpapers (Christmas or Winter) into plugin/assets/.

Usage:
  uv run --no-project --with pillow --with numpy python3 scripts/build_wallpapers.py --style xmas
  uv run --no-project --with pillow --with numpy python3 scripts/build_wallpapers.py --style winter
"""
from __future__ import annotations

import argparse
import math
import random
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

PROJECT_ROOT = Path(__file__).resolve().parent.parent
BG_DIR = PROJECT_ROOT / "raw_assets" / "backgrounds"
ASSETS_DIR = PROJECT_ROOT / "assets"

N_FRAMES = 48
FRAME_MS = 125


def sample_center_rgb(path: Path) -> tuple[int, int, int]:
    arr = np.asarray(Image.open(path).convert("RGB"), dtype=np.float32)
    h, w, _ = arr.shape
    patch = arr[int(h * 0.35):int(h * 0.65), int(w * 0.38):int(w * 0.62)]
    med = np.median(patch.reshape(-1, 3), axis=0)
    return (int(round(float(med[0]))), int(round(float(med[1]))), int(round(float(med[2]))))


def build_chat_base(src_path: Path, bg_rgb: tuple[int, int, int], size: tuple[int, int], mode: str) -> Image.Image:
    tw, th = size
    src = Image.open(src_path).convert("RGB")
    sw = int(round(src.width * (th / src.height)))
    scaled = src.resize((sw, th), Image.Resampling.LANCZOS)
    src_arr = np.asarray(scaled, dtype=np.float32)

    canvas = np.empty((th, tw, 3), dtype=np.float32)
    canvas[:, :, 0], canvas[:, :, 1], canvas[:, :, 2] = bg_rgb

    strip_w = int(tw * 0.27)
    left_strip = src_arr[:, :strip_w, :]
    right_strip = src_arr[:, sw - strip_w:, :]

    edge_strength = 0.86 if mode == "dark" else 0.88
    xs = np.linspace(0.0, 1.0, strip_w, dtype=np.float32)
    w_left = (np.clip((1.0 - xs) / 0.28, 0.0, 1.0) ** 1.15 * edge_strength)[None, :, None]
    w_right = (np.clip(xs / 0.28, 0.0, 1.0) ** 1.15 * edge_strength)[None, :, None]

    canvas[:, :strip_w, :] = canvas[:, :strip_w, :] * (1.0 - w_left) + left_strip * w_left
    canvas[:, tw - strip_w:, :] = canvas[:, tw - strip_w:, :] * (1.0 - w_right) + right_strip * w_right
    return Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), mode="RGB")


def find_lights(im: Image.Image, mode: str) -> list[tuple[int, int]]:
    arr = np.asarray(im.convert("RGB"), dtype=np.float32)
    h, w, _ = arr.shape
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    margin = np.zeros((h, w), dtype=bool)
    margin[:, :int(w * 0.27)] = True
    margin[:, int(w * 0.73):] = True

    if mode == "dark":
        warm = (r > 192) & (g > 162) & (b > 95) & ((r - b) > 32) & margin
    else:
        warm = (r > 228) & (g > 200) & (b < 204) & ((r - b) > 42) & margin

    ys, xs = np.where(warm)
    if len(ys) == 0:
        return []
    vals = r[ys, xs] + g[ys, xs] - 0.5 * b[ys, xs]
    pts: list[tuple[int, int]] = []
    for idx in np.argsort(-vals):
        y, x = int(ys[idx]), int(xs[idx])
        if all((x - px) ** 2 + (y - py) ** 2 > 36 ** 2 for px, py in pts):
            pts.append((x, y))
        if len(pts) >= (22 if mode == "dark" else 16):
            break
    return pts


def precompute_glow_stamp(radius: int, color: tuple[int, int, int]) -> np.ndarray:
    yy, xx = np.ogrid[-radius:radius + 1, -radius:radius + 1]
    dist2 = (xx * xx + yy * yy) / float(radius * radius)
    falloff = np.exp(-dist2 * 3.4) * np.clip(1.0 - np.sqrt(dist2), 0.0, 1.0)
    rgb = np.zeros((radius * 2 + 1, radius * 2 + 1, 3), dtype=np.float32)
    rgb[:, :] = color
    return np.dstack([rgb, falloff])


def add_glow_pulse(base_rgb: np.ndarray, stamp: np.ndarray, x: int, y: int, strength: float) -> None:
    h, w, _ = base_rgb.shape
    rad = stamp.shape[0] // 2
    y0, y1 = max(0, y - rad), min(h, y + rad + 1)
    x0, x1 = max(0, x - rad), min(w, x + rad + 1)
    patch = stamp[y0 - (y - rad):y1 - (y - rad), x0 - (x - rad):x1 - (x - rad)]
    a = patch[:, :, 3:4] * strength
    base_rgb[y0:y1, x0:x1] = np.clip(base_rgb[y0:y1, x0:x1] + patch[:, :, :3] * a, 0.0, 255.0)


def draw_star_sparkle(dr: ImageDraw.ImageDraw, cx: float, cy: float, r: float, col: tuple[int, int, int, int]) -> None:
    ir = max(1.0, r * 0.32)
    dr.polygon([
        (cx, cy - r), (cx + ir, cy - ir), (cx + r, cy), (cx + ir, cy + ir),
        (cx, cy + r), (cx - ir, cy + ir), (cx - r, cy), (cx - ir, cy - ir),
    ], fill=col)


def render_wallpaper(out_path: Path, base_img: Image.Image, mode: str, kind: str, style: str, seed: int) -> None:
    w, h = base_img.size
    base_arr_const = np.asarray(base_img.convert("RGB"), dtype=np.float32)
    lights = find_lights(base_img, mode=mode)
    glow_color = (255, 214, 118) if mode == "dark" else (255, 228, 152)
    glow_stamp = precompute_glow_stamp(radius=28 if kind == "home" else 22, color=glow_color)

    rng = random.Random(seed)
    snow_count = 74 if kind == "home" else 46
    snow_scale = 1.0 if kind == "home" else 0.78
    flakes = []
    for _ in range(snow_count):
        depth = rng.choices([0, 1, 2], weights=[0.48, 0.36, 0.16])[0]
        radius = rng.uniform(1.0, 1.8) if depth == 0 else (rng.uniform(1.9, 2.8) if depth == 1 else rng.uniform(2.9, 3.8))
        is_gold = (style == "xmas") and (rng.random() < 0.22)
        if mode == "dark":
            tint = rng.choice([(255, 228, 158), (248, 214, 134)]) if is_gold else rng.choice([(248, 250, 255), (222, 235, 255)])
        else:
            tint = rng.choice([(206, 162, 74), (194, 148, 66)]) if is_gold else rng.choice([(148, 164, 206), (168, 154, 172)])
        flakes.append({
            "x0": rng.uniform(0, w),
            "y0": rng.uniform(0, h),
            "radius": radius,
            "fall_cycles": 1 if depth == 0 else (rng.choice([1, 2]) if depth == 1 else 2),
            "sway_cycles": rng.choice([1, 2]),
            "sway_amp": rng.uniform(5.0, 16.0),
            "phase": rng.uniform(0, 2 * math.pi),
            "alpha": rng.uniform(0.28, 0.80) if mode == "dark" else rng.uniform(0.22, 0.52),
            "is_star": depth > 0 and rng.random() < 0.28,
            "tint": tint,
        })

    light_phases = [(rng.uniform(0, 2 * math.pi), rng.choice([1, 2, 3])) for _ in lights]
    frames: list[Image.Image] = []
    for f in range(N_FRAMES):
        t = f / float(N_FRAMES)
        tau = 2.0 * math.pi * t
        arr = base_arr_const.copy()
        for (lx, ly), (ph, freq) in zip(lights, light_phases):
            wave = 0.5 + 0.5 * math.sin(tau * freq + ph)
            strength = ((0.16 + 0.36 * wave) if mode == "dark" else (0.10 + 0.26 * wave)) * (0.88 if kind == "home" else 0.62)
            add_glow_pulse(arr, glow_stamp, lx, ly, strength=strength)

        frame = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGB").convert("RGBA")
        snow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        sdr = ImageDraw.Draw(snow)
        for fl in flakes:
            y = (fl["y0"] + h * fl["fall_cycles"] * t) % h
            x = (fl["x0"] + math.sin(tau * fl["sway_cycles"] + fl["phase"]) * fl["sway_amp"]) % w
            a_mod = fl["alpha"] * snow_scale * (0.80 + 0.20 * math.sin(tau * 2 + fl["phase"]))
            if kind == "chat":
                a_mod *= (0.45 + 0.55 * abs(x - w * 0.5) / (w * 0.5))
            col = (*fl["tint"], int(round(np.clip(a_mod, 0.0, 1.0) * 255)))
            r = fl["radius"]
            if fl["is_star"]:
                draw_star_sparkle(sdr, x, y, r * 1.45, col)
            else:
                sdr.ellipse((x - r, y - r, x + r, y + r), fill=col)
        frames.append(Image.alpha_composite(frame, snow).convert("RGB"))

    frames[0].save(out_path, format="WEBP", save_all=True, append_images=frames[1:], duration=FRAME_MS, loop=0, quality=80, method=4)
    print(f"Wrote {out_path.name}: {out_path.stat().st_size / (1024*1024):.2f} MiB (lights={len(lights)})")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--style", choices=["xmas", "winter"], default="xmas")
    args = ap.parse_args()

    ASSETS_DIR.mkdir(parents=True, exist_ok=True)
    dark_src = BG_DIR / f"{args.style}_frame_dark.jpg"
    light_src = BG_DIR / f"{args.style}_frame_light.jpg"

    dark_rgb = sample_center_rgb(dark_src)
    light_rgb = sample_center_rgb(light_src)

    home_dark = Image.open(dark_src).convert("RGB").resize((1280, 720), Image.Resampling.LANCZOS)
    home_light = Image.open(light_src).convert("RGB").resize((1280, 720), Image.Resampling.LANCZOS)
    chat_dark = build_chat_base(dark_src, dark_rgb, (1200, 900), "dark")
    chat_light = build_chat_base(light_src, light_rgb, (1200, 900), "light")

    render_wallpaper(ASSETS_DIR / "home-dark.webp", home_dark, "dark", "home", args.style, 501)
    render_wallpaper(ASSETS_DIR / "home-light.webp", home_light, "light", "home", args.style, 602)
    render_wallpaper(ASSETS_DIR / "chat-dark.webp", chat_dark, "dark", "chat", args.style, 703)
    render_wallpaper(ASSETS_DIR / "chat-light.webp", chat_light, "light", "chat", args.style, 804)


if __name__ == "__main__":
    main()
