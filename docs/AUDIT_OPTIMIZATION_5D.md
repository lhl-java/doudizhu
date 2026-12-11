# 《道友请出牌》（doudizhu）五维度深度审计与优化清单

> 审计基准：工作区当前基线（含总控既有未提交改动与 `AGENTS.md` 红线约定；仓库路径均为相对路径）。
> 本文按 **P0（上线/安全/合包阻断） / P1（高收益体验、性能与平衡缺陷） / P2（打磨与结构债）** 分类落盘，并标明**总控已先行完成项**与**本轮深度优化施工范围**。

---

## 0. 总控已完成项（不重复施工）

- [x] `client/Assets/link.xml`：已补齐 IL2CPP / WebGL 防裁剪规则。
- [x] `client/ProjectSettings/ProjectSettings.asset`：已开启 `runInBackground: 1`，避免切后台或失焦导致长链/托管误判掉线。
- [x] `server-ddz/internal/server/server.go`：`withCORS` 已接入 `http.MaxBytesReader` (1 MiB) 请求体上限保护并已通过 `go test ./...`。

---

## 1. 五维度问题总览（P0 / P1 / P2）

### 维度① 代码、联机架构、安全性与客户端性能

#### P0（阻断级）
1. **WebSocket 拼帧无总上限 + 控制帧未按 RFC 6455 限长 + 缺连接读写超时（`server-ddz/internal/codec/ws.go`, `server-ddz/internal/server/server.go`）**
   - `ws.go:95, 128` 仅校验单帧长度 `<= maxFrameLen`（16 MiB），未限制 `fin=false` 连续分片累加的 `len(assembled)`，可被恶意分片 OOM；Ping (`0x9`) / Close (`0x8`) 未拒收超过 125 字节的控制帧；`WSConn` / TCP Socket 均未设置读写超时（`SetReadDeadline` / `SetWriteDeadline`），半开连接或慢读端会阻塞在 `tbl.mu` 锁内广播（`manager.go:2528-2555`）。
   - `UpgradeWebSocket` 未校验 `Upgrade` / `Sec-WebSocket-Version: 13` / `Sec-WebSocket-Key` 及可选 `Origin` 白名单；`httpSrv` / `wsSrv` 缺少 `ReadTimeout` / `WriteTimeout` / `IdleTimeout`。
2. **公网 HTTP 管理与变现接口缺鉴权 / 串台风险（`server-ddz/internal/server/server.go`, `deploy/`）**
   - `POST /api/ddz/gift/revoke`（`server.go:651-670`）直接挂载于公开 HTTP 路由且无内部密钥校验，任何知晓 `gift_id`（可从 `GET /api/ddz/gifts` 读取）的请求都可恶意撤销他人礼赠。
   - `/api/ddz/*` 全部接口（含 `/shop/buy`、`/tournament/*`、`/monetization/unlock`）未做调用方身份/会话 Token 校验；`UnlockPlatformProductWithChoice` / `BuySeriesBundle` / `SendCosmeticGift` 仅检查 `receiptToken != ""`，`rewarded-bonus` / `shop/trial` 信任客户端自报 `ad_completed`。
   - **短期安全落地**：在 `server.Config` 与 `ddz-battle` 增加 `AdminKey`（`DDZ_ADMIN_KEY` / `-admin-key`）保护 `/api/ddz/gift/revoke`，并在 `deploy/nginx-ws-edge.conf`、`deploy/nginx-wss-prod.conf` 封禁公网访问 `/api/ddz/gift/revoke`；**中长期演进**：全量 `/api/ddz/*` 引入网关或 HMAC 会话 Token 与平台 SSV/票据验真（见 §3）。
3. **WebGL 小游戏构建体积 `20.1 MB` 超出微信 4 MB 首包限制（`client/Builds/WebGL-MiniGame/`, `client/Logs/build-wechat-webgl.log`）**
   - 即使剔除 `StreamingAssets/DdzArt`，首包仍达 `20.1 MB`（`.wasm.unityweb` `13.15 MB` + `.data.unityweb` `6.83 MB`）：
     - Unity Logo (`Built-in Texture2D`, `m_ShowUnitySplashScreen: 1`) 占 `2.7 MB`；
     - URP `DefaultVolumeProfile.asset` 拖入 10 张 `FilmGrain` 贴图占 `2.56 MB`；
     - `Assets/Resources/Ddz/Fonts/NotoSansCJK.ttf` 在 `.data` 占 `1.77 MB`（`Resources/` 强制进首包）；
     - `Unity.TextMeshPro.dll` 连同 TMP Shader（`200.7 KB`）被 `ugui` 编入 Wasm，但运行时零处使用 TMP；
     - `QualitySettings.asset:343` 默认将 `WebGL` 设为 `High (3)`，启用了 2048px 实时阴影、两级级联、实时反射探针（2D 牌桌完全冗余）。
