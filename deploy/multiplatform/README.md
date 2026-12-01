# 《道友请出牌》全主流平台适配指南（3 大运行时底座 + `IPlatformService`）

核心玩法与多人同步代码（`Gameplay/`、`Net/`、`Art/`）**零平台条件编译耦合**，统一经 `Assets/Scripts/Platform/IPlatformService.cs` 与 `PlatformServiceFactory.Create()` 适配国内外全主流平台。

## 1. 三大运行时底座 + 主机预留映射

| 运行时底座 | 适配实现类 | 覆盖渠道 | 输入 / 安全区 / 网络特性 |
|---|---|---|---|
| **PC / 桌面端（Windows / macOS）** | `DesktopPlatformService` | Steam（含 Steam Deck）、WeGame、Epic Games Store、TapTap PC、itch.io、Standalone | 键鼠 + 手柄双输入（`DdzUniversalInputNavigator`）；16:9 & 16:10 安全区；Steamworks 票据/好友邀请/成就/云存档插槽就绪 |
| **原生移动端（Android / iOS / 鸿蒙）** | `MobilePlatformService` | TapTap、好游快爆、B 站、4399、App Store、Google Play、华为/小米/OPPO/vivo/应用宝、**HarmonyOS NEXT**（`UNITY_OPENHARMONY`） | 触控点选+划选 + 蓝牙手柄；刘海屏/折叠屏 `Screen.safeArea`；Android/iOS ASTC 纹理压缩与 CDN 分包热更 |
| **WebGL / WASM 小游戏与网页** | `WebMiniGamePlatformService` + `DdzWebSocket.jslib` + `DdzPlatformBridge.jslib` | **国内**：微信 (`wx`)、抖音 (`tt`)、快手 (`ks`)、QQ (`qq`)、B 站 (`bl`)、支付宝 (`my`)、厂商快游戏 (`qg`)<br>**海外**：Discord Activities、YouTube Playables、Poki、CrazyGames、Telegram Mini Apps、WebGL2 | 强制统一 **WSS / HTTPS**（零裸 TCP）；JS 层自动探测宿主 Socket 与 `shareAppMessage` / `getMenuButtonBoundingClientRect` 胶囊安全区；首包剥离 `StreamingAssets/DdzArt` 改走 `dist/cdn-art/` HTTPS CDN |
| **主机平台预留（后期移植）** | `ConsoleReservedPlatformService` | Nintendo Switch / Switch 2 (`UNITY_SWITCH`)、PS5 (`UNITY_PS5`)、Xbox Series X\|S (`UNITY_GAMECORE`) | 纯手柄焦点导航（`DdzUniversalInputNavigator`）+ TV Overscan 安全区（3%） |

## 2. 键盘 / 手柄统一键位映射（PC · Steam Deck · 主机）

- **左 / 右 / 摇杆 / 方向键**：大厅/弹窗切换按钮焦点；出牌阶段左右移动手牌焦点光标
- **Space / 手柄 A (Cross)**：选牌/取消选牌 或 点击当前聚焦按钮
- **Enter / 手柄 Y (Triangle)**：提交出牌
- **H / 手柄 X (Square)**：智能提示牌型
- **Esc / 手柄 B (Circle)**：不出 / 关闭弹窗
- **S / 手柄 LB**：切换智能理牌（点数 ↔ 炸弹/牌型）
- **O / 手柄 RB**：明牌 ×2
