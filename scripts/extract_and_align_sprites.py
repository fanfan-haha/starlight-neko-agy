#!/usr/bin/env python3
"""Extract transparent chroma-keyed sprites & sub-pixel-aligned 4-frame walk cycle.

Run via:
  uv run --no-project --with pillow --with numpy python3 scripts/extract_and_align_sprites.py
"""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image

PROJECT_ROOT = Path(__file__).resolve().parent.parent
RAW_SHEETS = PROJECT_ROOT / "raw_assets" / "sprite_sheets"
PLUGIN_SPRITES = PROJECT_ROOT / "pet" / "sprites"
PLUGIN_ASSETS = PROJECT_ROOT / "assets"


def extract_chroma_sprite(crop: Image.Image) -> Image.Image:
    """Remove solid #00FF00 lime background with edge despill and tight trim."""
    arr = np.asarray(crop.convert("RGB"), dtype=np.float32)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]

    corners = np.concatenate([
        arr[:12, :12].reshape(-1, 3),
        arr[:12, -12:].reshape(-1, 3),
        arr[-12:, :12].reshape(-1, 3),
        arr[-12:, -12:].reshape(-1, 3),
    ], axis=0)
    bg = np.median(corners, axis=0)

    max_rb = np.maximum(r, b)
    green_excess = g - max_rb
    dist_bg = np.linalg.norm(arr - bg, axis=2)

    bg_mask = (green_excess > 72) & (dist_bg < 155)
    soft_zone = (green_excess > 18) & ~bg_mask

    alpha = np.ones_like(g, dtype=np.float32)
    alpha[bg_mask] = 0.0
    if np.any(soft_zone):
        t = np.clip((green_excess[soft_zone] - 18.0) / 54.0, 0.0, 1.0)
        alpha[soft_zone] = 1.0 - t

    out_r, out_g, out_b = r.copy(), g.copy(), b.copy()
    spill = (green_excess > 6) & (alpha > 0)
    if np.any(spill):
        out_g[spill] = np.minimum(out_g[spill], max_rb[spill] + 4.0)
        edge = spill & (alpha < 0.92) & (alpha > 0.05)
        if np.any(edge):
            out_r[edge] = np.clip(out_r[edge] * 0.92, 0, 255)
            out_g[edge] = np.clip(np.minimum(out_g[edge], max_rb[edge]) * 0.92, 0, 255)
            out_b[edge] = np.clip(out_b[edge] * 0.95, 0, 255)

    alpha = np.where(alpha < 0.18, 0.0, alpha)
    alpha = np.where(alpha > 0.88, 1.0, alpha)

    rgba = np.stack([
        np.clip(out_r, 0, 255),
        np.clip(out_g, 0, 255),
        np.clip(out_b, 0, 255),
        np.clip(alpha * 255.0, 0, 255),
    ], axis=2).astype(np.uint8)

    ys, xs = np.where(rgba[:, :, 3] > 0)
    pad = 4
    y0, y1 = max(0, int(ys.min()) - pad), min(rgba.shape[0], int(ys.max()) + pad + 1)
    x0, x1 = max(0, int(xs.min()) - pad), min(rgba.shape[1], int(xs.max()) + pad + 1)
    return Image.fromarray(rgba[y0:y1, x0:x1], mode="RGBA")


def split_cat_and_star(sprite: Image.Image) -> tuple[Image.Image, Image.Image, tuple[int, int], tuple[int, int]]:
    arr = np.asarray(sprite.convert("RGBA"))
    mask = arr[:, :, 3] > 20
    h, w = mask.shape
    visited = np.zeros((h, w), dtype=bool)
    components = []

    for y in range(h):
        for x in range(w):
            if mask[y, x] and not visited[y, x]:
                stack = [(y, x)]
                visited[y, x] = True
                pixels = []
                while stack:
                    cy, cx = stack.pop()
                    pixels.append((cy, cx))
                    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                        ny, nx = cy + dy, cx + dx
                        if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not visited[ny, nx]:
                            visited[ny, nx] = True
                            stack.append((ny, nx))
                if len(pixels) >= 30:
                    components.append(pixels)

    components.sort(key=len, reverse=True)
    cat_px = components[0]
    star_px = components[1] if len(components) > 1 else []

    def build_layer(px_list: list[tuple[int, int]]) -> tuple[Image.Image, tuple[int, int]]:
        if not px_list:
            return Image.new("RGBA", (1, 1), (0, 0, 0, 0)), (0, 0)
        ys = [p[0] for p in px_list]
        xs = [p[1] for p in px_list]
        y0, y1 = min(ys), max(ys) + 1
        x0, x1 = min(xs), max(xs) + 1
        out = np.zeros((y1 - y0, x1 - x0, 4), dtype=np.uint8)
        for py, px in px_list:
            out[py - y0, px - x0] = arr[py, px]
        return Image.fromarray(out, mode="RGBA"), (x0, y0)

    cat_img, cat_off = build_layer(cat_px)
    star_img, star_off = build_layer(star_px)
    return cat_img, star_img, cat_off, star_off