4. **桌锁与管理锁 AB-BA 死锁 + 顶替连接旧 Sink 越权 + 牌桌永不销毁（`server-ddz/internal/table/manager.go`, `server-ddz/internal/server/server.go`）**
   - **锁序反转**：`MatchOrCreateClassic` / `ListActiveTables` / `SetTimingConfig` / `AdvanceTournament` 持有 `Manager.mu` 再抢 `Table.mu`，而 `Disconnect` / `LeaveTable` / `EnterTable` / `settleRoundLocked` 持有 `Table.mu` 再抢 `Manager.mu`（`m.playerTable` 或 JJ/大奖赛回调）。
   - **旧 Sink 未失效**：断线重连覆盖 `seat.Sink = sink`（`manager.go:649`），但 `connSession.dispatch` 未校核是否仍为当前有效 Sink；同一连接重复 `EnterTable` 未先清理上一桌。
   - **票据与座次风险**：`MatchOrCreateClassic` / `/api/ddz/spectate` 票据未编码 `is_spectator` 角色，`findPlayerSeatLocked`（`manager.go:2392-2399`）未区分人机座位（`IsBot`），若无外部鉴权易产生占座风险。
   - **内存泄漏**：`m.tables` 与 `m.byRoomCode` 从不清理已结束或空置牌桌，`TickAll` 每 200ms 全量遍历历史房间。

#### P1（高优先级）
5. **客户端贴图双份驻留内存 & 53 次串行启动瀑布加载（`client/Assets/Scripts/Art/DdzArtLoader.cs`, `StreamingAssets/DdzArt/`）**
   - `UnityWebRequestTexture.GetTexture(url, false)`（`DdzArtLoader.cs:398`）将 `nonReadable` 设为 `false`，导致所有 2D 图集与背景（GPU ~269 MiB）同时在 CPU 保留等量未压缩 RGBA32 副本（总内存翻倍）。
   - `PreloadAllCoreAsync` 在进大厅前串行下载 **53 个文件（`46.60 MB`）**，含全部 5 个庭院场景、3 套牌桌与 9 张角色全身图；且 `StreamingAssets/DdzArt/` 冗余同步约 `12.4 MB` 未引用文件（`events/`、`app-icon.png`、`atlas-04/05.png` 等）。
   - `EditorSettings.asset:12` 中 `m_SpritePackerMode: 0`（禁用），`atlas-00.png` 达 `4096x4096`（`13.7 MB` 磁盘 / `64 MiB` GPU）。
6. **`MatchOrCreateClassic` 陷落已结算牌桌 & `MinBeans` 零检验（`server-ddz/internal/table/manager.go`）**
   - `Disconnect`（`manager.go:798`）仅清理 `PHASE_WAITING` 与 `PUZZLE`，玩家在 `PHASE_SETTLED` 断线后 `m.playerTable` 长期绑定旧桌且跨场次匹配会被拉回旧桌，也可能卡死 `SetReady`。
   - `MatchOrCreateClassic` 未校验 `TierConfig.MinBeans`，0 豆账号可直接入高倍场。
   - `/api/ddz/tables`（`ListActiveTables`, `manager.go:341`）直接明文暴露私密好友房 6 位 `RoomCode`。
7. **单 Canvas 整画布每帧重建 & UI 热路径分配（`client/Assets/Scripts/Gameplay/DdzOnlineGameController.cs`, `DdzActorRig.cs`, `DdzSafeAreaFitter.cs`）**
   - `DdzOnlineGameController.Update()`（`468-480`）在出牌期**每帧分配倒计时格式化字符串**并赋值 `_playHintLabel.text`，触发全场景唯一 `DdzCanvas` 60fps 网格重建；`DdzSafeAreaFitter.Update()` 每帧轮询屏幕尺寸；`ApplySnapshot`（`line 1315`）忽略服务端下发的 `snap.LastPlayType` 而重新猜测牌型。
   - `ProjectSettings.asset:758` 中 `webGLInitialMemorySize: 32`，启动即频繁触发 `memory.grow`；`WebGLTemplates/Doudizhu/index.html` 未限制高分屏 `devicePixelRatio`。
8. **HTTP `GET` 接口持久化写膨胀 & 钱包 Store/Bridge 割裂（`server-ddz/internal/store/store.go`, `server-ddz/internal/server/server.go`）**
   - `GetProfile`/`ListShop`/`ListTasks` 等只读 `GET` 会调用 `ensurePlayerLocked` 并构造记录。
   - 使用外部 `XuanmingHTTPBridge` 时，商城消费/任务/签到仅改写本地 `Store.Beans`，与远端平台账本存在同步割裂（`StoreBridge` 模式下一致）。

