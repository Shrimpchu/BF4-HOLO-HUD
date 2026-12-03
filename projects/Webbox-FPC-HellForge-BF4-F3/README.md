# Webbox First Person Camera · BF4 HUD / F3 本地兼容版

基于用户提供的 HellForge 相机包。压缩包文件名标注 2.5.2，内部实际版本为 **Webbox 1.0.347**；本地兼容版标记为 `1.0.347-bf4.1`。

- 用此包替换原相机条目，保留 Bingus Shared Loader，只启用一个相机版本。
- 默认切换键改为 **F3**。已保存的 F6 迁移为 F3；其他自定义键保留。
- 发布实际相机写入状态供 BF4 HUD 选择第一人称布局；HUD 会让停止更新的状态在 0.75 秒后失效。
- 原始 `fpc_names.dll` 字节不变。可查阅 `BUILD.json` 的哈希与 `Source/changes.patch`。
- 目标为 HellForge 游戏构建 25480438。不是正式服相机包，不需要 MDL3／Data Hub。

此修改版仅通过离线编译与结构检查，尚未实机验证。原作者关于原始 1.0.347 的验证记录见 `UPSTREAM-README.txt`，不代表本兼容版已得到同样验证。

源码与差异随包保留，仅用于用户本机适配。上游许可未确认；保留署名不等同于获得公开再分发授权。
