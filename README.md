<p align="center">
  <img src="distribution/icon.png" width="112" alt="有个果 logo">
</p>

<h1 align="center">有个果 · Mac 版</h1>

<p align="center"><strong>为桌面提供更好体验。</strong></p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--only-blue" alt="License"></a>
  <a href="#mac-版特性"><img src="https://img.shields.io/badge/macOS-14.0%2B%20Catalyst-000000?logo=apple&logoColor=white" alt="macOS"></a>
  <a href="https://github.com/OOIUa/hongguo-ios"><img src="https://img.shields.io/badge/upstream-OOIUa%2Fhongguo--ios-F15A2B" alt="Upstream"></a>
</p>

<p align="center">
  <a href="#mac-版特性">Mac 版特性</a> · <a href="#构建mac">构建</a> · <a href="#hammerspoon-模块可选">Hammerspoon 模块</a> · <a href="#功能一览">功能一览</a> · <a href="#快速上手">快速上手</a>
</p>

> **声明**：本项目是第三方非官方客户端，与红果短剧官方无关，未获官方授权或认可。仓库与发布物**只包含客户端代码，不包含任何视频文件或视频内容**，播放内容均实时来自公开网络接口；仅供学习与技术交流，请勿用于商业用途。按 GPL-3.0-only 分发，基于 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios) 修改（修改清单与日期见 [docs/mac-catalyst.md](docs/mac-catalyst.md) 与 git 历史）。

## Mac 版特性

本仓库是 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios)（iOS 原生客户端，GPL-3.0-only）的 **桌面优化版**，是直接以 Catalyst 编出的 arm64 原生 Mac app。为桌面体验重做了多处样式与布局（侧边栏、控制层、浮层、设置窗口等）。

| 项           | 内容                                                                                                                                              |
| ----------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| 最低系统 | macOS 14.0（Catalyst），Bundle ID `com.ooiua.hongguo.ios`，ad hoc 签名（未公证）：首次打开请「右键 → 打开」；若提示无法验证，到「系统设置 → 隐私与安全性 → 仍要打开」 |
| 侧边栏 | 桌面端左侧边栏替代底部标签栏：推荐、内容、发现、片单、我的；支持折叠（⌘\） |
| 播放模式        | 传统模式：推荐页内嵌播放；沉浸模式：无边框播放                                                                                                                         |
| 播放页窗口比例     | 仅沉浸播放页由可选 Hammerspoon 模块按视频真实画面比例自动贴合（进入时只缩不放大；手动拖窗口按改动的宽 / 高等比贴合，宽高同时改以宽为主）；设置 → 通用 → 播放提供「自动贴合」「自动居中」独立开关                                     |
| 控制层（桌面体验优化） | 单击播放 / 暂停、悬停显隐、暂停常驻、静止隐藏；底栏含上一集 / 播放 / 下一集、弹幕、倍速、选集、沉浸 / 传统切换、缩小 / 放大窗口（×0.8 / ×1.2）、全屏；顶栏含置顶、定时徽章、更多设置                                         |
| 浮层（桌面体验优化）  | 自绘浮窗：更多设置内联展开定时关闭 / 清晰度 / 下载 / 弹幕设置 / 投屏（DLNA）、小窗播放；倍速双样式（传统 / 刻度）；剧集详情、剧评与评论抽屉                                                                 |
| 自定义主题色      | 深色 / 浅色外观可分别设置主题色：色板 + HSV 取色面板（色相 / 饱和度 / 明度滑条与 #RRGGBB 输入），实时预览                                                                               |
| 快捷键         | 设置 → 快捷键可自定义（支持恢复默认）：上一集 ⌥↑、下一集 ⌥↓、快退 / 快进 3 秒 ⌥← / ⌥→、暂停 / 播放 ⌥Space、收藏本集 ⌘D、播放当前视频 ⌘↩、置顶 ⇧⌘P、全屏 ⌃⌘F、放大 ⌘=、缩小 ⌘-、沉浸 / 传统切换 ⇧⌘T、打开设置 ⌘,、侧边栏 ⌘\\ |
| 设置窗口 | 独立设置窗口（⌘,）：账号、通用、快捷键、统计、下载、存储、关于；选项以「示意图 + 名称」预览卡片呈现（外观、播放模式、清晰度、倍速浮窗样式等），选中项主题色高亮 |
| 图标          | 自绘低多边形山楂图标                                                                                                                                      |