#### P2（打磨与配置加固）
9. **`deploy/` 运维与 TLS 配置细节**：`docker-compose.doudizhu.yml` 直接暴露 `18082/19201` 且 `DDZ_TICKET_SECRET` 默认为空、未挂载持久化卷；`Dockerfile` 以 root 运行；`nginx-wss-prod.conf` 的 `location /api/ddz/` 未开 `proxy_http_version 1.1` 导致 upstream `keepalive 32` 失效，且缺少安全响应头。

---

### 维度② 策划文档、数值平衡与类人 PvE AI

#### P1（高优先级）
1. **破产免赔导致的系统凭空印豆 & 聚宝盆纯增发（`server-ddz/internal/table/manager.go`, `store_bridge.go`）**
   - 结算时虽然原始 `delta` 之和为零，但输家扣豆在存储层被钳制到 `0`（`next < 0 -> 0`），而赢家仍获得未封顶的全额 `totalDelta`，配合未设 `MinBeans` 门槛，可从 0 豆无限刷豆。
   - 聚宝盆 `PotBeans`（明牌/底牌加倍/加倍再加倍/炸弹/春天）全额从系统凭空增发，未从底池/门票抽水。
   - **好友房无限刷豆**：`CreateFriendRoom` 未限制 `base_score` 上限，配合 `FillBots` 可建百万底分人机房稳刷真实欢乐豆。
2. **全桌共享加倍 + 高倍上限与 `MinBeans` 严重倒挂（`server-ddz/internal/table/manager.go:53-67, 1531-1538`）**
   - 任一座位“加倍/超级加倍”直接乘到全桌共享 `t.Multiplier` 上（而非地主与对应农民单边计算），未加倍农民会被连带放大 `4~16` 倍损失。
   - 不洗牌场（Tier 4 `MinBeans=2000`, 上限 `2048x`, 地主最大输 `1,228,800`）、四人两副牌（Tier 11 `MinBeans=3000`, 地主最大输 `3,072,000`）单局最大波动超过准入门槛 `600x~1000x`。
3. **JJ 坐满即开 & 大奖赛零风险高 ROI 产豆 + 奖券无消费闭环（`server-ddz/internal/table/jj_cup.go`, `tournaments.go`）**
   - `jj_6p_blitz` 与 `tour_quick_free` 报名费为 `0` 且允许 `FillBots`/人机赛制，稳定净赚数百至数千豆+奖券；`JoinJJCup` 忽略 `CommitSettlement` 返回错误；`Tournament`/已结束 `JJCup` 牌桌在 `SetReady` 未严格阻断重复重开同一局阶段。
4. **规则提示缺失 & 服务端/客户端 `FindHints` 差异（`cards.go`, `two_deck.go`, `laizi.go`, `DdzCardRules.cs`, `ai/decompose.go`）**
   - Go 与 C# 两端 `FindHints` / `FindHintsTwoDeck` 均缺失 `HAND_AIRPLANE_SINGLES`、`HAND_AIRPLANE_PAIRS`、`HAND_FOUR_TWO_SINGLES`、`HAND_FOUR_TWO_PAIRS` 跟牌提示；`FindHintsTwoDeck` **还缺 `HAND_AIRPLANE`（纯飞机）**，直接导致 `ai.GenerateCandidates` 无法在两副牌中跟出飞机或四带二（只能炸或被动过牌）。
   - `FindHintsWithLaizi` 跟单牌仅检查手里排序最后一张赖子，天地双赖子时可能漏掉高牌赖子；`FindHints` 自由出牌时 Go 建议三带一而 C# 未建议。
5. **PvE AI 拆炸弹无惩罚、自由出牌丢赖子、2v2 队友视角缺失（`server-ddz/internal/ai/`）**
   - `ChoosePlay`（`engine.go:256-283`）只衡量 `before.Turns - after.Turns` 而不扣减 `before.Bombs - after.Bombs`，导致 AI 跟 K/AA 时会毫不犹豫拆掉 `AAAA` 炸弹（甚至因为剩下的 `AAA` 顺带带走单张而拿到手数减一正分！）。
   - 天地/经典赖子模式下自由出牌分支未施加 `-10 * wildsUsed` 惜牌惩罚，AI 容易把百搭牌当小单牌甩掉；2v2 模式 `PlayContext` 未接入 `nextSeat` 跳过 0 牌已出完玩家与队友明牌信息。

