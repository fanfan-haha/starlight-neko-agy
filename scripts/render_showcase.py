#!/usr/bin/env python3
"""Render high-impact showcase animations for GitHub README (WebP) and X/Twitter (1280x720 MP4)."""
from __future__ import annotations

import json
import math
import random
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

PROJECT_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PROJECT_ROOT / "scripts"))
import build_wallpapers as bw

BG_DIR = PROJECT_ROOT / "raw_assets" / "backgrounds"
SPRITES_DIR = PROJECT_ROOT / "pet" / "sprites"
MEDIA_DIR = PROJECT_ROOT / "docs" / "media"


def load_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/HelveticaNeue.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/Library/Fonts/Arial.ttf",
    ]
    for p in candidates:
        if Path(p).exists():
            try:
                return ImageFont.truetype(p, size=size)
            except Exception:
                pass
    return ImageFont.load_default()


def draw_composer_card(
    canvas: Image.Image,
    mode: str,
    prompt_text: str,
    status_pill: str,
    send_active: bool,
    font_main: ImageFont.ImageFont,
    font_sub: ImageFont.ImageFont,
    font_badge: ImageFont.ImageFont,
) -> tuple[int, int, int]:
    """Draw a clean Antigravity-inspired composer card near bottom; returns (cx, top_y, card_w)."""
    w, h = canvas.size
    card_w, card_h = 740, 134
    x0 = (w - card_w) // 2
    y0 = h - card_h - 46
    x1, y1 = x0 + card_w, y0 + card_h

    overlay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    dr = ImageDraw.Draw(overlay)

    # Soft drop shadow
    shadow_layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sdr = ImageDraw.Draw(shadow_layer)
    sdr.rounded_rectangle(
        (x0 - 4, y0 + 6, x1 + 4, y1 + 10),
        radius=30,
        fill=(4, 6, 14, 120) if mode == "dark" else (90, 96, 125, 46),
    )
    shadow_layer = shadow_layer.filter(ImageFilter.GaussianBlur(radius=12))
    canvas.alpha_composite(shadow_layer)

    if mode == "dark":
        fill_col = (25, 32, 51, 238)
        border_col = (184, 205, 240, 82)
        text_col = (236, 239, 247, 255)
        muted_col = (148, 162, 192, 230)
        btn_col = (144, 184, 242, 255) if send_active else (70, 82, 112, 160)
        btn_fg = (12, 19, 34, 255)
        pill_bg = (144, 184, 242, 38) if send_active else (126, 201, 168, 34)
        pill_fg = (168, 204, 252, 245) if send_active else (136, 216, 180, 245)
    else:
        fill_col = (253, 252, 248, 244)
        border_col = (84, 96, 138, 64)
        text_col = (33, 38, 61, 255)
        muted_col = (108, 116, 142, 230)
        btn_col = (67, 83, 169, 255) if send_active else (188, 194, 214, 180)
        btn_fg = (249, 250, 253, 255)
        pill_bg = (67, 83, 169, 26) if send_active else (46, 109, 85, 24)
        pill_fg = (67, 83, 169, 245) if send_active else (46, 109, 85, 245)

    dr.rounded_rectangle((x0, y0, x1, y1), radius=26, fill=fill_col, outline=border_col, width=2)

    # Top-right live state badge inside composer
    pw = int(dr.textlength(status_pill, font=font_badge)) + 24
    px0 = x1 - pw - 22
    py0 = y0 + 18
    dr.rounded_rectangle((px0, py0, px0 + pw, py0 + 26), radius=13, fill=pill_bg)
    dr.text((px0 + 12, py0 + 5), status_pill, font=font_badge, fill=pill_fg)

    # Prompt text + blinking caret
    dr.text((x0 + 26, y0 + 24), prompt_text, font=font_main, fill=text_col)

    # Bottom toolbar row
    ty = y1 - 40
    dr.text((x0 + 26, ty), "+    Starlight Neko   |   Antigravity /theme + Native 60fps Pet", font=font_sub, fill=muted_col)

    # Send circle button
    bx, by, br = x1 - 38, y1 - 31, 18
    dr.ellipse((bx - br, by - br, bx + br, by + br), fill=btn_col)
    # Crisp right arrow
    dr.line((bx - 7, by, bx + 6, by), fill=btn_fg, width=2)
    dr.line((bx + 1, by - 6, bx + 7, by), fill=btn_fg, width=2)
    dr.line((bx + 1, by + 6, bx + 7, by), fill=btn_fg, width=2)

    canvas.alpha_composite(overlay)
    return w // 2, y0, card_w


