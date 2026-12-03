# BF4 Holo HUD (`BF4-HUD-Antigravity`)

[中文](#中文说明) | [English](#english)

---

## 中文说明

基于 *Helldivers 2*（绝地潜兵 2）的《战地4》（Battlefield 4）风格全息 HUD 模组工程，包含 MDL3 主线版本与 HellForge 测试移植版本，以及配套的第一人称视角伴侣模组。

### 当前版本与特性

- **MDL 主线 (`projects/BF4-HoloHUD`)**：`release1.1`（基于 MDL3 dev.57、GUI API 1、Data Hub 0.6.6）
  - **字体与字形**：采用 **MJNgai PRC W5**（字重 500）预生成三角形网格字形，覆盖模式文本与数字读数（`0`–`9`、`-`）。
  - **状态感知**：支持 Hellpod 空投仓、外骨骼机甲（Exosuit）与固定炮台（Emplacement）期间自动挂起 HUD，退出时触发 CRT 重启扫描动画。
  - **动态跟随开关**：内置 `follow_motion`（「动态跟随角色」）选项，可切换随角色/武器运动的全息视角或静态屏幕锚定模式。
  - **外观与 CRT 调节**：提供九个数值滑块与两个独立 CRT 开关，可调节文字扫描速度与背景横纹数量。
- **HellForge 测试移植 (`projects/BF4-HoloHUD-HellForge`)**：`0.1.0-test6`（HellForge 构建 25480438、SDK 16）
- **第一人称伴侣**：
  - `Helldiver-POV-BF4-F3`（MDL 版，F3 切换）
  - `Webbox-FPC-HellForge-BF4-F3`（HellForge 版，F3 切换）

可先查看 [离线动画预览](docs/BF4-HoloHUD-CRT.gif)。

### 目录与工程入口

| 开发入口（位于 `projects/`） | 依赖与目标 | 对应产物 |
| --- | --- | --- |
| `BF4-HoloHUD` | MDL3 dev.57、GUI API 1、Data Hub 0.6.6 | `BF4-HoloHUD-release1.1-dev57.zip` |
| `BF4-HoloHUD-HellForge` | HellForge 构建 25480438、SDK 16、Bingus Shared Loader | `BF4-HoloHUD-HellForge-0.1.0-test6.zip` |
| `Helldiver-POV-BF4-F3` | 可选 MDL 第一人称伴侣，F3 切换 | `Helldiver-POV-1.1.3-bf4.1-F3.zip` |
| `Webbox-FPC-HellForge-BF4-F3` | 可选 HellForge 第一人称伴侣，F3 切换 | `Webbox-FPC-HellForge-1.0.347-bf4.1-F3.zip` |

### 快速开始（测试与构建）

在仓库根目录打开 PowerShell，使用 Windows x64 Python 3.12：

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe tools/check.py
.\.venv\Scripts\python.exe tools/build_all.py
```

若改动 HellForge 的 C 桥，请在 **x64 Native Tools Command Prompt for VS 2022** 中运行：

```bat
.venv\Scripts\python.exe tools\check.py --native
.venv\Scripts\python.exe tools\build_all.py
```

### 相关文档

- [工程结构、行为约定与单独构建](docs/ENGINEERING.md)
- [当前问题、日志位置与实机验收](docs/FIELD-TESTS.md)
- [验证结果与基线说明](docs/VERIFICATION.md)
- [协作约定](AGENTS.md)

---

## English

A *Battlefield 4*-style holographic HUD mod workspace for *Helldivers 2*, featuring the MDL3 mainline, an experimental HellForge port, and optional first-person companion mods.

### Current Release & Features

- **MDL Mainline (`projects/BF4-HoloHUD`)**: `release1.1` (MDL3 dev.57, GUI API 1, Data Hub 0.6.6)
  - **Typography & Glyphs**: Uses **MJNgai PRC W5** (weight 500) pre-triangulated glyph meshes for both mode labels and numeric readouts (`0`–`9`, `-`).
  - **Avatar State Awareness**: Automatically suspends the HUD while inside a Hellpod, Exosuit, or Emplacement, and plays a CRT reboot scan animation upon exit.
  - **Motion Toggle**: Includes a `follow_motion` («动态跟随角色») option to switch between dynamic character-following perspective and static screen-anchored mode.
  - **CRT & Visual Tuning**: Nine numeric sliders and two independent CRT toggles to customize scanline speed and background stripe density.
- **HellForge Port (`projects/BF4-HoloHUD-HellForge`)**: `0.1.0-test6` (HellForge build 25480438, SDK 16)
- **First-Person Companions**:
  - `Helldiver-POV-BF4-F3` (MDL version, toggle with `F3`)
  - `Webbox-FPC-HellForge-BF4-F3` (HellForge version, toggle with `F3`)

Preview animation: [Offline CRT Preview](docs/BF4-HoloHUD-CRT.gif).

### Project Layout

| Project (`projects/`) | Target & Dependencies | Output Archive |
| --- | --- | --- |
| `BF4-HoloHUD` | MDL3 dev.57, GUI API 1, Data Hub 0.6.6 | `BF4-HoloHUD-release1.1-dev57.zip` |
| `BF4-HoloHUD-HellForge` | HellForge build 25480438, SDK 16, Bingus Shared Loader | `BF4-HoloHUD-HellForge-0.1.0-test6.zip` |
| `Helldiver-POV-BF4-F3` | Optional MDL first-person companion (`F3` toggle) | `Helldiver-POV-1.1.3-bf4.1-F3.zip` |
| `Webbox-FPC-HellForge-BF4-F3` | Optional HellForge first-person companion (`F3` toggle) | `Webbox-FPC-HellForge-1.0.347-bf4.1-F3.zip` |

### Quick Start (Test & Build)

Open PowerShell in the repository root with Windows x64 Python 3.12:

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe tools/check.py
.\.venv\Scripts\python.exe tools/build_all.py
```

If you modify the HellForge C bridge, run from **x64 Native Tools Command Prompt for VS 2022**:

```bat
.venv\Scripts\python.exe tools\check.py --native
.venv\Scripts\python.exe tools\build_all.py
```

### Documentation

- [Engineering & Build Guide](docs/ENGINEERING.md)
- [Field Tests & Logs](docs/FIELD-TESTS.md)
- [Verification & Baselines](docs/VERIFICATION.md)
- [Collaboration Guidelines](AGENTS.md)