#### P2（规则/商业化/体验打磨）
6. **商业化细节与反「像上班」红线微调**：
   - `store.go` 仍保留了每日任务 ID（`daily_signin` / `daily_play_1` 等，单测 `TestStorePersistenceSignInTasksShopAndReplays` 有引用），周滚动 3 周 18000 豆池上限因每周里程碑总额固定 6000 且单周不可复领而实际难消耗；
   - `ClaimVoluntaryRewardedSlot` 仅校验 `placement` 字符串，任意新字符串均可获得 `14` 次/周额度（需要全局或白名单上限兜底）；
   - `HandleUndoPuzzleMove`（`manager.go:943`）未回滚 `PlayCount`、`BombsInRound` 与 `ReplayActions`；`SwapThree` 模式下局前预亮明牌应在换三张完成后再揭开；`startRoundLocked` 存在重复调用 `initBotPersonasLocked()`；
   - 2v2 接风判定需所有其余活跃座均 pass（含已出完的队友下位顺延逻辑待优化），`ChoosePlay` Pass 时固定 `ComplexitySnap` 延时略有信息泄露。

---

### 维度③ UI / UX、安全区与字体排版

#### P0（界面与交互故障）
1. **固定 `1840px` 顶部/底部条穿透微信小游戏胶囊与小屏安全区（`DdzOnlineGameController.cs:2535, 2685, 2776`, `DdzSafeAreaFitter.cs`, `DdzPlatformBridge.jslib`）**
   - `LobbyTopStrip`、`LobbyDock`、`TopHud` 硬编码居中 `sizeDelta.x = 1840f`，在竖窄屏/小游戏胶囊内缩时直接溢出 `_safeRoot` 右边界并被微信右上角胶囊按钮遮挡；`DdzSafeAreaFitter` 将 `miniGameRightPadding` 钳制到 `0.15f`（与 jslib 的 `<0.25f` 不一致）且施加到整屏全高，裁切过宽。
2. **弹窗焦点逃逸 & `StandaloneInputModule` 双重触发（`DdzUniversalInputNavigator.cs`, `DdzOnlineSceneBuilder.cs:75`, `DdzCardView.cs`）**
   - 模态弹窗（`_featureModal` / `_settleModal` / `_reconnectBanner`）开启时，`CollectVisibleButtons()` 仍采集底层大厅/牌桌按钮，手柄与键盘方向键会穿模选到底层控件；缺少全屏遮罩拦截鼠标误点外部；`DdzUniversalInputNavigator` 直接 `Invoke()` 与 `StandaloneInputModule` 对当前选定控件产生确认键双发，且牌面焦点框因底部轴心 `(0.5, 0)` 向下错位半张牌高。

#### P1 / P2（排版与容器规范）
3. **文本字号偏小与降级配色低对比度（`DdzOnlineGameController.cs`）**
   - 全量 UI 采用 Legacy `Text`（`fontSize` 最小达 `14~16px`），未迁移至 TextMeshPro（因此 `Unity.TextMeshPro.dll` 目前属无收益 Wasm 冗余或待全面启用）；`AddModalRow` 当 `list-row-normal` 未加载时使用深青面板 `(0.09,0.16,0.16)` 配深棕文字 `(0.22,0.13,0.07)`，对比度严重不足；无 `ScrollRect` 滚动，长列表强行截断为 5 行；`CastCelebrationBtn`/`ClaimCelebrationBtn` 位于负锚点 `-0.09f`。
4. **9-Slice 九宫格缺位（`DdzArtLoader.cs:454`）**：图集切图未传 `border`，全按钮采用 `Image.Type.Simple` 拉伸。

---

### 维度④ 角色、骨骼动画与特效

#### P1 / P2
1. **角色动作状态机断点与闪帧（`client/Assets/Scripts/Art/DdzActorRig.cs`, `DdzOnlineGameController.cs`）**
   - `"think"` 动作从不被调用；`"play"` 非循环播放 960ms 后僵直定格而不自动回落 `"idle"`；`"win"` / `"lose"` 帧曲线 `atMs: 0` 将 `pose` 重置回 `"master"` 造成胜利立绘首帧闪烁；`win`/`lose` 皮肤贴图未预加载，播放瞬间异步加载且无取消防抖；替身皮肤沿用基础表情图标。
2. **特效混色模式、池化与闲置资产（`client/Assets/Scripts/Art/DdzFxPlayer.cs`, `DdzOnlineGameController.cs`）**
   - 特效清单 `9/12` 标明 `blend: "screen"`，运行时却只用标准 `UI/Default` 混合；每次播特效 `new`/`Destroy` 无对象池；已同步进包的 `wildcard-bomb-{soft,hard,pure}`、`card-warning-bell`、连对/顺子/飞机专属特效提示、以及 `icon-emote-{gourd,thunder}` 尚未全部接通。

---

### 维度⑤ 场景、游戏手感（Game Feel）、相机与音频

#### P1 / P2
1. **牌局冲击力与微交互反馈偏薄（`DdzOnlineGameController.cs`, `DdzCardView.cs`）**
   - 炸弹 / 5-8 炸 / 软硬纯赖子炸 / 王炸 / 天王炸 / 春天只有音效与居中图标，缺乏基于 `trauma^2` 的桌面/镜头短震（及护眼降震开关）、关键时刻微小顿帧冲击、手牌选中平滑缓动抬起以及出牌弹性弹出感。
   - 手牌滑动多选仅检查 `Input.GetMouseButton(0)`，移动端触摸抬滑体验生涩。