## 构建（Mac）

需要 macOS 27 与 Xcode 27.x（验证用 Xcode 27.3 / Build 27C47）。无外部依赖，无签名证书，产物为本机可运行的 ad hoc app。

```sh
cd hongguo-mac
python3 scripts/generate_project.py
xcodebuild -project Hongguo.xcodeproj -scheme Hongguo -configuration Release \
  -destination 'platform=macOS,arch=arm64,variant=Mac Catalyst' \
  -derivedDataPath /tmp/hg_dd ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
  'OTHER_SWIFT_FLAGS=$(inherited) -disable-sandbox' build
cp -R "/tmp/hg_dd/Build/Products/Release-maccatalyst/有个果.app" /Applications/
open "/Applications/有个果.app"
```

`-disable-sandbox` 只在沙盒受限环境里编译 Swift 宏插件时才需要，普通终端可去掉。首次打开可能需要「右键 → 打开」。版本号、build 与更新说明统一在 `Configuration/Release.json` 维护，工程由 `scripts/generate_project.py` 生成。

## Hammerspoon 模块（可选）

不安装 Hammerspoon 也能正常使用，只是沉浸模式下窗口无法自动按画面比例调整大小。启用自动贴合 / 自动居中需要两样东西，缺一不可：

1. **Hammerspoon 本体**：`hongguo-aspect.lua` 是 Hammerspoon 的模块，必须由 Hammerspoon 运行；只把 Lua 文件放进文件夹不会生效。
2. **修改 `~/.hammerspoon/init.lua`**：Hammerspoon 启动时只执行 `init.lua` 里的配置，没在其中加载的模块不会运行。

启用后：

- 仅**沉浸播放页**会按视频真实画面比例自动调整窗口大小，横竖版画面都能贴合、减少黑边（进入时只缩不放大；手动调整窗口时按改动的那一边等比贴合——拖宽按宽、拖高按高，宽高同时改以宽为主）；**推荐页与传统模式在任何情况下都不会自动修改窗口大小和比例**，启动时推荐页为 16:9 窗口；
- 设置 → 通用 → 播放 里新增「自动贴合」开关（在「自动居中」上方）：关闭后沉浸播放页也不再自动调整窗口大小；「自动居中」开启时，进入沉浸播放页（或手动调整窗口大小）后窗口会居中一次，关闭则不居中。贴合居中完成后窗口可自由移动，不再被拉回；纯移动窗口也不会触发贴合。

### 第一步：安装 Hammerspoon

1. 打开 Hammerspoon 官网 <https://www.hammerspoon.org/> 点击 **Download**；或从 GitHub Releases 下载最新版：<https://github.com/Hammerspoon/hammerspoon/releases/latest>（下载 `Hammerspoon-x.x.x.zip`）。
2. 解压后把 `Hammerspoon.app` 拖进「应用程序」文件夹，双击启动。
3. 首次启动按提示授权：打开「系统设置 → 隐私与安全性 → 辅助功能」，勾选 Hammerspoon；如弹出「输入监控」授权也一并允许。

### 第二步：把 Lua 模块放到 `~/.hammerspoon/modules/`

