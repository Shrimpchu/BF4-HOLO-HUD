# 交接验证 · 2026-11-30

在 Windows x64、Python 3.12.10（受管运行时）、Lupa 2.8 环境下执行 `tools/check.py` 和 `tools/build_all.py`。

| 实际执行项 | 结果 |
| --- | --- |
| MDL 0.2.20 / HellForge test6 的 HUD 行为测试 | 107 / 97 项均通过 |
| MDL POV 的 Lua 5.1 场景 / MDL 模拟生命周期及 HUD 联动 | 993 项断言、12 项检查通过 |
| 本地打包 | 四份安装 ZIP 均成功生成并通过 ZIP CRC 检查 |

另在 2026-11-28 交接验证过 HellForge 原生桥（25 项 C 测试、LuaJIT FFI 及编译）。0.2.19–0.2.20 的实机表现（离开喷射仓时机、外骨骼／定点武器隐藏与 CRT 重启、模式获取速度、M XiangHe Hei SC Pro Bold 字体显示）仍待实机确认。

另用 dev.57 加载器中的 ModOptionsMenu 实现在离线 Lua 环境验证了模组分组、九个 slider、两个 toggle、步进吸附，以及通过内存模拟存储重新加载已保存的数值和 false。实际菜单的鼠标手感与 F4 实机指针仍待验证。

### 交付来源

下表为原工作区四份安装 ZIP 的 SHA-256。已逐项比对其中的 manifest、运行时补丁三件套和两个 DLL 与交接包内工程副本。构建脚本和测试的路径已整理为可迁移形式，POV 的历史测试输出已隐去本机临时目录。游戏 Lua 源码和原生桥源码保留原样。再次构建时，测试脚本、历史输出、ZIP 时间戳或重编 DLL 均可能影响整个安装 ZIP 的哈希。

| 原安装包 | SHA-256 |
| --- | --- |
| BF4-HoloHUD-0.2.18-dev57.zip | `fb160cd57b7ae3342b92ac07fa6a77be8e0a36b65b77925f766404f49cbccdaf` |
| BF4-HoloHUD-HellForge-0.1.0-test6.zip | `aef176c3d93a7e6d1f31829696d9bd98539903e34f4eaf1dd1c364f76d144152` |
| Helldiver-POV-1.1.3-bf4.1-F3.zip | `436f81f6116a49e463b89150dd9d32dd34c3b7fb7a80a4b0639bd7cf28d4cbdc` |
| Webbox-FPC-HellForge-1.0.347-bf4.1-F3.zip | `96f39a68aad447f862063e8f37c1557508ad9fa1c38529536236d69ca8f4bf20` |

各工程自己的 TEST-RESULTS、PERFORMANCE、COMPATIBILITY 和相机 README 含早期版本记录。以上表格对应本次验证。当前目标版本见根目录 README；实际游戏显示、相机与帧时间的验收步骤见 [FIELD-TESTS.md](FIELD-TESTS.md)。
