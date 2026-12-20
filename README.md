<div align="center">

<img src="assets/logo.png" width="120" alt="Starlight Neko">

# Starlight Neko · Antigravity Theme & Composer Pet

**Paired Dark & Light animated watercolor `/theme` presets + a 60 FPS native macOS heterochromia catgirl pet that walks along your composer box and grabs her laptop whenever your agent runs.**

**English** · [简体中文](README.zh-CN.md)

<br>

<img src="docs/media/showcase.webp" width="840" alt="Starlight Neko Showcase — Dark & Light themes with live composer pet">

</div>

---

## Highlights

- **Paired Dark & Light `/theme` Presets (`Starlight Neko`)**
  - Handcrafted watercolor **Christmas Eve** (`--style xmas`, default) and **Evergreen Winter** (`--style winter`) editions for both **Home** and **Chat** surfaces.
  - Independently breathing warm fairy-light bokeh and mathematically seamless drifting champagne-gold & frost snowflakes (`48 frames @ 8 fps`, `< 1.5 MiB` per animated WebP).
  - Full 18-token Prism syntax palette and UI surface tokens tuned to pass **WCAG AA** contrast (`>= 13.8:1` body copy, `>= 6.6:1` primary controls, `>= 4.5:1` comments).
- **Live State-Reactive Composer Pet (macOS Native Swift, ~235 KB, Zero Electron)**
  - **Working State**: Hooked directly into Antigravity's lifecycle (`PreInvocation`, `PreToolUse`, `PostToolUse`). The moment you send a prompt, she sits down with her laptop, glowing softly while emitting tiny colorful pixel stars.
  - **Idle State**: As soon as a turn finishes (`Stop`), she pops a celebratory jump, then strolls smoothly back and forth along the top edge of your composer box with a **centroid-aligned 4-frame walk cycle**, stride-locked foot placement (zero foot-sliding), ease-in/out braking before turns, 3-stage elastic jumps, and a spring-trailing rainbow star buddy.
  - **Zero Focus Steal & 100% Click-Through**: Built on a non-activating AppKit `NSPanel`. Every transparent pixel passes clicks and text selection straight through to Antigravity underneath, and clicking or dragging her never steals focus from your input cursor.

---

## Compatibility

| Feature | macOS (`arm64` / `x86_64`) | Windows & Linux |
| :--- | :---: | :---: |
| Paired Dark & Light `/theme` palettes + syntax highlighting | Yes | Yes |
| Animated Home & Chat WebP wallpapers | Yes | Yes |
| 60 FPS floating composer pet (`GeminiCatgirlPet.swift`) | Yes (requires `swiftc` / Xcode CLT) | No (hooks safely no-op) |

---

## Installation

### Option A — Quick Install via Git + Installer (Recommended on macOS)

Compiles the native `arm64`/`x86_64` Swift binary locally (avoiding macOS Gatekeeper quarantine prompts) and registers the plugin under `~/.gemini/config/plugins/starlight-neko-agy`:

```bash
git clone https://github.com/fanfan-haha/starlight-neko-agy.git
cd starlight-neko-agy
chmod +x install.sh && ./install.sh
```

### Option B — Antigravity Plugin CLI

```bash
agy plugin install https://github.com/fanfan-haha/starlight-neko-agy
```

> On macOS, if `swiftc` (Xcode Command Line Tools) is installed, the lifecycle hook automatically compiles and launches the native floating pet in the background on your first message.

### Activating the UI Theme

Antigravity never switches your active theme automatically. After installing:

1. Open **Settings > Appearance > Preset** (or the **Starlight Neko** card under **Customizations / Plugins** and click **Apply**).
2. Select **`Starlight Neko`** — it automatically switches between the Dark (`#101622`) and Light (`#f9f6ef`) presets to match your appearance mode.

---

## Interacting with the Composer Pet

| Action | Behavior |
| :--- | :--- |
| **Left-drag on catgirl** | Moves her patrol runway; displays a dashed ice-blue alignment rail under her boots so you can park her directly on the top border of your composer box. Position is saved relative to the Antigravity window and follows window moves/resizes. |
| **Single left-click** | Triggers a joyful boop jump with a starlight burst. |
| **Right-click menu** | Switch between **Auto Sync** / **Preview Working** / **Preview Walking & Jumping**, toggle **Follow Antigravity Window** or **Auto-Hide When Inactive**, resize (**96 / 122 / 148 pt**), adjust patrol width (**280 / 440 / 600 pt**), reset position, or quit. |

### CLI Control (`petctl.sh`)

```bash
~/.gemini/config/plugins/starlight-neko-agy/pet/petctl.sh status
~/.gemini/config/plugins/starlight-neko-agy/pet/petctl.sh restart
~/.gemini/config/plugins/starlight-neko-agy/pet/petctl.sh stop
```

---

## Switching Seasonal Wallpaper Styles (Christmas vs. Evergreen Winter)

Both **Christmas Eve** (baubles, candy canes, velvet jingle bells, gifts) and **Evergreen Winter** (clean frosted pine boughs, holly berries, fairy lights — ideal year-round after the holidays) high-res watercolor masters are bundled in `raw_assets/backgrounds/`:

```bash
# Render Evergreen Winter wallpapers (no holiday gifts/candy canes)
uv run --no-project --with pillow --with numpy python3 scripts/build_wallpapers.py --style winter
./install.sh

# Switch back to Christmas Eve wallpapers
uv run --no-project --with pillow --with numpy python3 scripts/build_wallpapers.py --style xmas
./install.sh
```

---

## Repository Layout

```text
starlight-neko-agy/
├── plugin.json                        # Antigravity plugin manifest
├── hooks.json                         # Real-time agent run-state lifecycle hooks
├── install.sh                         # One-step macOS builder & global plugin installer
├── themes/
│   ├── winter-starlight-dark.json     # Dark preset (#101622 midnight navy + #90b8f2 starlight blue)
│   └── winter-starlight-light.json    # Light preset (#f9f6ef warm ivory + #4353a9 starry indigo)
├── assets/                            # Animated Home & Chat WebP wallpapers + plugin icon
├── pet/
│   ├── GeminiCatgirlPet.swift         # 60 FPS native macOS AppKit transparent runway & physics engine
│   ├── hook_event.sh                  # ~3ms POSIX hook state writer & first-run background compiler
│   ├── petctl.sh                      # Process lifecycle helper
│   └── sprites/                       # Despilled, head-centroid-aligned pixel-art sprites & manifest
├── raw_assets/                        # High-res watercolor masters & 2x2 chroma-key sprite sheets
└── scripts/                           # Reproducible sprite extraction, alignment, and WebP compositors
```

---

## License & Credits

- **Source Code, Theme Schemas & Build Scripts**: [MIT License](LICENSE).
- **Bundled Pixel-Art & Watercolor Assets**: Licensed under [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/) (non-commercial fan-made companion artwork inspired by the community Gemini catgirl mascot).
- Unofficial community plugin; not affiliated with or endorsed by Google or Google DeepMind.