1. 下载脚本：[hammerspoon/hongguo-aspect.lua](https://github.com/keance1/hongguo-mac/blob/main/hammerspoon/hongguo-aspect.lua)，打开后点右上角 **Raw** / **Download raw file**，保存为 `hongguo-aspect.lua`。
2. 在 Finder 按 `⌘⇧G`（前往文件夹），输入 `~/.hammerspoon` 回车；如果这个文件夹或里面的 `modules` 文件夹不存在就新建。把 `hongguo-aspect.lua` 放进 `~/.hammerspoon/modules/`，最终路径应为 `~/.hammerspoon/modules/hongguo-aspect.lua`（注意文件名不要变成 `hongguo-aspect.lua.txt`）。

也可以在终端一步完成（可靠下载地址为仓库的 raw 链接）：

```bash
mkdir -p ~/.hammerspoon/modules
curl -L -o ~/.hammerspoon/modules/hongguo-aspect.lua \
  https://raw.githubusercontent.com/keance1/hongguo-mac/main/hammerspoon/hongguo-aspect.lua
```

### 第三步：修改 `init.lua` 加载模块（必须）

1. 在 Finder 按 `⌘⇧G` 输入 `~/.hammerspoon` 回车，找到 `init.lua`。第一次启动 Hammerspoon 会自动生成它；如果没有，就新建一个纯文本文件命名为 `init.lua`。
2. 用「文本编辑」打开（右键 → 打开方式 → 文本编辑；若菜单里没有，先「格式 → 制作纯文本」）。
3. 看文件里有没有 `MODULE_NAMES = { ... }`：
   - **已有** `MODULE_NAMES` 列表：只把 `"hongguo-aspect"` 加进列表（不要重复定义第二个 `MODULE_NAMES`），例如：
     ```lua
     local MODULE_NAMES = { "你的其他模块", "hongguo-aspect" }
     ```
   - **文件是空的或没有** `MODULE_NAMES`：在文件末尾加入下面整段：
     ```lua
     local MODULE_NAMES = { "hongguo-aspect" }
     for _, name in ipairs(MODULE_NAMES) do
       require("modules." .. name)
     end
     ```
4. 保存文件（⌘S）。

### 第四步：重载并验证

1. 点屏幕顶部菜单栏的 Hammerspoon 图标 → **Reload Config**；或终端执行 `open -a Hammerspoon` 重新打开。
2. 打开有个果，进入任意剧集的沉浸播放页：窗口应自动贴合视频画面比例；按 `⌘⇧K` 可手动贴合。
3. 没反应时依次检查：
   - 已勾选「系统设置 → 隐私与安全性 → 辅助功能」里的 Hammerspoon；
   - 文件确实在 `~/.hammerspoon/modules/hongguo-aspect.lua`，且 `~/.hammerspoon/init.lua` 已保存并包含 `"hongguo-aspect"`；
   - 点菜单栏 Hammerspoon 图标 → **Console**，看是否出现 `[init] 加载失败 hongguo-aspect` 之类的 Lua 报错（多半是 `init.lua` 里多写或漏写了括号、引号）；
   - 修改 `init.lua` 后需要再次 **Reload Config** 才生效；只在推荐页不会贴合，要进入播放页。

| 热键            | 作用                               |
| ------------- | -------------------------------- |
| `⌘⇧K`         | 立刻按当前画面比例贴合                      |
| `⌘⇧Y` / `⌘⇧X` | 窗口面积 ×1.2 / ÷1.2（保比例、居中、顶到最小尺寸停） |
| `⌥⌘R`         | 还原到上次贴合前的尺寸                      |
| `⌥⌘A`         | 自动贴合开关                           |

app 把当前视频画面尺寸写到 `/tmp/hongguo-player.txt`（`宽 高 是否在播放页`），模块每 0.3 秒读一次，几乎零开销；只在沉浸播放页生效，用户调整窗口大小停稳 0.5 秒后复贴，仅移动窗口不动作。设置里的「自动贴合」「自动居中」开关分别写入 `/tmp/hongguo-autofit.txt`、`/tmp/hongguo-autocenter.txt`（`1` 开 / `0` 关）。

## 功能一览

| 功能    | 说明                                                                                                             |
| ----- | -------------------------------------------------------------------------------------------------------------- |
| 推荐与发现 | 推荐页按观看历史试看，沉浸模式一屏一部、上下切换；发现页支持短剧 / 漫剧 / AI 剧分类、筛选与搜索；榜单含剧评分与演员榜                                                |
| 播放模式  | 传统模式在推荐页内嵌播放，不改变窗口；沉浸模式全屏播放，配合 Hammerspoon 按画面比例自动贴合；播放中可在控制层或快捷键切换                                            |
| 剧集详情  | 海报、热度 / 收藏 / 剧评数据、简介、正倒序选集、多季切换、相关作品、剧评与预约；详情浮窗在播放页内直接展开                                                       |
| 播放控制层 | 上一集 / 播放暂停 / 下一集、弹幕、倍速（0.5×–3×，0.01× 微调，传统 / 刻度两种浮窗样式）、选集、沉浸 / 传统切换、缩小 / 放大窗口、全屏、置顶窗口、定时关闭、小窗播放；静止自动隐藏，悬停显隐可配置 |
| 更多设置  | 浮窗内直接展开定时关闭、清晰度（自动 / 480p / 720p / 1080p）、下载选集、弹幕设置（开关、合并相同弹幕、显示样式、屏蔽词）、DLNA 投屏，无整页子页面                         |
| 播放体验  | 边下边播与分块缓存、无缝自动连播、下一集预加载、临时错误 3 / 6 / 12 秒自动恢复、手动小窗（画中画）、长按临时加速、滚轮翻页带阈值与冷却                                      |
| 弹幕与评论 | 官方表情与文字混排，可调密度、覆盖范围、字号、透明度、速度与屏蔽词；首页试看与正片可边看边读评论，横屏侧边抽屉、竖屏底部抽屉                                                 |
| 下载与投屏 | 更多设置内联选集与清晰度并加入下载队列；设置 → 下载 管理离线剧集；DLNA 电视投屏内联面板（同一局域网）                                                        |
| 片单与记录 | 「我的」页含继续观看、收藏、观看历史、新剧上新与预约；本机收藏 / 历史与账号数据合并展示，账号写入回读核对                                                         |
| 统计    | 设置 → 统计：今日、本周、连续观看天数、近 730 天时长、观看热力图（近 16 周）与观剧小结；数据仅存本机，可单独清空                                                 |
| 设置窗口  | 独立窗口（⌘,）：账号、通用（外观 / 播放 / 清晰度 / 倍速 / 弹幕 / 预约提醒）、快捷键、统计、下载、存储、关于；支持清理缓存、检查更新与导出安装包                               |
| 账号    | 手机验证码 / 扫码登录（同窗口登录卡片，支持 + / 00 国际号码）；也可从「我的」页标题右侧「登录」进入；凭据加密存本机，未登录可匿名使用                                       |

## 快速上手

1. 首次打开即可直接使用；想同步收藏、历史与预约时，点「我的」标题右侧「登录」或到 设置 → 账号 登录红果账号（手机验证码 / 扫码）。
2. 在推荐页点剧集即可播放：传统模式在推荐页内嵌播放，沉浸模式进入全屏播放页。
3. 播放中单击画面呼出控制层；底部按钮切换集数、倍速、弹幕与选集；「更多设置」里展开定时关闭、清晰度、下载、弹幕设置与投屏。
4. 按 ⌘, 打开设置窗口：调整浅色 / 深色外观与主题色、选择播放模式、配置默认清晰度 / 倍速 / 弹幕、管理快捷键、查看统计与清理缓存。
5. 沉浸模式需要自动贴合窗口时，按「Hammerspoon 模块」安装对应 Lua 模块；不需要时在 设置 → 通用 → 播放 关闭「自动贴合」即可。

## 当前版本边界

- 支持 HTTP 分段读取的普通 MP4 与全样本 CENC 视频，按需下载并解密；碎片化 MP4、子样本或模式加密暂不支持。
- 当前集的完整分块校验后缓存，退出时保留已完成分块并取消未完成的请求；下一集预加载默认开启。
- 只在前台播放（小窗除外）。
- 本机收藏与历史各最多 200 部，与账号数据分开管理；账号历史读取最近 50 部，预约读取 20 部，不提供完整的云端备份。
- 推荐、真人剧、漫剧、AI 剧各频道分别记住最近作品用于去重；匿名与不同账号分别保存，不上传推荐浏览记录。
- 本机片单读取失败时保留原文件并暂停写入；账号收藏响应不确定时保留「待核对」状态，不会自动重发。
- 云进度上报需主动开启，只上报开启后实际观看的内容，待发送记录按账号隔离并加密保存。

## 验证

离线测试：

```sh
bash scripts/test-account-rules.sh
bash scripts/test-library.sh
bash scripts/test-watch-stats.sh
bash scripts/test-network.sh
bash scripts/test-media.sh
bash scripts/test-progressive.sh
bash scripts/test-catalog-loader.sh
bash scripts/test-player-session.sh
bash scripts/test-recent-frames.sh
bash scripts/test-level-controls.sh
bash scripts/test-updates.sh
bash scripts/test-offline-archive.sh
bash scripts/test-tv-transport.sh
bash scripts/test-reservation-recovery.sh
```

实网测试会访问内容源并下载视频，需要显式加 `--live`：

```sh
bash scripts/test-network-live.sh --live
bash scripts/test-media-live.sh --live
bash scripts/test-progressive-live.sh --live
```

测试不需要本人账号，也不会打印设备身份、Cookie、媒体密钥或完整媒体 URL。各版本的验证记录与尚未验证的部分见 [VALIDATION.md](VALIDATION.md)。

## 发布

发布流程见 [RELEASING.md](RELEASING.md)。Mac 分支产物为 `yougeguo-macOS-<version>-<build>.zip` 与 `.dmg`（ad hoc 签名，未公证；应用名「有个果」，应用包 `有个果.app`，可执行文件 `yougeguo`），更新清单为 `distribution/update.json`；不提供 iOS 无签名 IPA 与全能签软件源。

## 开源与来源

最初移植自 [OOIUa/hongguo-android](https://github.com/OOIUa/hongguo-android) 0.7.5（`72d5531`），此后随 Android 版本同步功能。应用图标与应用内标识来自 Android 0.7.8（`69c1d5a`）的矢量素材，重新生成方式见 [Branding/README.md](Branding/README.md)。

本仓库 `keance1/hongguo-mac` 是基于上游的 Mac Catalyst 修改版，修改部分同样按 GPL-3.0-only 分发，保留上游许可证、原作者通知与第三方声明；修改说明与日期见 [docs/mac-catalyst.md](docs/mac-catalyst.md)。不提供任何明示或暗示担保。

项目按 GPL-3.0-only 分发，许可证和原作者通知保留在 `Resources/`。签名算法来自 `jackotom/hongguo-drama` 的开源实现，在本机由 JavaScriptCore 执行；设备注册、账号与媒体处理参考 Android 版及其列出的 GPL / MIT 来源。详见 `Resources/ThirdPartyNotices.txt`、`Sources/Networking/PureSign.js` 与各源文件注释。对应源码见本仓库及各 Release 对应 tag。

## Star History

[  
&#x20; \<picture>  
&#x20;   \<source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=keance1/hongguo-mac\&type=Date\&theme=dark" />  
&#x20;   \<source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=keance1/hongguo-mac\&type=Date" />  
&#x20;   \<img alt="Star History Chart" src="https://api.star-history.com/svg?repos=keance1/hongguo-mac\&type=Date" />  
&#x20; \</picture>  
](https://www.star-history.com/#keance1/hongguo-mac\&Date)
