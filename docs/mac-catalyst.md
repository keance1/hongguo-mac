# Mac Catalyst 改造说明

> 基于开源工程 `OOIUa/hongguo-ios` 修改并在 Mac 上编出的**真 Catalyst 原生 app**，不是 PlayCover 虚拟机、也不是 Harbor 包装。
> 窗口按视频真实比例自动贴合，由外部 Hammerspoon 模块驱动。
> 整理时间：2026-12-25

---

## 一、它是什么

| 项 | 值 |
|---|---|
| 上游工程 | `OOIUa/hongguo-ios`（第三方从零重写的非官方客户端，GPL-3.0） |
| 技术栈 | SwiftUI + AVFoundation，自带红果 API 签名与 CENC 解密 |
| 产物 | `/Applications/Hongguo.app`（arm64 原生，adhoc 签名） |
| Bundle ID | `com.ooiua.hongguo.ios` |
| 本地工程 | 本仓库根目录 |

选它的原因：它是一套完整的 SwiftUI 播放器，能直接开 Catalyst 编译；而 Harbor 那条路（把 iOS ipa 重打包成 Mac app）经三组对照实验证明**视频渲染 surface 不随窗口 resize 重建**，比例锁死竖屏后横屏内容看不到，已放弃。

---

## 二、编译与部署

### 环境
- Xcode 27.3（Build 27C47），macOS 27
- `xcrun --sdk maccatalyst` 查不到 SDK 属正常现象

### 编译
```bash
cd "<仓库根目录>"
xcodebuild -project Hongguo.xcodeproj -scheme Hongguo -configuration Release \
  -destination 'platform=macOS,arch=arm64,variant=Mac Catalyst' \
  -derivedDataPath /tmp/hg_dd ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```
产物：`/tmp/hg_dd/Build/Products/Release-maccatalyst/Hongguo.app`

### 部署
```bash
osascript -e 'tell application "Hongguo" to quit'
pkill -f "/Applications/Hongguo.app/Contents/MacOS/Hongguo"
rm -rf /Applications/Hongguo.app
cp -R /tmp/hg_dd/Build/Products/Release-maccatalyst/Hongguo.app /Applications/
open /Applications/Hongguo.app
```

### 开 Catalyst 的四处改动
`scripts/generate_project.py`（改完要重新生成 xcodeproj）：

| 设置 | 值 |
|---|---|
| `TARGETED_DEVICE_FAMILY` | `'1,2,6'` |
| `SUPPORTED_PLATFORMS` | 追加 `macosx` |
| `SUPPORTS_MACCATALYST` | `YES` |
| `MACOSX_DEPLOYMENT_TARGET` | `14.0` |

`Configuration/Release.json`：`minimumOSVersion` 17.0。

---

## 三、app 侧改动清单

