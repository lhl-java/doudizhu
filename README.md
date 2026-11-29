# 道友请出牌 (`lhl-java/doudizhu`) · 全 5 端多人联机斗地主总控仓库

本仓库是 **《道友请出牌》**（PC + Android + iOS + WebGL + 微信小游戏）的总控父仓，通过 4 个独立 Git Submodule 彻底解耦 **美术源库、Unity 6 全 5 端客户端、独立 Go 联机斗地主服务端、纯净上游平台底座**。

## 仓库拓扑（全部公开，归属 `lhl-java` 账号）

```text
doudizhu/                          # 父仓库 -> https://github.com/lhl-java/doudizhu.git
├── art/                           # submodule -> ../doudizhu-image.git（原样保留 fb033f7，不改历史、不引入 LFS）
├── client/                        # submodule -> ../doudizhu-client.git（Unity 6000.6.0f1：PC/Android/iOS/WebGL/微信小游戏）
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
