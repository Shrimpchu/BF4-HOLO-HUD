# 工程结构与维护

### CRT 开屏与扫描

0.2.18 / test6 的公共选项定义在各工程的 `src/core.lua`。MDL dev.57 的 ModOptionsMenu 将 slider 映射到可拖动的设置行，toggle 使用布尔值；旧 ctx.settings 用于迁移。HellForge 的 F4 面板也复用同一选项表，支持鼠标拖动与方向键。文字扫描与背景横纹各有独立开关。相位按经过时间与速度倍率累积，改速时保持连续。横纹在面板局部坐标上均匀分布。

两端的 `src/render.lua` 使用相同的 `Render.crt`，在得到可绘制的姿态后启动本次生命的时钟。以局部 Y=44 为中心缩放投影，使边框、图标、数字、模式和换弹提示一同展开。启动余辉在 0.96 秒内衰减。灰色底板每隔 4 个参考单位绘制一条静态暗纹。扫描相位独立以 2.25 秒循环，`sliced_ink` 在投影前按局部高度裁切相交的数字笔画和文字网格，窄带内 RGB 分量降至原来的 38%，随后经 72% 恢复原色，沿用原透明度。同步回归测试见两端的 `tests/test_scan_ink.py`。

MDL 用任务 epoch、角色标识和世界辨识生命；HellForge 用会话、角色标识和世界。明确死亡或退出任务会重新准备开屏。扫描和启动共用已有绘制节拍与画布，只增加固定数量的面板三角形。MDL 的 `tools/preview_crt.py` 可用 Pillow 和 Lupa 从真实绘制调用生成预览。

### MDL 主线的数据流

1. `BF4-HoloHUD/src/main.lua` 负责 MDL 生命周期、设置注册、Data Hub 取样与绘制调度。默认数据更新 10 Hz、HUD 30 Hz。玩家坐标使用绘制时 Hub 的缓存姿态，避免把腰侧锚点限制在弹药快照的刷新频率。
2. `src/core.lua` 整理生命、针数、弹量、热量与警戒状态。`src/weapon_data.lua` 保存目标构建的武器类型与字段。`src/modes.lua` 根据持有者、类型、字段与候选唯一性补充模式和子弹药池（0.2.19 起仅无 `carry` 的通用槽位受同弹量排他限制，切枪重置退避，单次分类预算 1024）。游戏更新时先核对 DEPENDENCIES.json 与 NETWORK-PROFILE.json。
3. `src/motion.lua` 处理角色投影、跟随与稳定性，并通过 `AvatarState` 读取本地 `avatar_helldiver` 单位动画状态（layer 9/14）识别绝地喷射仓、外骨骼与定点武器；处于这些状态时暂停绘制并清零 `tube.avatar`（保留后台模式绑定），退出时重播 CRT 开屏。`src/render.lua` 和 `src/mode_glyphs.lua` 绘制框线、图标和文字。第一人称伴侣通过 `HelldiverPOVHUD` 提供实际相机状态；心跳失效后让 HUD 恢复正常选位。
4. 默认坐标向右、向下为正。第三人称非瞄准锚定角色根节点上方 0.8，腰侧偏移 (+180, −110)。瞄准锚定准星右下 (+110, +55)，第一人称锚定画面中心加瞄准偏移。设置提供大小、两组 X/Y 偏移、HUD 更新率和数据更新率。

### HellForge 移植

`native/bf4hud_bridge.c` 提供只读 SDK 快照，`src/hf_bridge.lua` 对接 LuaJIT FFI，`hf_data.lua` 和 `modes.lua` 处理武器状态。`hf_scene.lua` 选相机与投影，`hf_canvas.lua` 提交 GUI，`hf_settings.lua` 和 `hf_panel.lua` 处理设置与 F4。三角形屏幕坐标使用 `Vector3(x, 0, y)`。清单声明 `gameplay: false`、`coop: per-player`。两条 HUD 分支各自持有几何与模式代码，移植修复应单独运行目标分支测试。

### 行为验收基线

| 场景 | 预期显示 |
| --- | --- |
| 生命、治疗针 | 生命低于 50 标红，旁边显示剩余针数 |
| 普通弹匣 | 备弹 = 当前弹匣容量 × 剩余弹匣数。低于 33% 时，弹量与 R 提示淡入淡出 |
| 低弹量 | 剩余 ≤10% 标红。容量 2–11 时，余弹 ≤2 也标红。容量 1 时只在 0 发标红 |
| 背包供弹 | 直供武器显示在当前弹量栏；为武器装填的背包显示在备弹栏 |
| 热量 | 包括钗、匕首等可换散热器武器。达到 66% 开始闪烁，达到 90% 标红，隐藏 R 提示 |
| 射击模式 | 固定模式也显示。射击模式和第二设置每 3 秒交替，两侧各 0.25 秒淡入淡出。只有可编程弹药时，仅显示弹药模式。模式文字两边留空并加方括号 |
| 双弹药池 | 显示当前子武器的弹量、容量与模式，切回后使用对应弹药池 |

### 分别构建

以下命令均在交接包根目录执行，使用已装好依赖的 Python。

```powershell
python projects/BF4-HoloHUD/tools/build.py --sdk sdk/mdl3-dev57
python projects/BF4-HoloHUD-HellForge/tools/build.py
python projects/Helldiver-POV-BF4-F3/Source/tools/build.py projects/Helldiver-POV-BF4-F3
python projects/Webbox-FPC-HellForge-BF4-F3/tools/build.py
```

`sdk/mdl3-dev57` 摘自主线目标版本包的 **For Modder**，含 GUI 归档工具、中文版接口文档和字段参考。字段参考文件名带 v0_6_0，运行时契约仍应与 Hub 0.6.6 对照。`sdk/hellforge-16` 含 SDK 头文件与 LICENSE-SDK。游戏运行时、加载器和 MSVC 由目标环境提供。

两份 HUD 的 tests 目录保留 Python/Lua 场景和 HellForge 的原生 C fixture。相机的 Lua 场景在 Helldiver-POV-BF4-F3/Source/test。可选几何预览工具 preview.py 需要 Pillow；重新生成字形需要目标粗体字体、fontTools 和 Shapely 2.1+（0.2.20 起使用 M XiangHe Hei SC Pro Bold，扫描模式固定三角形槽位上限为 1500）。普通构建直接使用已生成的网格。benchmark.py 需要显式传入用于对比的旧源码目录，统计值属于模拟环境。

两个 HUD 工程保留 NarrowHUD 及 Noto Sans SC 的许可文本。相机工程保留作者说明、原始改动补丁和已有来源资料；Webbox 包的 2.5.2 是下载包标签，内部版本见 UPSTREAM.json。相机上游的公开再分发授权尚未核实，本包按本地开发交接整理。
