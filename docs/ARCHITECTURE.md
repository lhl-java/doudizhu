# 《道友请出牌》全 5 端多人联机架构设计

## 1. 为什么拆分为 4 个独立子模块

| 子模块 | 仓库 | 职责边界 | 上游同步策略 |
|---|---|---|---|
| `art/` | `lhl-java/doudizhu-image` | 全套道家 Q 版美术原图、图集、来源记录与预览（已通过 Git LFS 瘦身，pack ~12 MiB，运行时只导生产子集防止小游戏首包超限） | 独立美术仓，通过 `sync-art.ps1` / `build-cdn-art.ps1` 导出生产子集 |
| `client/` | `lhl-java/doudizhu-client` | Unity `6000.6.0f1` 跨 5 端客户端（PC / Android / iOS / WebGL / 微信小游戏，默认统一 WSS/HTTPS） | 通过 `sync-proto.ps1` 与 `sync-art.ps1` 消费协议与生产美术 |
| `server-ddz/` | `lhl-java/doudizhu-server` | 独立 Go 多人联机斗地主战斗服 + 局外平台桥接层（`internal/platform/` 独立隔离建房/票据/结算回调，不碰上游 MMO 代码） | 100% 独立演进，零侵入上游协议号与战斗服 |
| `server-base/` | `lhl-java/xuanming-server-base` | 纯净跟踪 `luyuan-cpp/xuanming-server-mmo`（网关、登录、社交、支付、防沉迷底座） | **严禁在其中写斗地主代码**，上游修 Bug 时通过 `sync-upstream-base.ps1` 零冲突快进 |

## 2. 跨 5 端同桌联机网络架构

1. **登录与大厅（接入 `server-base` 时）**：
   - 客户端经 443 HTTPS 访问 `gateway_node` 完成登录（含 `wechat_minigame` / 账号密码 / 实名防沉迷）。
2. **匹配与好友房开桌（`server-ddz` HTTP API）**：
   - `POST /api/ddz/match/join`：经典场/排位场按场次分配等待桌，签发带过期时间的 **HMAC 牌桌票据**（`playerID:tableID:exp:hmac`）及 `tcp_addr` / `ws_url`。
   - `POST /api/ddz/friend/create` & `/api/ddz/friend/join`：创建/加入 6 位房号好友房。
3. **牌桌实时对局（`server-ddz` 权威牌桌服）**：
   - **WebGL / 微信小游戏**：通过 `DdzWebSocket.jslib`（自动适配 `wx.connectSocket` 与标准浏览器 `WebSocket`）走 443 WSS -> Nginx `ws-edge` -> `ddz-battle:19201/ws`。
   - **PC / Android / iOS**：可走统一 WebSocket (`WebSocketFramedTransport`) 或原生 TCP (`TcpFramedTransport` -> `:19200`)。
   - **帧格式统一**：TCP 与 WebSocket 承载字节级一致的 Muduo Protobuf 帧 `[len:4B BE][nameLen:4B BE][typeName\0][protobuf][adler32:4B BE]`，实现 **PC + 手机 + 微信小游戏同桌 3 人实时对战**。
4. **隐私与容错**：
   - 发牌（`DealCardsNotify`）与断线重连快照（`TableSnapshotNotify`）严格按 `viewerSeat` 下发私密手牌，绝不泄露其他两家手牌。
   - 对局中掉线自动保留座位并切换托管，重连出示有效票据后立刻恢复全量牌面与剩余手牌。
   - 结算通过 `platform.Bridge.CommitSettlement` 使用 `ddz:{tableID}:r{roundNo}:p{playerID}` 幂等键防重复扣/发豆。

## 3. 上游 `xuanming-server-mmo` 扩展与同步铁律

1. 任何对底座通用能力的增强（例如 `login/EnterGame` 支持跳过 MMO `scene` 的开关、WebSocket 边缘限速修复）**直接提交回 `luyuan-cpp/xuanming-server-mmo`**，再由 `.\scripts\sync-upstream-base.ps1` 同步到 `server-base/`。
2. 斗地主部署只启动 `server-base` 通用组件 + `server-ddz`，**永不启动** `cpp/nodes/battle` 与 `cpp/nodes/scene`。
3. 协议与数据隔离：斗地主 `.proto` 全部位于 `server-ddz/proto/doudizhu/`，彻底避开上游 `proto/message_id.txt` 与全局生成目录冲突。
