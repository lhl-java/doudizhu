# 道友请出牌 (`lhl-java/doudizhu`) · 全 5 端多人联机斗地主总控仓库

本仓库是 **《道友请出牌》**（PC + Android + iOS + WebGL + 微信小游戏）的总控父仓，通过 4 个独立 Git Submodule 彻底解耦 **美术源库、Unity 6 全 5 端客户端、独立 Go 联机斗地主服务端、纯净上游平台底座**。

## 仓库拓扑（全部公开，归属 `lhl-java` 账号）

```text
doudizhu/                          # 父仓库 -> https://github.com/lhl-java/doudizhu.git
├── art/                           # submodule -> ../doudizhu-image.git（Git LFS 瘦身管理，含 6 张生产图集 atlas-00..05、231 帧与 .generation.json 来源回执）
├── client/                        # submodule -> ../doudizhu-client.git（Unity 跨全平台客户端：PC/Android/iOS/WebGL/微信等 12 个小游戏渠道）
├── server-ddz/                    # submodule -> ../doudizhu-server.git（完全独立的 Go 多人联机斗地主服务端：HTTP匹配/好友房 + TCP + WSS）
├── server-base/                   # submodule -> ../xuanming-server-base.git（纯净跟踪 luyuan-cpp/xuanming-server-mmo，零斗地主业务侵入）
├── deploy/
│   ├── docker-compose.doudizhu.yml # 一键拉起 ddz-battle + ws-edge Nginx
│   └── nginx-ws-edge.conf         # 443 WSS 终结与限速（适配微信小游戏 / WebGL 合法域名要求）
├── docs/
│   └── ARCHITECTURE.md            # 全 5 端联机架构与上游 Bug 修复零冲突同步规范
└── scripts/
    ├── init-workspace.ps1         # 新机快速初始化（支持跳过 23 个 C++ third_party 子模块）
    ├── sync-proto.ps1             # 同步 server-ddz/proto/doudizhu -> Go & Unity C#
    ├── sync-art.ps1               # 从 art/assets/game 按 loading-plan.json 精选导出生产纹理到客户端
    ├── start-ddz-server.ps1       # 一键启动独立多人斗地主战斗服
    ├── validate-all.ps1           # 一键全量校验（协议同步 + 美术同步 + Go 测试 + Unity 6 编译与场景校验）
    ├── sync-upstream-base.ps1     # 从上游 luyuan-cpp/xuanming-server-mmo 零冲突合并严重 Bug 修复
    └── push-all.ps1               # 远端建仓并授权后，按顺序推送全部子仓与父仓
```

## 核心架构优势

1. **完全独立的联机斗地主战斗服（`server-ddz`）**：
   - 不依赖 `server-base`（`xuanming-server-mmo`）的 `cpp/nodes/battle`、`cpp/nodes/scene` 或 23 个 C++ 第三方子模块。
   - 同时暴露 HTTP 匹配/好友房 API (`:18082`)、原生 TCP (`:19200`)、二进制 WebSocket (`:19201/ws`)，支持 **PC / Android / iOS / WebGL / 微信小游戏 3 人跨端同桌联机**、完整权威牌型判定、叫分/加倍/炸弹/王炸/春天/反春结算、托管与断线重连恢复私密手牌。
   - 通过 `internal/platform.Bridge`（生产传 `-platform-url` 与 `-ticket-secret` 对接 `server-base` 账号与欢乐豆账本，本地默认 `MemoryBridge`）彻底解耦。
2. **上游 Bug 修复 0 冲突（`server-base`）**：
   - `server-base/` 保持与 `luyuan-cpp/xuanming-server-mmo` 零业务分叉；上游修复安全/断线/WebSocket/持久化等严重 Bug 时，运行 `.\scripts\sync-upstream-base.ps1` 即可直接合入。
3. **小游戏友好的美术导出与跨端网络（`client` + `art`）**：
   - `art/` 完整保留 `doudizhu-image`（584 MB 源仓），客户端绝不直接引用源仓；通过 `.\scripts\sync-art.ps1` 仅导出运行必需图集、34 张独立高清图与 JSON 清单，微信小游戏发布时可上传 CDN 远程分包加载。

## 欢乐斗地主全玩法接入清单（服务端权威 + Unity 客户端全接线）

