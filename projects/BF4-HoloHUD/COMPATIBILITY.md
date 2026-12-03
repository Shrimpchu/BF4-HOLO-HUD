# 0.2.13 兼容性核验（2026-11-12）

来源：用户提供的 MDL3-3.0.0-dev.57-preview-Data-Hub-0.6.6.zip。BUILD.json 标记 MDL3 3.0.0-dev.57，原生桥仍为 0.4.5。

当前 Steam appmanifest_553850.acf 的 buildid 为 26568081。Hub 0.6.6 的 hdh_profile 新增 6AF322C1:03382000:6AF2D5E6 → 26568081，与此前核验的本机 PE 身份一致。与 dev.52 / Hub 0.6.5 不同，本包已有对应配置；不修改 Hub 源码、签名或裸内存偏移。实机仍以 D.ready()/D.build() 为准，unsupported 时不继续读取。

GUI API 1 文档的 SHA-256 与 dev.52 一致。0.2.18 使用 dev.57 的 ModOptionsMenu 注册 slider 与 toggle，供 MDL 详情页绘制滑轨、处理鼠标拖动并保存设置。旧版 def.options 数值行使用点击增减。升级后从 ctx.settings 读取旧设置作为初值，新菜单中已有的保存值优先。

数据通过 D.player_ammo、D.player、D.aim、D.backpacks、D.mission、D.build 读取。D.set_rate('backpacks',hz,owner) 接口在 0.6.6 中存在，关闭时以 nil 释放本模组 owner 的请求。原 350 个武器网络类型已在 build 26568081 中核验，详见 NETWORK-PROFILE.json；每次绑定仍验证对象存在、类型、字段、归属和携带状态。

无 Hub 分支仅保留在工作目录历史中，不编译或分发其读取器。热量不再依赖该分支的种子/观测上限。85 项离线测试通过，实机显示、设置保存和性能仍待验证。

## POV 本地兼容版

原包入口把任何带数字 api 的入参视为 Chef 接口；MDL ctx 同样有 api，因此新增 mdl3 上下文识别，避免返回旧式 update/render 表后没有回调。MDL dev.57 只直接调 on_update/on_disable，没有 on_render：POV 在第一个原生更新后接上真实 Lua 游戏全局的 render，关闭时若仍是本模组包装则恢复原函数。若其他模组之后包裹该函数，则保留只透传、不再操作相机的旧包装，并以代次防止重新启用后重复执行。

MDL 可以为不同 addon 提供独立的 stingray 跟踪视图，因此同时发布公共全局 HelldiverPOVHUD 别名；联动测试覆盖 HUD 与 POV 使用不同引擎视图的情况。桥接表不暴露单位、世界或相机句柄。未改动 Hub 或游戏原生偏移。

2026-11-17：0.2.13 调整实弹标红规则，2 发阈值只适用于容量 2–11；容量为 1 时仅 0 发标红。当前弹药池容量随普通武器、副发射器和背包直供快照传递，热量规则不变。

0.2.13：磁轨炮保留网络配置的原始字段与类型，补上安全/不安全枚举 5/6；弹链榴弹类型 6b47e064 在既有对象验证后支持背包直供匹配，不新增原生偏移读取。补充字形使用本机 NotoSansSC-VF.ttf 的 700 字重，既有字形几何逐项比较一致，固定字形绘制预算仍为 689。
