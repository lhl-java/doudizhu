# 微信小游戏 / WebGL 打包与提审清单（《道友请出牌》）

## 1. 本机前置依赖（安装后即可一键出包）

1. 在 **Unity Hub → Installs → `6000.6.0f1` → Add Modules** 中勾选：
   - **WebGL Build Support**（打 WebGL 与微信小游戏必需）
   - **Android Build Support**（勾选 Android SDK & NDK Tools + OpenJDK，打 Android APK/AAB 必需）
   - **iOS Build Support**（导出 iOS Xcode 工程必需）
2. 安装 **微信小游戏 Unity 转换插件**（`com.qq.weixin.minigame`，官方地址：https://github.com/wechat-miniprogram/minigame-unity-webgl-transform）及 **微信开发者工具**。

## 2. 4 MB 首包分离方案（已就绪）

- 先运行 `.\scripts\build-cdn-art.ps1` 生成 `dist/cdn-art/DdzArt/`（含 83 个生产纹理/特效/角色动作契约与 `cdn-manifest.json` 逐文件 SHA256）。
- 将 `dist/cdn-art/DdzArt/` 上传至已备案 HTTPS CDN（或复用 [nginx-wss-prod.conf](../nginx-wss-prod.conf) 的 `/cdn/DdzArt/`）。
- 出微信小游戏 WebGL 底包时运行：
  ```powershell
  .\scripts\build-clients.ps1 -Target WeChatWebGL `
    -ProdHttpBaseUrl "https://ddz.your-icp-domain.com" `
    -RemoteArtCdnUrl "https://ddz.your-icp-domain.com/cdn/DdzArt"
  ```
  构建脚本会自动将 `StreamingAssets/DdzArt` 临时移出主包（避免超 4 MB 红线），写入生产 `ddz-runtime-config.json`，打包完成后自动恢复本地 `StreamingAssets/DdzArt`。

## 3. 微信公众平台后台白名单

- `request` 合法域名：`https://ddz.your-icp-domain.com`
- `socket` 合法域名：`wss://ddz.your-icp-domain.com`
- `downloadFile` 合法域名：`https://ddz.your-icp-domain.com`（或你的独立 CDN 域名）
- 屏幕方向：横屏（`landscape`）