| 场次 / 入口 | 协议枚举 (`RoomMode`) | 核心规则与特色 |
| :--- | :--- | :--- |
| **Tier 1 / 2 · 经典新手 / 进阶场** | `ROOM_MODE_CLASSIC` | 3 人 54 张标准叫分（不叫 / 1 / 2 / 3 分）、**掀底牌翻倍**（双王/豹子/同花顺×4 · 同花/顺子×3 · 单王×2）、加倍 / 超级加倍、明牌 ×2、聚宝盆彩金 |
| **Tier 3 · 紫霄排位场** | `ROOM_MODE_RANKED` | 道境段位（炼气 → 大乘仙尊 8 阶）与连胜排行实时持久化 |
| **Tier 4 · 天劫不洗牌** | `ROOM_MODE_NO_SHUFFLE` | 聚簇发牌引擎（高频顺子/连对/炸弹对轰）+ 掀底牌翻倍 + 炸弹/春天翻倍 |
| **Tier 5 · 仙符单癞子** | `ROOM_MODE_LAIZI` | 确认地主后随机翻出 1 张癞子（3–2 百搭，大小王不可替代），完整炸弹阶梯：`软炸(×2) < 硬炸(×2) < 纯癞子炸(×4) < 王炸` |
| **Tier 6 · 天地双癞子** | `ROOM_MODE_TIANDI_LAIZI` | 发牌翻天癞、定地主翻不重复地癞（最多 8 张百搭），手牌金色「癞」角标与全癞子智能提示 |
| **Tier 7 · 欢乐抢地主** | `ROOM_MODE_GRAB_LANDLORD` | 「叫地主 → 抢地主(×2) → 原叫主终局反抢」经典腾讯欢乐抢主流程 + 掀底牌翻倍 |
| **Tier 8 · 二人极速让牌** | `ROOM_MODE_TWO_PLAYER` | 2 座极速对决、去 3/4 共 **46 张牌**、每抢一次地主让牌 +1（最多让 4 张）且倍率 ×2，农民剩牌 `<= 让牌数` 即直接判胜 |
| **Tier 9 · 疯狂换三张** | `ROOM_MODE_SWAP_THREE` | 发牌后进入 `PHASE_SWAP_THREE` 同步选 3 张手牌顺时针互换，超时/补位自动择弱换牌 |
| **Tier 10 · 2v2 组队开黑** | `ROOM_MODE_TEAM_2V2` | 4 座组队（青龙队 0+2 vs 朱雀队 1+3）、54 张 27 vs 27 免叫地主直入加倍、**自动私密队友看牌**、**队友接风（`is_jiefeng`）**、双游完胜 ×2 零和结算 |
| **Tier 11 · 四人两副牌（108 张）** | `ROOM_MODE_FOUR_PLAYER` | 4 座 1 地主 vs 3 农民、108 张两副牌（每人 25 张 + 8 张底牌，地主 33 张双行手牌展示）、**4~8 炸梯级压制 & 四王天王炸(×4)**、8 张底牌奇缘翻倍、`±3x / ∓1x` 零和结算 |
| **仙门大奖赛 & 五关翻倍闯关赛** | `ROOM_MODE_TOURNAMENT` | 3 轮淘汰晋级制（初赛 1× → 复赛 2× → 决赛 4×）+ 5 关翻倍闯关（1×→2×→4×→8×→16×）；每晋级一轮**底分/欢乐豆/仙门奖券/大师分**同步翻倍，支持「晋级续战」或「见好就收落袋」，奖券可免费兑换商城纯外观 |
| **JJ 斗地主 · 打立出局 + 定局3副决赛** | `/api/ddz/jj-cup/state` `/join` `/next` | 满人即开（6人/9人 0 等待不逼打卡）；初赛**打立出局**（底分递增 + 动态淘汰线）→ 3 强**定局 3 副轮庄决赛**，按名次颁发大师分 + 仙门奖券 + 冠军荣耀榜 |
| **高端局心理博弈 & 极致牌桌手感** | `PHASE_REDOUBLING` / `OpenHandReq` / `ChatReq` | 农民加倍后地主可免费**回敬反加倍 ×2**；分级明牌（等待「明牌开始 ×5」/ 叫分「明牌抢攻 ×3」/ 常规 ×2）；按场次防破产封顶（新手 64× ~ 高阶 2048×）；**智能拖选成顺/成连对** + **报单/报双高燃警钟** + **0 数值飞行互动表情** |
| **多模式好友房** | `/api/ddz/friend/create` | 6 位房号建房，支持大厅一键切换以上 9 种玩法开黑（含 2v2 组队与四人两副牌） |
| **20 关道门残局塔 & 步进复盘 & 观战** | `ROOM_MODE_PUZZLE` / `UndoPuzzleMoveReq` | 20 关阶梯残局塔（初窥/精妙/宗师/仙尊 4 阶，**免费无限次「悔牌一步」** + 重开本关 + 首通发豆）+ 逐手步进战绩复盘 + 实时零泄牌在线观战 |
| **永不过期游历通行证 & 良心直购** | `/api/ddz/journey` `/api/ddz/rewarded-bonus` `/api/ddz/monetization/unlock` | 永不赛季清零逼肝、0 数值纯外观直购、PC/主机 DLC、小游戏纯自愿激励视频 + 永久免广告特权卡、多人房间牌桌主题全桌视觉共享（`shared_table_theme`） |