2. **音频缺少总线拆分、对数响度曲线、防机枪连发与闪避（`client/Assets/Scripts/Audio/DdzSoundEngine.cs`）**
   - 仅单路 `AudioSource` 同步播放，无 `Master / Music / SFX / UI / Voice` 逻辑总线分离，也未持久化音量与静音偏好；缺少二次方分贝曲线与快速点牌/发牌的微幅音高/音量随机抖动，高频选牌声音完全一致显得生硬。

---

## 2. 本轮可验证高收益优化落地清单（已规划并逐项核验）

### 后端 `server-ddz` & `deploy` 优化项
- [x] **WebSocket & TCP/HTTP 防护（`codec/muduo.go`, `codec/ws.go`, `server/server.go`, `cmd/ddz-battle/main.go`, `deploy/nginx-*.conf`）**：
  - 限制 WS 累计分片总包体 `<= 512 KiB`（单帧上限同步收紧至 `512 KiB`，Muduo 单帧上限由 16 MiB 收紧至 1 MiB），强制客户端帧掩码、拒绝 >125B 非法控制帧，校验 Upgrade 请求头与可选 `Origin` 白名单，补充读写超时 Deadline 与 HTTP Server `ReadTimeout` / `WriteTimeout` / `IdleTimeout`。
  - 增加 `AdminKey`（`-admin-key` / `DDZ_ADMIN_KEY` / `-platform-key` 回退）经 `X-Internal-Key` 常量时间比对保护 `/api/ddz/gift/revoke`；`deploy/nginx-ws-edge.conf` 与 `deploy/nginx-wss-prod.conf` 增加外网 `/api/ddz/gift/revoke` 403 拦截、WS 并发连接限制、安全响应头与 upstream `keepalive` 修复。
  - 连接生命周期加固：`EnterTable`/`StartPuzzle` 切桌时自动从旧桌 `Disconnect`；校验活跃 `Sink`（`IsActiveSink` + `requireActiveTable`）防止已被新连接顶替的旧连接继续派发牌局操作；`ListActiveTables` 脱敏隐藏好友房 6 位 `RoomCode`。
- [x] **牌桌锁序、资源回收与一致/公平性（`table/manager.go`, `table/bot_ai.go`, `table/jj_cup.go`, `table/tournaments.go`）**：
  - 拆分 `SetTimingConfig` / `ListActiveTables` / `MatchOrCreateClassic` / `EnterTable` / `SetSlowAdvisor` / `ListTournaments` 中先快照表列表再释放 `Manager.mu` 锁的模式，并将 `Disconnect` / `LeaveTable` / `EnterTable` 中 `m.playerTable` 写操作移至释放 `tbl.mu` 之后，打破 AB-BA 死锁链。
  - 新增 `cleanupStaleTables` 周期性回收空置与过期已结算/残局牌桌（清理 `m.tables`、`m.byRoomCode`、`m.playerTable`）；修复 `PHASE_SETTLED` 断线后 `MatchOrCreateClassic` 陷死旧桌及跨场次错配；校验 `TierConfig.MinBeans` 准入门槛；拦截赛事单轮结束后通过 `SetReady` 重复重打；限制好友房底分合法区间（10~10000）、`DoubleChoice` 合法枚举与聊天文本 UTF-8 字数上限；修复 PvP 破产封顶（防止 0 豆输家反向无限印豆）及 `JoinJJCup` 扣费错误检查；完善 `HandleUndoPuzzleMove` 状态回滚与 `SwapThree` 预亮明牌延后至换三张完成后，移除重复的 `initBotPersonasLocked()` 调用，并在 `JoinTournament` / `AdvanceTournament` 清理旧 `playerTable` 映射。
- [x] **规则提示补全与类人 PvE AI 深化（`rules/cards.go`, `rules/two_deck.go`, `rules/laizi.go`, `ai/engine.go`）**：
  - 补齐单副牌及两副牌（108 张）中 `HAND_AIRPLANE`（两副牌）、`HAND_AIRPLANE_SINGLES`、`HAND_AIRPLANE_PAIRS`、`HAND_FOUR_TWO_SINGLES`、`HAND_FOUR_TWO_PAIRS` 跟牌提示（附带优先不拆 4 炸选翼器 `pickHintSingles`/`pickHintPairs`）及天地双赖子全量单牌赖子提示。
  - 修复 AI 引擎跟牌拆 4 张炸弹无惩罚（新增 `Bombs` 损毁负权重 `-68`）、自由出牌随意甩赖子牌、2v2 场景 `nextSeat` 忽略 0 牌已完局座位，以及下家队友报单被敌方报单负分盖过的协作缺陷。