def main() -> None:
    PLUGIN_SPRITES.mkdir(parents=True, exist_ok=True)
    PLUGIN_ASSETS.mkdir(parents=True, exist_ok=True)

    # 1. Extract 4 main poses + floating star companions
    poses_sheet = Image.open(RAW_SHEETS / "gemini_oc_poses_2x2.jpg").convert("RGB")
    sw, sh = poses_sheet.size
    mx, my = sw // 2, sh // 2
    quads = {
        "idle": (0, 0, mx, my),
        "laptop": (mx, 0, sw, my),
        "jump": (0, my, mx, sh),
        "walk": (mx, my, sw, sh),
    }

    manifest: dict[str, dict] = {}
    for key, box in quads.items():
        sp = extract_chroma_sprite(poses_sheet.crop(box))
        cat_i, star_i, c_off, s_off = split_cat_and_star(sp)
        cat_i.save(PLUGIN_SPRITES / f"cat_{key}.png")
        star_i.save(PLUGIN_SPRITES / f"star_{key}.png")
        manifest[key] = {
            "fullSize": [sp.width, sp.height],
            "catSize": [cat_i.width, cat_i.height],
            "catOffset": [c_off[0], c_off[1]],
            "starSize": [star_i.width, star_i.height],
            "starOffset": [s_off[0], s_off[1]],
        }
        print(f"Extracted {key}: cat={cat_i.size}, star={star_i.size}")

    # 2. Extract and head-centroid-align 4-frame walk cycle
    walk_sheet = Image.open(RAW_SHEETS / "gemini_oc_walk_4frame.jpg").convert("RGB")
    wsw, wsh = walk_sheet.size
    wmx, wmy = wsw // 2, wsh // 2
    wboxes = [(0, 0, wmx, wmy), (wmx, 0, wsw, wmy), (0, wmy, wmx, wsh), (wmx, wmy, wsw, wsh)]

    target_char_h = 455
    canvas_w, canvas_h = 400, 466
    target_head_cx = 206

    for idx, box in enumerate(wboxes):
        raw = extract_chroma_sprite(walk_sheet.crop(box))
        arr = np.asarray(raw)
        ys, _ = np.where(arr[:, :, 3] > 32)
        char_h = int(ys.max()) - int(ys.min()) + 1

        scale = target_char_h / float(char_h)
        scaled = raw.resize((int(round(raw.width * scale)), int(round(raw.height * scale))), Image.Resampling.NEAREST)
        s_arr = np.asarray(scaled)
        s_mask = s_arr[:, :, 3] > 32
        sys_y, _ = np.where(s_mask)
        sy_top, sy_bot = int(sys_y.min()), int(sys_y.max())

        head_cut = sy_top + int(0.42 * (sy_bot - sy_top))
        head_mask = s_mask.copy()
        head_mask[head_cut:, :] = False
        _, h_xs = np.where(head_mask)
        head_cx = float(np.mean(h_xs))

        canvas = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
        paste_x = int(round(target_head_cx - head_cx))
        paste_y = (canvas_h - 4) - sy_bot
        canvas.paste(scaled, (paste_x, paste_y), scaled)
        canvas.save(PLUGIN_SPRITES / f"cat_walk_{idx}.png")

        manifest[f"walk_{idx}"] = {
            "fullSize": [canvas_w, canvas_h],
            "catSize": [canvas_w, canvas_h],
            "catOffset": [0, 0],
            "starSize": manifest["walk"]["starSize"],
            "starOffset": manifest["walk"]["starOffset"],
        }
        print(f"Aligned walk_{idx}: paste=({paste_x},{paste_y}), head_cx={head_cx:.1f}")

    (PLUGIN_SPRITES / "manifest.json").write_text(json.dumps(manifest, indent=2))

    # 3. Export square 256x256 plugin logo
    idle_cat = Image.open(PLUGIN_SPRITES / "cat_idle.png").convert("RGBA")
    logo = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    sc = min(204 / idle_cat.width, 204 / idle_cat.height)
    rs = idle_cat.resize((int(idle_cat.width * sc), int(idle_cat.height * sc)), Image.Resampling.NEAREST)
    logo.paste(rs, ((256 - rs.width) // 2, (256 - rs.height) // 2), rs)
    logo.save(PLUGIN_ASSETS / "logo.png")
    print("Updated manifest.json and plugin/assets/logo.png")


if __name__ == "__main__":
    main()