## 常用命令

```powershell
# 1. 同步斗地主 Protobuf 契约到 Go 服务端与 Unity C# 客户端
.\scripts\sync-proto.ps1

# 2. 精选导出生产美术到 client/Assets/StreamingAssets/DdzArt/
.\scripts\sync-art.ps1

# 3. 启动独立多人联机斗地主战斗服（默认 HTTP :18082 / TCP :19200 / WS :19201/ws）
.\scripts\start-ddz-server.ps1

# 4. 一键全量校验（Go 单测/跨端联机集成测试 + Unity 6 编译/场景/美术资源绑定）
.\scripts\validate-all.ps1

# 5. 预览并零冲突同步上游 xuanming-server-mmo 的严重 Bug 修复
.\scripts\sync-upstream-base.ps1 -PreviewOnly

# 6. 在 lhl-java 账号建好远端仓并登录后，一键按顺序推送全部仓库
.\scripts\push-all.ps1
```

<!-- multiplatform-targets:start -->
## 全主流热门平台支持目标与 Unity 跨端规范

客户端统一采用 **Unity** 开发，按 **3 大运行时底座 + 1 层 `IPlatformService` 平台适配接口** 解耦设计，一套核心代码覆盖国内外主流热门平台：

1. **PC / 桌面端底座（Windows / macOS）**
   - 目标平台：**Steam（含 Steam Deck）**、**WeGame**、**Epic Games Store**、**TapTap PC**、**itch.io**。
   - 适配要点：原生键鼠 + 手柄双输入，预留 Steamworks 适配（票据登录、好友联机邀请、成就、云存档）及 16:9 / 16:10 宽屏安全区。
2. **原生移动端底座（Android / iOS / 鸿蒙）**
   - 目标平台：**TapTap**、**好游快爆**、**B 站游戏中心**、**4399**、**App Store（国区/海外）**、**Google Play**、国内主流安卓商店（华为/小米/OPPO/vivo/应用宝），以及 **鸿蒙原生（HarmonyOS NEXT）**。
   - 适配要点：触控虚拟摇杆与按钮手势、刘海屏/折叠屏安全区适配、ASTC 贴图压缩与分包热更。
3. **WebGL / WASM 小游戏与网页底座**
   - 国内小游戏：**微信小游戏（`wx.*`）**、**抖音小游戏（`tt.*`）**、**快手小游戏**、**QQ 小游戏**、**B 站小游戏**、**支付宝小游戏**、**手机厂商快游戏（华为/OPPO/vivo/小米）**。
   - 海外网页与社交小游戏：**Discord Activities**、**YouTube Playables**、**Poki**、**CrazyGames**、**Telegram Mini Apps**。
   - 适配要点：严禁使用裸 TCP Socket，统一走 **WSS / HTTPS**；JS 桥接层自动识别 `wx.connectSocket` / `tt.connectSocket` / `ks` / 标准 `WebSocket`；运行时美术与源图严格分离，走 Addressables / CDN 远端分包加载，严控首包体积与 WASM 内存上限。
4. **主机平台预留（后期移植）**
   - 目标平台：**Nintendo Switch（含 Switch 2）**、**PlayStation 5**、**Xbox Series X|S**。
   - 适配要点：首版即做好统一手柄映射与 UI 焦点导航抽象，避免强绑定纯鼠标操作。
5. **统一解耦红线**
   - 登录、账号票据、好友邀请、支付、广告、云存档与上报统一收口至 `IPlatformService` 适配层，核心玩法与联机同步逻辑零平台耦合。
<!-- multiplatform-targets:end -->

<!-- fair-monetization-design:start -->
## 游戏体验红线与良心商业化方案（不肝、不氪、不像上班、随时玩）