- [x] **商业化合规细化（`store/store.go`, `store/monetization_v2.go`）**：
  - `store.Open` 启动强制校验 `ValidateFairCatalog` 零 P2W 不变量；`ClaimVoluntaryRewardedSlot` 仅允许白名单激励位并归一化 `lobby_voluntary -> lobby_bonus`，堵死自定义 `placement` 字符串无限刷豆；`SendCosmeticGift` 使用 UTF-8 Rune 安全截断；`festival_choice_box` 拦截重复领取已拥有外观。

### 客户端 `client` 优化项
- [x] **WebGL 内存与加载管线（`DdzArtLoader.cs`, `QualitySettings.asset`, `ProjectSettings.asset`, `WebGLTemplates/Doudizhu/index.html`）**：
  - `UnityWebRequestTexture.GetTexture(url, true)` 启用 `nonReadable: true`，直接消除 2D 纹理 CPU 侧 RGBA32 双份驻留内存；`PreloadAllCoreAsync` 仅阻塞加载核心图集 + 大厅核心场景/角色基础立绘，其余庭院/牌桌/胜负立绘经 `PreloadDeferredStandalonesAsync()` 后台预热并配合 `ApplyStandaloneSprite` 按需回补。
  - `QualitySettings.asset` 将 `WebGL` 默认档位从 `High (3)` 下调为 `Low (1)`（关闭 2D 牌桌冗余实时阴影/反射探针）；`ProjectSettings.asset` 将 `webGLInitialMemorySize` 由 `32` 调整至 `64`、开启 `StripUnusedMeshComponents: 1` 与 `WebGL: 2`（Medium）裁剪；`WebGLTemplates/Doudizhu/index.html` 限制 `devicePixelRatio <= 2`。
- [x] **规则同步与快照一致性（`DdzCardRules.cs`, `DdzOnlineGameController.cs`, `DdzOnlineSceneBuilder.cs`）**：
  - 同步补齐 `DdzCardRules` 中单副/两副牌飞机、飞机带翅膀、四带二与多赖子单牌提示，并在 `ValidateOnlineProject` 中新增对应 C# 规则自检；`ApplySnapshot` 优先尊重服务端下发的 `snap.LastPlayType`。
- [x] **UI / 安全区 / 输入焦点与热路径（`DdzOnlineGameController.cs`, `DdzSafeAreaFitter.cs`, `DdzUniversalInputNavigator.cs`, `DdzCardView.cs`）**：
  - 消除 `Update()` 每帧倒计时字符串分配（仅在剩余整数秒或轮次状态变更时刷新文本）；修复 `AddModalRow` 缺底图时的文字对比度回退；将 `LobbyTopStrip` / `LobbyDock` / `TopHud` 由硬编码 `1840px` 改为响应式 `StretchHorizontal` 安全区拉伸，并将 `CastCelebrationBtn`/`ClaimCelebrationBtn` 收归 `QuickChatBar` 合法边界内；`DdzSafeAreaFitter` 改为 `OnRectTransformDimensionsChange` + 低频复核并对齐 `0.25f` 胶囊边距上限。
  - `DdzUniversalInputNavigator` 接入 `GetActiveFocusScope` 在模态弹窗开启时锁定焦点防止穿模，并在键盘/手柄确认前清空 `EventSystem` 残留选中态避免与 `StandaloneInputModule` 二次触发，修复底部轴心卡牌的中心焦点对齐；`DdzCardView` 支持触摸滑动多选与平滑抬升缓动。
- [x] **角色动效、打击手感与多总线音频（`DdzActorRig.cs`, `DdzFxPlayer.cs`, `DdzSoundEngine.cs`, `DdzOnlineGameController.cs`）**：
  - 修复 `DdzActorRig` `"play"` 播完自动回落 `"idle"`、抑制 `"win"`/`"lose"` 首帧闪回 `"master"` 姿势、异步加载防过期覆盖，接通出牌轮次 `"think"` 状态与牌局爆发挤压弹性反应；`DdzFxPlayer` 增加对象池复用（上限 24）消除频繁 `new`/`Destroy`。
  - 接入基于 `Time.unscaledDeltaTime` 的 `trauma^2` 牌桌震屏与连招/顺子/连对/飞机/炸弹/赖子炸/王炸/天王炸/春天分层打击反馈，并在系统设置提供“炸弹震屏与强特效（护眼可减弱）”持久化开关。
  - 升级 `DdzSoundEngine` 为 4 路 `AudioSource` 池化混音 + 逻辑总线（`UI / SFX / Voice`）+ 响度二次方曲线映射 + 选牌/出牌随机音高音量微抖动 + 重特效瞬时闪避，设置弹窗支持多档音量调节与静音持久化。

