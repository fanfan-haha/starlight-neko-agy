<div align="center">

<img src="assets/logo.png" width="120" alt="Starlight Neko">

# Starlight Neko · 星光猫娘主题与对话框桌宠

**专为 Google Antigravity 打造的深/浅双模式动态水彩 `/theme` 主题 + 原生 60 FPS 紫金异色瞳猫娘桌宠（空闲时在输入框上沿来回散步跳跃，发消息干活时自动坐下抱电脑敲字）。**

[English](README.md) · **简体中文**

<br>

<img src="docs/media/showcase.webp" width="840" alt="Starlight Neko 动态演示 — 深浅双模式与输入框猫娘联动">

</div>

---

## 核心特性

- **深色 + 浅色成对动态水彩 `/theme`（`Starlight Neko`）**
  - 内置 **圣诞夜限定版**（`--style xmas`，默认：冷杉松枝、红金彩球、拐杖糖、红丝绒铃铛、底角礼盒）与 **常驻冬日松枝版**（`--style winter`：纯净霜松、冬青与暖灯，节后常驻耐看）两套高清母版，同时覆盖 **Home（新建对话页）** 与 **Chat（对话区）**。
  - 自动定位暖灯做独立呼吸闪烁，搭配整数周期无缝循环的香槟金/霜白飘雪（`48 帧 @ 8 fps`，单文件 `1.1–1.4 MiB`）。
  - 完整适配 UI 令牌与 18 项代码语法高亮，全部通过 **WCAG AA** 对比度校验（正文 `>= 13.8:1`，主按钮 `>= 6.6:1`，注释 `>= 4.5:1`）。
- **真·状态联动原生 macOS 浮窗桌宠（纯 Swift ~235 KB，零 Electron）**
  - **运行中自动抱电脑**：通过官方 `hooks.json`（`PreInvocation` / `PreToolUse` / `PostToolUse`）毫秒级感知对话状态——发出消息瞬间坐下抱起电脑敲字，屏幕带淡蓝呼吸微光并往上飘四色像素星光。
  - **空闲时散步与弹性跳跃**：本轮回复结束（`Stop`）先开心跳起庆祝，随后沿输入框上沿用 **头部质心亚像素对齐的 4 帧真实交替步态** 来回散步（步幅严格锁定地面位移不滑步、两端平滑减速停顿再转身、含 90ms 屈膝预蹲与落地缓冲的三段式跳跃），身后还有彩虹四角星弹簧跟随。
  - **100% 鼠标穿透 & 绝不抢焦点**：基于 AppKit `.nonactivatingPanel`，除猫娘本体外所有透明区域点击与选字直接穿透到底层 Antigravity，点击或拖动猫娘不会打断输入框光标。

---

## 平台兼容性

| 功能模块 | macOS (`arm64` / `x86_64`) | Windows & Linux |
| :--- | :---: | :---: |
| 深/浅双模式 `/theme` 配色与语法高亮 | 支持 | 支持 |
| Home 与 Chat 动态 WebP 壁纸 | 支持 | 支持 |
| 60 FPS 输入框透明浮窗猫娘（`GeminiCatgirlPet.swift`） | 支持（需系统自带 `swiftc` / Xcode CLT） | 不适用（钩子自动安全跳过） |

---

## 安装方法

### 方式一：Git 克隆 + 一键安装脚本（macOS 推荐）

在本机直接调用 `swiftc` 原生编译（避免下载预编译二进制触发 macOS Gatekeeper 隔离弹窗），并安装到 `~/.gemini/config/plugins/starlight-neko-agy`：

```bash
git clone https://github.com/fanfan-haha/starlight-neko-agy.git
cd starlight-neko-agy
chmod +x install.sh && ./install.sh
```

### 方式二：Antigravity 插件 CLI 一行安装

```bash
agy plugin install https://github.com/fanfan-haha/starlight-neko-agy
```

> 在 macOS 上（已安装 Xcode Command Line Tools），首次发送对话消息时生命周期钩子会在后台自动完成一次 `swiftc` 编译并拉起猫娘浮窗。

### 启用 UI 主题

Antigravity 不会自动替用户切换主题，安装后请手动启用一次：

1. 打开 **Settings > Appearance > Preset**（或在 **Customizations / Plugins** 中打开 **Starlight Neko** 卡片点击 **Apply**）。
2. 选择 **`Starlight Neko`** 预设（系统切换深色 `#101622` / 浅色 `#f9f6ef` 时会自动匹配对应版本）。

---

## 桌宠交互与控制

| 操作 | 效果 |
| :--- | :--- |
| **左键按住猫娘拖动** | 脚下浮现冰蓝色虚线「巡逻轨道」，将虚线对齐到你的输入框上边框松手即可；自动记忆相对 Antigravity 窗口的偏移，移动/缩放窗口会同步跟随。 |
| **左键单击猫娘** | 原地开心起跳并迸发星光粒子。 |
| **右键点击猫娘** | 打开控制菜单：切换 **自动联动 / 预览抱电脑干活 / 预览来回走动+跳跃**、开关 **窗口吸附** 与 **切到其他软件自动隐藏**、调整大小（**96 / 122 / 148 pt**）与走动宽度（**280 / 440 / 600 pt**）、重置位置或退出。 |

### 命令行管理（`petctl.sh`）

```bash
~/.gemini/config/plugins/starlight-neko-agy/pet/petctl.sh status
~/.gemini/config/plugins/starlight-neko-agy/pet/petctl.sh restart
~/.gemini/config/plugins/starlight-neko-agy/pet/petctl.sh stop
```

---

## 一键切换节日/常驻壁纸风格（圣诞版 vs. 纯冬日松枝版）

`raw_assets/backgrounds/` 内同时保留了圣诞版与纯冬日松枝版原画，圣诞节过后可随时一行命令切回常驻冬日版：

```bash
# 切换为纯冬日水彩松枝壁纸（无礼盒/拐杖糖，日常耐看）
uv run --no-project --with pillow --with numpy python3 scripts/build_wallpapers.py --style winter
./install.sh

# 切回圣诞夜水彩壁纸
uv run --no-project --with pillow --with numpy python3 scripts/build_wallpapers.py --style xmas
./install.sh
```

---

## 开源协议与声明

- **代码、主题配置与构建脚本**：采用 [MIT License](LICENSE)。
- **内置像素角色精灵与水彩插画素材**：采用 [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/)（非商业性社区二创素材，灵感源自社区 Gemini 猫娘同人形象）。
- 本项目为非官方社区开源插件，与 Google 及 Google DeepMind 无隶属或官方背书关系。