### 1. 玩家体验四条硬红线
- **不像上班（绝不逼打卡）**：不做定点领体力、不做强制每日一条龙、不做错过就血亏的限时日常、不做滚服与战力排行榜逼氪。
- **不氪（零 Pay-to-Win）**：绝不卖数值、不做概率抽卡赌数值、不做付费专属数值碾压；免费/买断玩家靠正常游玩即可体验全部核心玩法与流派毕业。
- **不肝（随时玩、随时停）**：单局节奏紧凑可控（3~12 分钟一局或随进随退）、无体力卡死限制；支持单人秒开与多人随时开黑，长时间不上线再回来也不掉队、零焦虑。
- **无痛成长**：局外养成随正常游玩自然积累，不设恶意卡点逼肝。

### 2. 按端分层的良心变现体系
- **PC / 主机端（Steam / WeGame / Epic / TapTap PC / Switch）**：低价买断制本体 + 高性价比内容扩展 DLC（新秘境、新角色合集、春节/国风主题扩展包）。
- **小游戏与网页端（微信 / 抖音 / 快手 / QQ / Poki / YouTube Playables 等）**：严禁强制插屏与误触诱导广告；仅提供**纯自愿点击的激励视频广告**（锦上添花奖励）＋**一次性低价「永久免广告特权卡」**（买断后直接跳过所有广告领奖励）。
- **全平台长期营收（明码标价纯外观直购）**：0 数值加成、拒绝概率抽卡，提供角色道家 Q 版/春节招财限定皮肤、技能/法阵/弹幕特效皮肤、入场战旗、结算 MVP 动作、头像框、称号、聊天气泡与联机快捷表情包（支持组合包折扣）。
- **「永不过期」轻量主题战令 / 游历通行证**：购买后**永久有效、绝不赛季清零逼肝**，随时上线打几把即可逐步领满外观与装饰奖励。
- **多人联机社交裂变**：联机房内一人拥有春节招财道场主题/队伍共鸣特效皮肤即可全队共享视觉氛围，并支持好友开黑拼团或外观赠礼，不破坏战力公平。
<!-- fair-monetization-design:end -->

<!-- fullstack-dev-workflow:start -->
## 全栈工程架构、AI 作图与换机无缝接续规范

1. **仓库与 Submodule + LFS 瘦身**：主控仓统一纳管美术、Unity 客户端、平台服、独立战斗服子模块；拆分大二进制与文本代码并控制 LFS 与小游戏首包体积。
2. **服务端解耦架构**：局外平台服基于 `luyuan-cpp/xuanming-server-mmo` 保留上游同步链路（业务增量隔离在独立目录，低冲突跟进上游 Bug 修复）；多人联机战斗使用**独立新建的本游戏专属战斗服**（不依赖原 MMO 回合制战斗服），通过轻量建房/票据/结算接口解耦对接。
3. **玩法核验与克制扩展**：所有核心玩法、UI 接线、服务端与客户端须通过实际编译与联调验证；仅扩展真正提升耐玩度与联机乐趣的内容，绝不硬扩展无玩点系统。
4. **Gemini 与作图分工（首选 Image 2.6 API → 失效转 Codex）**：
   - 架构、协议、服务端/客户端代码、UI 接线、编译与测试全部由 **Gemini** 负责。
   - 新增/修补 UI 与美术优先调用本机 DPAPI 多 Key 轮换脚本 `%LOCALAPPDATA%\DaoGameImageApi\Invoke-ImageApi.ps1`，锁定 **`gpt-image-2.6-sunburst` + `max` 最高画质**，实际传入道家 Q 版标准参照原图并自然融入春节元素；**每次作图必须汇报是否使用 OpenAI API Key 生成（槽位/掩码）、实际模型画质、参考图与 `.generation.json` 回执路径**；严禁将明文 Key 写入 Git。
   - 仅当全部已配置 API Key 不可用（返回 `fallback: "CODEX"`）时改交 **Codex**（Codex 只作图与切图；除本地 `.md` 外必须在回复中直接贴可复制纯功能正文，不替 Codex 定画风，不含引擎/脚本/协议术语）。
5. **每完成一个功能立即 Commit + Push（换电脑无缝接续）**：
   - 每完成一个独立功能、修复、图片产出或文档交付并验证后，立即正常 `git commit` + `git push`（先推子模块及 Git LFS 实图，再更新并推主控仓指针；禁止强推）。
   - 仓内一律使用相对路径并随仓维护进度、依赖说明与 `.generation.json` 回执，确保换新电脑 `git clone --recurse-submodules` 后可直接继续开发。
<!-- fullstack-dev-workflow:end -->