---

## 2.5 第二阶段深度收口（公网鉴权/防重放 + 万局平衡调优 + WebGL 首包腰斩 + 九宫格与防穿透遮罩）

### 服务端与部署（`server-ddz` + `deploy/`）
- [x] **HTTP 鉴权会话令牌、收据/激励广告防重放与外接账本同步（`store.go`, `monetization_v2.go`, `server.go`, `cmd/ddz-battle/main.go`, `DdzHttpClient.cs`, `DdzOnlineGameController.cs`）**：
  - 新增 `POST /api/ddz/auth/session` 签发 HMAC-SHA256 `ddz1.<pid>.<exp>.<sig>` 令牌，通过 `requireSessionPlayer` 覆盖全部 25 个玩家私有/变更 HTTP 接口（可通过 `DDZ_SESSION_SECRET` 与 `DDZ_REQUIRE_SESSION_AUTH=true` 在公网环境强制鉴权，客户端 `DdzHttpClient` 自动登录并在所有请求附带 `Authorization: Bearer`）。
  - 持久化 `UsedReceipts` 账本，收据核销与激励视频/体验券领取支持 HMAC-SHA256 服务端验签（`DDZ_RECEIPT_SECRET` / `DDZ_AD_SSV_SECRET`）与单次防重放，并在 `ListGifts` 中脱敏 `ReceiptToken`；新增 `syncExternalBridgeBeans` 将 Store 侧欢乐豆发放同步至外接 `platform.Bridge`（跳过 `*table.StoreBridge` 避免双计）。
  - `deploy/docker-compose.doudizhu.yml` 收缩端口绑定至 `127.0.0.1`、挂载 `./run:/app/run` 并接入全部安全环境变量；`server-ddz/Dockerfile` 切换为非 root `ddz`（UID 10001）并内置 `HEALTHCHECK`。
- [x] **万局蒙特卡洛数值仿真与单边加倍调优（`scripts/sim_doudizhu_balance.py`, `docs/BALANCE_SIMULATION_REPORT.md`, `manager.go`, `jj_cup.go`, `balance_pairwise_test.go`）**：
  - 落地 6 场次各 10,000 局 + 2 档 JJ 赛各 10,000 场可复现蒙特卡洛仿真；将加倍/反加倍改为**地主↔单农民成对结算（Pairwise Doubling）**，使不加倍稳健农民彻底免受队友超级加倍 + 反加倍连坐（青云初级场均损 `2,545 → 1,022`、排位场 `80,108 → 24,273`、系统凭空印豆/局 `1,656.7~431,927.1 → 0.0`）。
  - 调整 `jj_6p_blitz` 免费赛冠军为 `1,200` 豆并设置 **UTC+8 每周 10 场上限**（兼顾零门槛练手与防刷豆），调整 `jj_9p_grand` 为 `500` 豆报名 / `4,800` 豆冠军（ROI 由 `526.7%` 收口至 `166.4%`）。

### 客户端 WebGL 首包瘦身与 UI 精修（`client/` + `scripts/subset_ui_font.py`）
- [x] **WebGL 首包实测腰斩 `-47.9%`（`20.10 MiB → 10.47 MiB`）**：
  - 新增可复现字体子集化脚本 `scripts/subset_ui_font.py`，将 `Assets/Resources/Ddz/Fonts/NotoSansCJK.ttf` 从 `1,851,928 B`（4,054 字）精准瘦身至 `504,228 B`（1,316 字，覆盖全仓中英文案、牌面符号与常见姓氏昵称，节省 `72.8%`）。
  - `UniversalRenderPipelineGlobalSettings.asset` 开启 `m_StripUnusedPostProcessingVariantsAndResources: 1`、`m_StripUnusedPostProcessingVariants: 1`、`m_Strip2DUnusedVariants: 1` 与 `m_IncludeTerrainShaders: 0`（打包自动剥离 `FilmGrain` 纹理资源）；`DdzURPAsset.asset` 与 `DdzURPRenderer.asset` 关闭未用的 3D 实时阴影、Cookie、额外光与镜头光晕。
  - `Packages/manifest.json` 移除未用的 `localizationruntime`、`smartstrings`、`spritemask`（连带从 WASM 中剥离 `tilemap` / `physics2d` / `physicscore2d`）。
  - `DdzPlatformBuildTools.cs` 默认启用 `WebGLCompressionFormat.Brotli`（支持 `DDZ_WEBGL_COMPRESSION=gzip` 覆盖）+ `Il2CppCodeGeneration.OptimizeSize` + `ManagedStrippingLevel.Medium`，消除 `linkerTarget` 过时告警并修复批量构建退出前 `finally` 还原 `StreamingAssets/DdzArt` 的时序。