def main() -> None:
    MEDIA_DIR.mkdir(parents=True, exist_ok=True)
    W, H = 1280, 720
    FPS = 20
    TOTAL_S = 7.2
    N = int(round(FPS * TOTAL_S))  # 144 frames @ 20 fps

    dark_bg = Image.open(BG_DIR / "xmas_frame_dark.jpg").convert("RGB").resize((W, H), Image.Resampling.LANCZOS)
    light_bg = Image.open(BG_DIR / "xmas_frame_light.jpg").convert("RGB").resize((W, H), Image.Resampling.LANCZOS)
    dark_arr_0 = np.asarray(dark_bg, dtype=np.float32)
    light_arr_0 = np.asarray(light_bg, dtype=np.float32)

    dark_lights = bw.find_lights(dark_bg, "dark")
    light_lights = bw.find_lights(light_bg, "light")
    stamp_dark = bw.precompute_glow_stamp(28, (255, 214, 118))
    stamp_light = bw.precompute_glow_stamp(28, (255, 228, 152))

    manifest = json.loads((SPRITES_DIR / "manifest.json").read_text())
    SPRITE_H = 148
    sprites: dict[str, Image.Image] = {}
    for key in ("idle", "laptop", "jump", "walk_0", "walk_1", "walk_2", "walk_3"):
        im = Image.open(SPRITES_DIR / f"cat_{key}.png").convert("RGBA")
        th = (SPRITE_H - 5) if key == "laptop" else SPRITE_H
        sc = th / float(manifest[key]["fullSize"][1])
        sprites[key] = im.resize((int(round(im.width * sc)), int(round(im.height * sc))), Image.Resampling.NEAREST)

    star_raw = Image.open(SPRITES_DIR / "star_idle.png").convert("RGBA")
    star_sc = SPRITE_H / float(manifest["idle"]["fullSize"][1])
    star_base = star_raw.resize((int(round(star_raw.width * star_sc)), int(round(star_raw.height * star_sc))), Image.Resampling.NEAREST)

    font_main = load_font(22)
    font_sub = load_font(15)
    font_badge = load_font(13)

    rng = random.Random(20261225)
    flakes = []
    for _ in range(72):
        r = rng.uniform(1.2, 3.4)
        is_gold = rng.random() < 0.25
        flakes.append({
            "x0": rng.uniform(0, W),
            "y0": rng.uniform(0, H),
            "r": r,
            "cycles": rng.choice([1, 2]),
            "sway": rng.uniform(6, 16),
            "ph": rng.uniform(0, 2 * math.pi),
            "star": r > 2.3 and rng.random() < 0.35,
            "gold": is_gold,
            "a": rng.uniform(0.32, 0.80),
        })

    d_phases = [(rng.uniform(0, 2 * math.pi), rng.choice([2, 3])) for _ in dark_lights]
    l_phases = [(rng.uniform(0, 2 * math.pi), rng.choice([2, 3])) for _ in light_lights]

    cat_x = -150.0
    star_x, star_y = -215.0, 95.0
    stride_acc = 0.0
    sparkles: list[dict] = []
    spark_cols = [(144, 188, 246), (196, 134, 246), (255, 222, 126), (140, 220, 188)]

    def spawn_burst(bx: float, by: float, n: int = 8) -> None:
        for k in range(n):
            ang = (k / n) * 2 * math.pi + rng.uniform(-0.2, 0.2)
            spd = rng.uniform(35, 78)
            sparkles.append({
                "x": bx, "y": by,
                "vx": math.cos(ang) * spd, "vy": -abs(math.sin(ang) * spd) - 18,
                "r": rng.uniform(4.5, 7.5), "life": 0.0, "max": rng.uniform(0.42, 0.70),
                "c": spark_cols[k % len(spark_cols)],
            })

    all_frames: list[Image.Image] = []
    dt = 1.0 / FPS

    for f in range(N):
        t_sec = f * dt
        t_norm = f / float(N)
        tau = 2.0 * math.pi * t_norm

        mode = "dark" if t_sec < 3.6 else "light"
        arr = (dark_arr_0 if mode == "dark" else light_arr_0).copy()
        lights = dark_lights if mode == "dark" else light_lights
        l_ph = d_phases if mode == "dark" else l_phases
        stamp = stamp_dark if mode == "dark" else stamp_light

        for (lx, ly), (ph, freq) in zip(lights, l_ph):
            wave = 0.5 + 0.5 * math.sin(tau * freq + ph)
            strength = (0.18 + 0.36 * wave) if mode == "dark" else (0.12 + 0.26 * wave)
            bw.add_glow_pulse(arr, stamp, lx, ly, strength)

        canvas = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").convert("RGBA")

        # Drifting snow
        snow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        sdr = ImageDraw.Draw(snow)
        for fl in flakes:
            y = (fl["y0"] + H * fl["cycles"] * t_norm) % H
            x = (fl["x0"] + math.sin(tau * 2 + fl["ph"]) * fl["sway"]) % W
            if mode == "dark":
                rgb = (255, 224, 148) if fl["gold"] else (240, 246, 255)
                al = int(fl["a"] * 225)
            else:
                rgb = (198, 152, 64) if fl["gold"] else (146, 162, 206)
                al = int(fl["a"] * 150)
            if fl["star"]:
                bw.draw_star_sparkle(sdr, x, y, fl["r"] * 1.45, (*rgb, al))
            else:
                sdr.ellipse((x - fl["r"], y - fl["r"], x + fl["r"], y + fl["r"]), fill=(*rgb, al))
        canvas.alpha_composite(snow)

        # Narrative timeline:
        # 0.0 - 1.1s (Dark):  Walk right across composer + type prompt
        # 1.1 - 1.65s (Dark): Joyful hop!
        # 1.65 - 3.6s (Dark): Send message -> Agent Running -> Grabs laptop & emits code stars!
        # 3.6 - 4.3s (Light): Light mode! Agent Done -> Celebratory high jump!
        # 4.3 - 6.3s (Light): Smooth 4-frame walk left across composer!
        # 6.3 - 7.2s (Light): Cute viewer-facing heterochromia pause!
        jump_y = 0.0
        bob_y = 0.0
        facing_right = True
        pose_key = "idle"

        full_prompt = "Build our Holiday release & run tests"
        if t_sec < 1.1:
            typed_n = min(len(full_prompt), int((t_sec / 1.05) * len(full_prompt)))
            prompt = full_prompt[:typed_n] + ("|" if (f // 5) % 2 == 0 else "")
            badge = "IDLE / WALKING"
            running = False
            vx = 95.0
            cat_x += vx * dt
            stride_acc += abs(vx * dt)
            idx = int(stride_acc / 16.0) % 4
            pose_key = f"walk_{idx}"
            bob_y = 2.0 * (0.5 - 0.5 * math.cos((stride_acc / 64.0) * 4 * math.pi))
            facing_right = True
        elif t_sec < 1.65:
            u = (t_sec - 1.1) / 0.55
            prompt = full_prompt + "|"
            badge = "IDLE / JUMP!"
            running = False
            if f == int(1.1 * FPS):
                spawn_burst(cat_x, 22.0, 6)
            pose_key = "jump"
            jump_y = 4.0 * u * (1.0 - u) * 36.0
            cat_x += 65.0 * dt
            facing_right = True
        elif t_sec < 3.6:
            prompt = "Agent running: running test suite & building bundle..."
            badge = "RUNNING / CODING"
            running = True
            if f == int(1.65 * FPS):
                spawn_burst(cat_x, 68.0, 9)
            pose_key = "laptop"
            bob_y = abs(math.sin(t_sec * 11.0)) * 1.4
            if f % 3 == 0:
                sparkles.append({
                    "x": cat_x - 16 + rng.uniform(-22, 14),
                    "y": 62.0,
                    "vx": rng.uniform(-10, 10),
                    "vy": -rng.uniform(34, 54),
                    "r": rng.uniform(4.0, 6.8),
                    "life": 0.0,
                    "max": rng.uniform(0.55, 0.90),
                    "c": rng.choice(spark_cols),
                })
        elif t_sec < 4.3:
            u = (t_sec - 3.6) / 0.70
            prompt = "Done! All 42 tests passed ✨  (Ask anything...)"
            badge = "DONE / CELEBRATE!"
            running = False
            if f == int(3.6 * FPS):
                spawn_burst(cat_x, 64.0, 10)
            pose_key = "jump"
            jump_y = 4.0 * u * (1.0 - u) * 42.0
            cat_x -= 48.0 * dt
            facing_right = False
        elif t_sec < 6.4:
            prompt = "Ask anything, @ to mention, /theme for presets"
            badge = "IDLE / PATROLLING"
            running = False
            # Smoothly brake near end
            rem = 6.4 - t_sec
            vx = -92.0 * min(1.0, rem / 0.35)
            cat_x += vx * dt
            stride_acc += abs(vx * dt)
            idx = int(stride_acc / 16.0) % 4
            pose_key = f"walk_{idx}"
            bob_y = 2.0 * (0.5 - 0.5 * math.cos((stride_acc / 64.0) * 4 * math.pi)) * min(1.0, abs(vx) / 92.0)
            facing_right = False
        else:
            prompt = "Ask anything, @ to mention, /theme for presets" + ("|" if (f // 6) % 2 == 0 else "")
            badge = "IDLE / READY"
            running = False
            pose_key = "idle"
            bob_y = math.sin(t_sec * 4.5) * 1.4

        mid_x, card_top_y, _ = draw_composer_card(
            canvas, mode, prompt, badge, running, font_main, font_sub, font_badge
        )

        # Draw catgirl standing RIGHT ON TOP of the composer card border!
        baseline_y = card_top_y + 3
        screen_cx = int(round(mid_x + cat_x))
        sp_img = sprites[pose_key]
        is_dir = pose_key.startswith("walk") or pose_key == "jump"
        if is_dir and not facing_right:
            sp_img = sp_img.transpose(Image.Transpose.FLIP_LEFT_RIGHT)

        # Contact shadow on top border of composer
        sh_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        sh_dr = ImageDraw.Draw(sh_layer)
        sh_sc = max(0.45, 1.0 - jump_y / 85.0)
        sw = int(38 * sh_sc)
        sh_dr.ellipse((screen_cx - sw, baseline_y - 4, screen_cx + sw, baseline_y + 5), fill=(10, 14, 26, int(72 * sh_sc)))
        canvas.alpha_composite(sh_layer)

        feet_y = int(round(baseline_y - jump_y - bob_y))
        canvas.alpha_composite(sp_img, (screen_cx - sp_img.width // 2, feet_y - sp_img.height))

        # Spring-following rainbow star buddy
        star_side = -1.0 if (pose_key == "laptop" or facing_right) else 1.0
        target_sx = cat_x + star_side * 66.0 + math.cos(t_sec * 2.2) * 4.0
        target_sy = 88.0 + jump_y * 0.55 + math.sin(t_sec * 3.6) * 6.5
        star_x += (target_sx - star_x) * 0.22
        star_y += (target_sy - star_y) * 0.22
        star_rot = star_base.rotate(math.sin(t_sec * 2.8) * 8.0, resample=Image.Resampling.BICUBIC, expand=True)
        canvas.alpha_composite(
            star_rot,
            (int(round(mid_x + star_x - star_rot.width / 2)), int(round(baseline_y - star_y - star_rot.height / 2))),
        )

        # Sparkle particles
        fx = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        fdr = ImageDraw.Draw(fx)
        alive = []
        for sp in sparkles:
            sp["life"] += dt
            if sp["life"] < sp["max"]:
                sp["x"] += sp["vx"] * dt
                sp["y"] += sp["vy"] * dt
                al = int(255 * (1.0 - sp["life"] / sp["max"]))
                bw.draw_star_sparkle(fdr, mid_x + sp["x"], baseline_y - sp["y"], sp["r"], (*sp["c"], al))
                alive.append(sp)
        sparkles = alive
        canvas.alpha_composite(fx)

        all_frames.append(canvas.convert("RGB"))

    # 1. Save 960x540 animated WebP for GitHub README hero banner (fast load, crisp!)
    webp_frames = [im.resize((960, 540), Image.Resampling.LANCZOS) for im in all_frames]
    webp_path = MEDIA_DIR / "showcase.webp"
    webp_frames[0].save(
        webp_path,
        format="WEBP",
        save_all=True,
        append_images=webp_frames[1:],
        duration=int(1000 / FPS),
        loop=0,
        quality=80,
        method=4,
    )
    print(f"Wrote {webp_path}: {webp_path.stat().st_size / (1024*1024):.2f} MiB")

    # 2. Save 1280x720 HD H.264 MP4 for X / Twitter upload (keep out of git if desired, or in scratch/media)
    mp4_path = MEDIA_DIR / "showcase_x_post.mp4"
    with tempfile.TemporaryDirectory() as tmpd:
        for i, im in enumerate(all_frames):
            im.save(Path(tmpd) / f"f_{i:04d}.png")
        subprocess.run([
            "ffmpeg", "-y", "-v", "error",
            "-framerate", str(FPS),
            "-i", f"{tmpd}/f_%04d.png",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-preset", "slow",
            "-movflags", "+faststart",
            str(mp4_path),
        ], check=True)
    print(f"Wrote {mp4_path}: {mp4_path.stat().st_size / (1024*1024):.2f} MiB")


if __name__ == "__main__":
    main()
