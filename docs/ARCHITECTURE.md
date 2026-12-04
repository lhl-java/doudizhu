# 《道友请出牌》全平台多人联机架构与良心商业化设计

## 1. 仓库拓扑、Submodule 解耦与 Git LFS 瘦身

| 子模块 | 仓库（归属 `lhl-java`） | 职责边界 | 上游同步 / 包体控制策略 |
|---|---|---|---|
| `art/` | `lhl-java/doudizhu-image` | 道家 Q 版 + 春节招财美术源图、6 张生产图集（`atlas-00..05`，231 帧）、动画/特效清单与 `.generation.json` 来源回执 | Git LFS 瘦身管理二进制大文件；运行时经 `scripts/sync-art.ps1` 与 `scripts/build-cdn-art.ps1` 仅导出生产子集（~69.8 MiB CDN 分包），杜绝小游戏首包超限 |
| `client/` | `lhl-java/doudizhu-client` | Unity 全平台客户端（3 大运行时底座 + `IPlatformService` 适配层 + 主机手柄焦点导航 + 场景内完整挂载 `EventSystem` & `StandaloneInputModule`） | 通过 `scripts/sync-proto.ps1`、`scripts/sync-art.ps1` 与 `scripts/build-clients.ps1` 消费契约并输出 PC / 瘦身 WebGL 小游戏包（~15 MiB） |
| `server-ddz/` | `lhl-java/doudizhu-server` | 完全独立的多人实时斗地主 Go 战斗服（HTTP/CORS + TCP + WSS）、11 场次规则引擎、多轮晋级大奖赛、良心商业化账本与 `internal/platform/` 平台桥接层 | 100% 独立演进，零依赖、零侵入上游 MMO 战斗服与协议号 |
| `server-base/` | `lhl-java/xuanming-server-base` | 纯净跟踪上游 `luyuan-cpp/xuanming-server-mmo`（已配置 `upstream` 远端），提供局外通用账号/登录/社交/支付/防沉迷底座 | **严禁在 `server-base/` 内写入斗地主业务代码**；上游修复 Bug 时通过 `scripts/sync-upstream-base.ps1` 低冲突快进合并 |

## 2. 服务端双解耦架构与跨端通信契约

1. **局外平台服与战斗服彻底隔离**：
   - 生产部署仅启用 `server-base` 的通用局外组件 + 独立 `server-ddz`，**绝不启动**上游 MMO 的 `cpp/nodes/battle` 与 `cpp/nodes/scene`。
   - `server-ddz/internal/platform` 通过轻量接口（`IssueTicket` / `VerifyTicket` HMAC 票据、`LoadBeans`、`CommitSettlement` 幂等键 `ddz:{tableID}:r{roundNo}:p{playerID}`）与平台服解耦对接，本地默认内置 `MemoryBridge` 零依赖即启即测。
2. **HTTP API 跨端硬约束**：
   - 全量 HTTP 端点（含 `/healthz` 与 `/api/ddz/*`）默认经过 `withCORS` 中间件，自动放行 WebGL / 小游戏所需的 `OPTIONS` 预检请求（`204 No Content` + `Access-Control-Allow-Origin/Methods/Headers`）。
   - 所有面向客户端的响应均采用扁平结构体与定型数组字段（如 `tiers`、`tables`、`items`、`tasks`、`milestones`、`claimed_task_ids`、`puzzles`、`tournaments`、`replays`），同时兼容 `Newtonsoft.Json` 与 Unity `JsonUtility`。
3. **实时牌桌协议与全玩法覆盖（2 / 3 / 4 人同桌跨端联机）**：
   - TCP (`:19200`) 与二进制 WebSocket (`:19201/ws` → Nginx 443 WSS) 承载字节级一致的 Muduo Protobuf 帧 `[len:4B BE][nameLen:4B BE][typeName\0][protobuf][adler32:4B BE]`。
   - 已完整落地欢乐斗地主 + JJ 斗地主全系玩法：11 个匹配场次、9 模式好友房（含 2v2 组队看牌接风与四人 108 张两副牌 5~8 炸/四王天王炸）、全模式**掀底牌翻倍**、**JJ 打立出局 + 3 强定局 3 副轮庄决赛**（`/api/ddz/jj-cup/*` 满人即开）、**地主反加倍（`PHASE_REDOUBLING`）+ 分级明牌（×5/×3/×2）+ 按场次封顶保护**、**智能拖选成顺/成连对 + 报单/报双警报 + 0 数值飞行互动表情**、**20 关道门残局塔（免费无限悔牌 `UndoPuzzleMoveReq`）**、步进战绩复盘与实时零泄牌观战。