- [x] **UI 九宫格切图与模态防穿透遮罩（`DdzArtLoader.cs`, `DdzOnlineGameController.cs`, `DdzOnlineSceneBuilder.cs`）**：
  - `DdzArtLoader` 自动加载 `assets/ui/runtime-kit/control-metrics.json` 中的 18 组 `nineSliceInsets`，通过 `Sprite.Create(..., border)` 注入九宫格边框；`DdzOnlineGameController` 经 `ApplySpriteAutoSliced` 对面板、按钮、输入框与列表行自动启用 `Image.Type.Sliced` 避免宽面板与按钮拉伸变形。
  - 为 `FeatureModal`、`SettleModal`、`ReconnectBanner` 包裹全屏半透明拦截遮罩（`*Scrim`），杜绝模态弹窗开启时点击空白区误触底层牌桌/大厅按钮。

---

## 3. 后续可选演进项（超出本轮单人安全范围）

1. **进一步逼近微信小游戏 4 MB 极小首包**：当前实测已由 `20.10 MiB` 压至 `10.47 MiB`（`.data` `2.75 MiB` + `.wasm` `7.54 MiB`）；若需再向 4 MB 压缩，需使用微信小游戏官方导出插件的 WASM 代码分包（WASM Code Splitting）并将 504 KiB 字体移至首屏 CDN 异步下载。
2. **未完成 Proto 草案（`server-ddz/proto/doudizhu/doudizhu.proto` 本地未暂存保留）**：仓库工作区保留了既有未完成的 `ROOM_MODE_DAO_SEAL` / `ROOM_MODE_WUXING_SHIFT` / `ActivateDaoSealReq` 草案；因本机未安装 `protoc` 且对应玩法逻辑未立项，本轮严格保留工作区原状且**不提交入库**，避免破坏新机器上的 `scripts/sync-proto.ps1`。

---

## 4. 验证记录（真实执行输出）

- **`server-ddz` Go 全量单元测试与二进制编译（PASS）**：
  - 执行命令：`go test -count=1 ./... && go build -buildvcs=false ./cmd/ddz-battle`
  - 结果：退出码 `0`，全部 6 个测试包 `ok`（`internal/ai`、`internal/platform`、`internal/rules`、`internal/server`、`internal/store`、`internal/table`，含新增 `TestProductionAuthReceiptsSSVAndBridgeLedgerSync`、`TestPairwiseDoublingInsulatesPassiveFarmerAndStaysZeroSum`、`TestJJCupFreeBlitzWeeklyLimitEnforced`），`ddz-battle` 编译通过。
- **万局蒙特卡洛数值仿真（PASS）**：
  - 执行命令：`python scripts/sim_doudizhu_balance.py`
  - 结果：退出码 `0`，完整对比数据已落盘 `docs/BALANCE_SIMULATION_REPORT.md`。
- **Unity `7000.0.0a22` Batchmode 客户端编译与场景/规则/九宫格自检（PASS）**：
  - 执行方法：`Doudizhu.Editor.DdzOnlineSceneBuilder.ValidateOnlineProject`
  - 结果：退出码 `0`，`client/Logs/DdzOnlineValidation.txt` 输出 `OK`（`AtlasTextures=6`, `AtlasFrames=236`, `CardsVerified=54`, `IconsAndControlsVerified=84`, `StandalonesVerified=34`, `FxTimelines=12`, `ActorClips=15`, `PlatformAdapterCheck=PASS`, `RulesAndFramingCheck=PASS`，含 `control-metrics.json` 九宫格契约校验），零 C# 编译错误。
- **Unity `7000.0.0a22` 真实 WebGL-MiniGame 打包实测（PASS）**：
  - 执行方法：`Doudizhu.Editor.DdzPlatformBuildTools.BuildWeChatMiniGameWebGL`
  - 结果：退出码 `0`，实测 `client/Builds/WebGL-MiniGame/Build/` 体积对比：
    - `WebGL-MiniGame.data.unityweb`：`7,156,673 B`（`6.83 MiB`） → **`2,880,269 B`（`2.75 MiB`，`-59.8%`）**
    - `WebGL-MiniGame.wasm.unityweb`：`13,787,704 B`（`13.15 MiB`） → **`7,907,328 B`（`7.54 MiB`，`-42.6%`）**
    - `WebGL-MiniGame.framework.js.unityweb`：`81,744 B` → **`71,689 B`（`-12.3%`）**
    - `WebGL-MiniGame.loader.js`：`48,770 B` → `118,797 B`（含 Brotli 回退解压器）
    - **总包体**：`21,074,891 B`（`20.10 MiB`） → **`10,978,083 B`（`10.47 MiB`，净减 `9.63 MiB` / `-47.9%`）**
    - 构建后已核验 `client/Assets/StreamingAssets/DdzArt/assets/game/atlas.json` 自动还原无丢失。