| 文件 | 改了什么 | 为什么 |
|---|---|---|
| `Sources/Account/AccountDeviceIdentity.swift` | 钥匙串存取改为 `IOPlatformUUID + service` 做 HKDF-SHA256 派生（salt `hongguo-account-key-v1`，不落盘） | adhoc 签名的二进制拿不到钥匙串条目，原逻辑报 `errSecMissingEntitlement -34018`，表现就是「扫码/官网/短信都提示成功，但没登录」「账号加密密钥保存失败」 |
| `Sources/UI/PlayerSession.swift` | 新增 `enum PlayerBridge`：`activate` / `deactivate` / `clear(token:)` / `publish(_:token:)` | 把当前视频显示尺寸与「是否在播放页」暴露给外部 Hammerspoon，零成本读 |
| 同上 | 除 UserDefaults 外，同步写一份纯文本 `/tmp/hongguo-player.txt`，格式 `宽 高 是否在播放页` | `defaults read` 要 fork 子进程（约 8ms），0.3 秒轮一次会吃几个点 CPU；读文本文件不到 0.1ms |
| 同上 | `deactivate()`：无条件把 active 置否、token 作废 | 播放页有多条退出路径，任一条漏掉都会让 active 残留成 1，外部就会在首页也贴一次 |
| `Sources/UI/AppModel.swift` | `playback` 的 `didSet` 里 `playback == nil` 时调 `PlayerBridge.deactivate()`；`init()` 开头也调一次 | 兜住所有退出路径 + 上次异常退出留下的脏状态 |
| `Sources/UI/PlayerView.swift` | 4 个系统 `.sheet` 全换成自绘浮层 `PlayerPanelShell` | 桌面端 sheet 会盖住整个窗口、位置也突兀 |
| 同上 | `.statusBarHidden(true)` | 藏掉 Catalast 顶部的系统状态栏 |
| 同上 | 删掉 `PlayerSystemStatusView()`（横屏顶栏那个「时间 + 电池」胶囊） | 那是 app 自绘的组件，改 `statusBarHidden` 对它无效 |
| 同上 | 控制层：单击=暂停/播放、显隐交给悬停、暂停后常驻、淡入 0.14s / 淡出 0.20s；静止 2 秒隐藏 | 桌面端看视频不需要一排 iOS 控件常驻 |
| 同上 | 侧栏三个 iOS 按钮（亮度/锁定/音量）移除 | 桌面端有键盘和系统音量 |
| `Sources/UI/PlaybackSpeedControls.swift` 等 | 浮层底色统一 `[0x543830 0.88, 0x211A20 0.94]`（topLeading→bottomTrailing），三层阴影 `black 0.70/r2/y1`、`0.55/r14/y7`、`0.40/r34/y17` 配 `.compositingGroup()`，不加模糊、不加描边、弹窗时视频完全不变 | 用户否掉了模糊、降 opacity 变灰、描边三种方案 |
| `Sources/UI/DiscoveryViews.swift` | 滚轮翻页加阈值 + 冷却：首页 4→20 / 0.45s，播放页 28→48 / 0.45s | 一格滚轮原来跳 2 个视频 |
| `Sources/App/HongguoApp.swift` | `播放控制` 菜单：⌥↑ / ⌥↓ 换集、⌥← / ⌥→ 轻点 3 秒 / 按住 10 秒、⌥Space 暂停、⌘D 收藏 | Catalyst 上裸方向键、裸空格拿不到，必须带修饰键 |

---

## 四、Hammerspoon 模块

**文件**：`hammerspoon/hongguo-aspect.lua`（约 300 行）
**注册**：`~/.hammerspoon/init.lua` 的 `MODULE_NAMES` 里加 `"hongguo-aspect"`

### 桥接协议
app 写 `/tmp/hongguo-player.txt`：

```
1920 1080 1     ← 宽 高 是否在播放页
0 0 0           ← 不在播放页（退出播放页、切季、app 启动时都压回这个值）
```

模块用 `io.open` 读，0.3 秒一次，几乎零成本。

### 热键

| 键 | 作用 |
|---|---|
| `⌘⇧K` | 立刻按当前画面比例贴合 |
| `⌘⇧Y` | 窗口面积 ×1.2（横向居中、纵向不动） |
| `⌘⇧X` | 窗口面积 ÷1.2 |
| `⌥⌘R` | 还原到上次手动贴合前的尺寸 |
| `⌥⌘A` | 自动贴合开关 |

键位选择依据：HS 里 `⌘⇧` 已占 F/L/R/S/T/W/X/Y；系统与 Finder 占用 A/C/D/G/H/I/N/O/U，P 是命令面板、Z 重做、Q 注销、V 无格式粘贴、B 在 IDE 里是编译——只剩 K。

### 规则

