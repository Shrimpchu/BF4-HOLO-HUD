# Antigravity 接手说明

- 用中文与用户沟通。普通的本地读写、构建、打包及离线测试可以直接进行。**调用任何模组管理器的 CLI 前须先征得用户同意**。当前交付范围是开发资料与本地构建。
- 先读根目录 README 和 docs/FIELD-TESTS.md。用户说“MDL 版本”时在 projects/BF4-HoloHUD 工作。HellForge 有独立的数据来源、构建号、渲染入口和相机伴侣。
- 当前 MDL 路线使用 Data Hub。dev.21 降级实验和历史无 Hub 分支均已结束。以目标工程的 BUILD.json、构建脚本和运行时源码核对版本。
- 修改跟随逻辑时保留用户认可的非瞄准腰侧位置。保留右近左远的轻微透视、竖直侧边和投影粗体字形。相机、武器或世界切换时验证缓存生命周期。
- 修改代码后执行 tools/check.py 和对应构建。若更改 HellForge DLL 或 ABI，执行 --native。报告应分别写明离线验证结果、已知实机表现和待实机确认项。
- 使用 `.venv\Scripts\python.exe` 运行 `tools/check.py` 与 `tools/build_all.py`（避免直接调用系统 `python` 别名）。
- **不要**再更新 `SHA256SUMS.txt` 或重建 `BF4-HUD-Antigravity-*.zip` 交接包；仅构建各子项目发布包（如 `projects/BF4-HoloHUD-<version>-mdl3.6.zip`）。