## 3. 全主流平台 Unity 客户端底座设计

- **统一平台抽象 `IPlatformService`**（`client/Assets/Scripts/Platform/`）：将登录、票据、好友邀请、剪贴板、成就、云存档、自愿激励视频、明码直购与分层商业化策略全部收口到适配层，玩法与牌桌同步代码零平台分支。
- **3 大运行时底座 + 主机预留**：
  1. **PC / 桌面端（`DesktopPlatformService`）**：Steam（含 Steam Deck）/ WeGame / Epic / TapTap PC / itch.io，键鼠 + 手柄双输入，买断 + 内容 DLC 模式（零广告）。
  2. **原生移动端（`MobilePlatformService`）**：TapTap / 好游快爆 / B 站 / 4399 / App Store / Google Play / 华为 / 小米 / OPPO / vivo / 应用宝 / 鸿蒙 HarmonyOS NEXT，触控滑选出牌 + 刘海屏/折叠屏安全区（`DdzSafeAreaFitter`）。
  3. **WebGL / WASM 小游戏与网页端（`WebMiniGamePlatformService` + `DdzWebSocket.jslib` + `DdzPlatformBridge.jslib`）**：自动识别 `wx` / `tt` / `ks` / `qq` / `bl` / `my` / `qg` 及标准 `WebSocket`，全链路 WSS/HTTPS 零裸 TCP，美术走远端 CDN 分包，瘦身首包 ~15 MiB。
  4. **主机平台预留（`ConsoleReservedPlatformService` + `DdzUniversalInputNavigator`）**：预留 Switch / PS5 / Xbox 统一手柄导航焦点与电视过扫描安全区，主场景 `DoudizhuOnlineMain.unity` 强制挂载并校验 `EventSystem` + `StandaloneInputModule`。

## 4. 游戏体验红线与良心商业化硬约束

- **四条不可违背红线**：不逼打卡（签到只累进不清零，离线 20 天再上线进度不回退）、不卖数值（商城与外观数据模型硬约束 `zero_stat_cosmetic == true && combat_bonus == 0`，经 `ValidateFairCatalog` 与单测/HTTP 集成测试强制校验）、不肝不卡体力（无体力锁、单局 3~10 分钟随玩随停）、无痛成长。
- **按端分层良心变现**：
  - **PC / 主机端**：买断本体 + 高性价比内容 DLC（如 `dlc_cny_fortune_pack`），严禁广告。
  - **小游戏 / 移动端**：严禁强制插屏；仅提供纯自愿点击的激励视频奖励 + 一次性低价「永久免广告特权卡」（`perk_ad_free`，买断后直接跳过广告瞬领奖励）。
  - **全平台长期留存**：明码标价 0 数值纯外观（道家 Q 版/春节招财角色皮肤、头像框、聊天气泡、牌桌主题）+ **永不过期游历通行证**（`never_expires: true`）+ **多人房间牌桌主题全桌视觉共享**（`shared_table_theme`）。

## 5. 换机无缝接续清单

1. 克隆全仓及子模块：`git clone --recurse-submodules https://github.com/lhl-java/doudizhu.git`（或执行 `.\scripts\init-workspace.ps1` 跳过上游 23 个 C++ 第三方子模块）。
2. 仓库内全部脚本、配置、代码与 `.generation.json` 均使用仓库相对路径，零本机盘符写死、零明文 API Key。
3. 新机验证一键闭环：`.\scripts\validate-all.ps1`（自动完成 Go 协议/单测/全栈联机测试 + 美术同步 + Unity 批处理编译/场景 `EventSystem`/图集与规则校验）；需要新增美术时配置本机 `%LOCALAPPDATA%\DaoGameImageApi\` 加密 Key 槽位即可直接复用 `gpt-image-2.6-sunburst / max` 出图流水线。