- **只有播放页贴**：跟视频真实比例（横版 16:9、竖版 9:16 都认）
- **首页 / 我的 / 搜索 / 剧集详情一律不碰窗口**：首页是竖向铺满的沉浸式信息流，换成 16:9 会把标题、按钮和画面一起压变形
- **只缩不放大**：以当前窗口为上限，改动幅度最小，不撑满屏幕
- **摆放**：横向居中到窗口所在那块屏（按窗口中心点判屏），纵向留在原位，越界才收回来
- **触发**：进播放页即贴；手动拖完窗口停稳 0.5 秒再贴；同一剧切上一集/下一集不触发（比例没变）
- 撞到 Catalyst 物理最小尺寸时（宽 500 / 高约 310），从最小边反推另一边，比例不破

---

## 五、踩过的坑（结论）

| 坑 | 结论 |
|---|---|
| Harbor 把 ipa 转 Mac app 后窗口 resize 视频不重排 | 渲染 surface 不随窗口重建，横屏内容永远看不到 → 放弃这条路 |
| Catalyst 上裸方向键、裸空格 | 拿不到事件，必须带修饰键 |
| `#if os(iOS)` 与 `#if targetEnvironment(macCatalyst)` | 在 Catalyst 下**都为 true**，条件编译要特别注意 |
| Mac Catalyst 不能用 AppKit | `canImport(AppKit)` 是 true，但 `NSEvent` 不可用 |
| adhoc 签名用钥匙串 | `errSecMissingEntitlement -34018`，必须改成不依赖钥匙串的派生方案 |
| 用 AX 遍历判断「是否在播放页」 | 每次跨进程读几十个节点，0.4 秒一次把 Hammerspoon 拖到 20% CPU，主线程被占满后 **eventtap 处理不了鼠标事件，鼠标左键和触控板左键像失灵**。现在改成读文本文件，CPU 0.7~0.9% |
| `defaults read` 当轮询源 | 每次 fork 一个子进程约 8ms，高频轮询同样吃不消 → 改读纯文本 |
| 只信 app 写的 active 标志 | 播放页关掉后曾残留成 1，首页被误贴；现在退出路径 + 启动都强制压回 0 |
| AX 树读不到视频层尺寸 | `视频画面` 元素的 frame 恒等于内容区，读不到真实画面比例 → 只能由 app 自己报 |
| 截屏逐像素找黑边 | 暗调场景整列亮度 13–45，分不开 |
| SwiftUI Material 想要强度参数 | 没有；Metal 模糊库（Glur / Variablur）采不到 AVPlayerLayer 像素 |
| `hs.hotkey` 动态 bind/unbind | eventtap 重建瞬间丢键，连按三次只响应两次 → 改成静态绑定 + 回调里判 `isFrontmost` |

---

## 六、验收清单

- [x] 扫码 / 官网 / 短信三种登录都成功
- [x] 播放页按视频真实比例贴合，横竖版都对
- [x] 贴合 / 缩放后横向居中到所在屏，纵向不动
- [x] 首页、我的、搜索不碰窗口
- [x] 播放页顶部无「时间 + 电池」
- [x] 浮层点外部关闭、按角落弹出、底色统一、三层阴影
- [x] 滚轮一格只翻一个视频
- [x] Hammerspoon 空转 CPU < 1%

---

## 七、常用命令

```bash
# 看 app 当前报的画面尺寸与是否在播放页
cat /tmp/hongguo-player.txt

# 手动看窗口位置尺寸
osascript -e 'tell application "System Events" to tell process "Hongguo" to get {position, size} of window 1'

# Hammerspoon 语法检查
hs -c "local f,e = loadfile('~/.hammerspoon/modules/hongguo-aspect.lua'); print(f and 'SYNTAX OK' or ('ERR: '..tostring(e)))"

# 重启 Hammerspoon
pkill -x Hammerspoon; sleep 2; open -a Hammerspoon

# 测热键前先把 app 激活，否则前台被别的应用占住会误判"热键没反应"
osascript -e 'tell application "Hongguo" to activate'
```
