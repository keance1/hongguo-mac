<div align="center">

<img src="distribution/icon.png" width="112" alt="有个果 logo">

# 有个果 · Mac 版

**把红果短剧搬进 Mac：原生 SwiftUI + AVFoundation 的 Mac Catalyst 桌面客户端。**

[![License](https://img.shields.io/badge/License-GPL--3.0--only-blue)](LICENSE) [![macOS](https://img.shields.io/badge/macOS-14.0%2B%20Catalyst-000000?logo=apple&logoColor=white)](#mac-版特性) [![Upstream](https://img.shields.io/badge/upstream-OOIUa%2Fhongguo--ios-F15A2B)](https://github.com/OOIUa/hongguo-ios)

[Mac 版特性](#mac-版特性) · [构建](#构建mac) · [Hammerspoon 模块](#hammerspoon-模块可选) · [功能一览](#功能一览)

</div>

> **声明**：本项目是第三方非官方客户端，与红果短剧官方无关，未获官方授权或认可。仓库与发布物**只包含客户端代码，不包含任何视频文件或视频内容**，播放内容均实时来自公开网络接口；仅供学习与技术交流，请勿用于商业用途。按 GPL-3.0-only 分发，基于 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios) 修改（修改清单与日期见 [docs/mac-catalyst.md](docs/mac-catalyst.md) 与 git 历史）。

## Mac 版特性

本仓库是 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios)（iOS 原生客户端，GPL-3.0-only）的 **Mac Catalyst 修改版**，不是 PlayCover 虚拟机、也不是 Harbor 包装壳，是直接以 Catalyst 编出的 arm64 原生 Mac app。

| 项 | 内容 |
| --- | --- |
| 最低系统 | macOS 14.0（Catalyst），Bundle ID `com.ooiua.hongguo.ios`，ad hoc 签名 |
| 播放页窗口比例 | 播放页按视频真实比例自动贴合（横竖版都认），其他页面不执行；由可选 Hammerspoon 模块驱动 |
| 控制层 | 单击播放/暂停、悬停显隐、暂停常驻、静止 2 秒隐藏；移除亮度/锁定/音量侧栏与 iOS 状态栏 |
| 浮层 | 系统 sheet 改为自绘浮层（角落弹出、统一底色 + 三层阴影，视频不模糊） |
| 播放控制 | 「播放控制」菜单：⌥↑/⌥↓ 换集、⌥←/⌥→ 快退/快进（轻点 3 秒、按住 10 秒）、⌥Space 暂停、Esc 返回首页（可配合 Google 遥控器使用） |
| 滚轮翻页 | 加阈值与冷却（首页 4→20 / 0.45s，播放页 28→48 / 0.45s），一格不连跳多个视频 |
| 账号 | ad hoc 签名下钥匙串不可用，设备密钥改由 `IOPlatformUUID` + HKDF-SHA256 派生（不落盘） |
| 设置窗口 | 独立设置窗口（⌘,）：账号、通用、快捷键、统计、下载、存储、关于；重复打开自动前置，主窗口关闭时一并关闭 |
| 快捷键 | 置顶 ⇧⌘P、全屏 ⌃⌘F、放大 ⌘=、缩小 ⌘-、沉浸 / 传统模式切换 ⇧⌘T，可在设置 → 快捷键自定义 |
| 图标 | 自绘低多边形山楂图标 |

## 构建（Mac）

需要 macOS 27 与 Xcode 27.x（验证用 Xcode 27.3 / Build 27C47）。无外部依赖，无签名证书，产物为本机可运行的 ad hoc app。

```sh
cd hongguo-mac
python3 scripts/generate_project.py
xcodebuild -project Hongguo.xcodeproj -scheme Hongguo -configuration Release \
  -destination 'platform=macOS,arch=arm64,variant=Mac Catalyst' \
  -derivedDataPath /tmp/hg_dd ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
  'OTHER_SWIFT_FLAGS=$(inherited) -disable-sandbox' build
cp -R /tmp/hg_dd/Build/Products/Release-maccatalyst/Hongguo.app /Applications/
open /Applications/Hongguo.app
```

`-disable-sandbox` 只在沙盒受限环境里编译 Swift 宏插件时才需要，普通终端可去掉。首次打开可能需要「右键 → 打开」。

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

| 热键 | 作用 |
| --- | --- |
| `⌘⇧K` | 立刻按当前画面比例贴合 |
| `⌘⇧Y` / `⌘⇧X` | 窗口面积 ×1.2 / ÷1.2（保比例、居中、顶到最小尺寸停） |
| `⌥⌘R` | 还原到上次贴合前的尺寸 |
| `⌥⌘A` | 自动贴合开关 |

app 把当前视频画面尺寸写到 `/tmp/hongguo-player.txt`（`宽 高 是否在播放页`），模块每 0.3 秒读一次，几乎零开销；只在播放页生效，用户调整窗口大小停稳 0.5 秒后复贴，仅移动窗口不动作。设置里的「自动贴合」「自动居中」开关分别写入 `/tmp/hongguo-autofit.txt`、`/tmp/hongguo-autocenter.txt`（`1` 开 / `0` 关）。

## 功能一览

*（本节文字沿用自上游 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios) 的 README，GPL-3.0-only；Mac 版差异见「Mac 版特性」）*

| 功能 | 说明 |
| --- | --- |
| 首页与推荐 | 首页提供「真人剧」「漫剧」「推荐」三个频道，默认打开推荐。支持本机最近观看一键续播。沉浸暗场首页按观看历史试看，回滑恢复画面和进度，点剧名直达详情。首页下一部预加载默认开启，可在播放设置中关闭 |
| 试看画幅 | 播放设置中的「首页画幅」可选自动适配、完整显示或等比铺满。默认自动适配，竖屏裁切超过 12% 时显示完整画面。正片画幅可在播放器「更多」中单独选择 |
| 发现与搜索 | 左右滑动切换短剧、漫剧和 AI 剧，标题原地缩放。支持按条件筛选、按剧名或关键词搜索 |
| 榜单与剧评 | 首页和榜单有评分时显示剧评分。演员榜可切换剧星榜、星光榜，点演员即可搜索作品。详情可查看分类标签、演员和剧评，点制作方可浏览其其他作品 |
| 剧集详情 | 柔焦头图、左侧完整竖版海报（支持点开看原图）与右侧热度/收藏/剧评数据卡、简介、支持正/倒序切换的选集、相关作品与预约。宽屏并排显示资料与选集，旋转时保留选集位置 |
| 创作者合集 | 搜索合集名称即可打开完整选集。收藏和历史保留合集名称，播放进度按分集记录 |
| 多季选集 | 在详情、播放器和片单的选集面板切换已上线的剧季。开启自动连播后，首页试看和正片播完末集时可按下一季的进度续播。待上线的季可预约，无法确认相邻季号时不会自动跳季 |
| 本机预约 | 未登录时可在预约榜、详情或选季面板预约。登录后合并查看本机与云端预约，各自独立取消。片单概览的「预约已上线」汇总已可观看的预约 |
| 竖屏播放 | 顶部点剧名查看详情，底部可选集、开关弹幕和调倍速。原始比例下用模糊背景填充上下留白 |
| 画面比例 | 在「更多」切换原始比例、等比铺满或拉伸填充。拉伸会保留完整画面，人物比例可能变化。评论和画中画保留原始比例 |
| 下载管理 | 从详情页或播放页「更多设置 → 下载」选择集数和清晰度（可内联展开），在设置 → 下载 播放、重试或删除 |
| 电视投屏 | 播放页「更多」提供 AirPlay 入口和 DLNA 电视控制。投屏期间请保持应用在前台 |
| 边下边播 | 读取视频索引后即可起播，不等整集下完；拖动时按需补齐目标片段，已校验的分块缓存复用 |
| 播放手势 | 轻点显示或隐藏控件；双击任意位置暂停或继续；长按临时加速（至少 2×），长按后左右拖动调整进度；竖屏上下滑动切集；双指外拉清屏 |
| 横屏手势 | 默认左侧上下滑动调亮度、右侧调音量，左右滑动调进度。轻点画面可查看时间和电量 |
| 播放控制 | 清晰度切换与默认清晰度设置（自动 / 480p / 720p / 1080p，缺档就近回退）、选集面板、无缝自动连播、可选下一集预加载。点击顶部剧名打开详情 |
| 播放倍速 | 0.5× 到 3× 无级调节，支持 0.01× 微调和五个常用倍速。拖动时实时预览，松手保存。设置 → 通用 → 倍速 可选倍速浮窗样式（刻度 / 传统） |
| 播放恢复 | 在线播放遇到临时错误时，按 3、6、12 秒依次尝试恢复。可立即重试或取消。手动暂停、退出播放、定时暂停后停止重试 |
| 分集评论 | 首页试看和正片均可边看边读评论。竖屏从底部展开，横屏从右侧展开，轻点视频收起 |
| 播放弹幕 | 支持官方表情与文字混排，可调密度、覆盖范围、字号、透明度与速度。20 赞起展示高赞角标。默认将 3 秒内的相同弹幕合并为一条并显示次数，可在弹幕设置中关闭 |
| 全屏与小窗 | 播放页支持手动小窗（更多设置右上角或快捷键）；控制层底栏提供缩小 / 放大窗口、全屏与置顶按钮 |
| 片单与历史 | 登录后按剧集合并展示本机与当前账号的收藏和历史。单集看完可从下一集续看，末集标记为已看完。在片单中移除历史只影响这台设备 |
| 观看统计 | 设置 → 统计：今日、本周、连续观看天数与近 730 天时长；观看热力图按近 16 周逐日着色（基线取有观看日期的中位数时长，样本不足 3 天按 10 / 30 / 60 分钟分档），可点选日期查看当天时长；观剧小结结合今日时长与基线比例、连续天数、本周累计与近 16 周活跃天数生成。首页试看、全屏播放和画中画均按实际观看时间计入，数据仅存本机，可单独清空 |
| 红果账号 | 设置 → 账号 → 账号状态卡片「登录」打开登录弹窗，支持手机验证码与扫码登录。可粘贴以 + 或 00 开头的国际号码，支持 18 个常用区号及自定义区号。账号收藏写入后回读核对，云进度上报默认关闭 |
| 界面风格 | 暖白精修、沉浸暗场、内容卡片三种布局，浅色、深色或跟随系统 |
| iPhone Duo | 用 iOS 27.1 以上 SDK 构建，展开后按内屏尺寸运行；海报网格随屏幕宽度增加列数 |

## 快速上手

*（本节文字沿用自上游 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios) 的 README，GPL-3.0-only；Mac 版差异见「Mac 版特性」）*

1. 从「首页」「发现」或搜索选剧，进入详情后选择集数开始播放。
2. 播放中轻点画面呼出控件，双击任意位置暂停或继续。长按临时加速到至少 2×，长按后左右拖动调整进度。
3. 退出播放器后，在首页或「我的」继续上次的集数与位置。
4. 按 ⌘, 打开设置窗口，按账号、通用（外观 / 播放 / 清晰度 / 倍速 / 弹幕 / 预约提醒）、快捷键、统计、下载、存储、关于分类；可切换主题色与外观模式、调整默认清晰度 / 倍速 / 弹幕、管理云同步、查看统计，以及清理视频、图片与更新安装包缓存。
5. 设置 → 账号 → 账号状态卡片的「登录」按钮打开登录弹窗（手机验证码 / 扫码登录）；云账号确认后才开放账号收藏、历史与预约。

### 下载、投屏与上线提醒

- 下载时请保持应用在前台。暂停后继续会重新下载当前集，已完成的分集保留。下载管理仅播放已保存的分集，左滑删除单集，也可删除整剧。下载文件独立于播放缓存，清理缓存不影响下载，卸载会移除本机文件。
- AirPlay 使用系统设备选择器，实际播放能力取决于设备和片源。使用 DLNA 时请将电视和手机接入同一个可信局域网，开启电视的 DLNA 接收功能。下载的剧集也可投屏，控制页可以暂停、调进度、切集和结束投屏。
- 自动搜索 DLNA 设备需要本地网络权限和最终签名支持的[组播权限](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy#Multicast-operations)。搜索不到时，可输入同一子网内电视提供的 HTTP 设备描述地址。只向选定设备提供当前集的临时局域网 HTTP 地址，切集或结束投屏后旧地址失效。请保持投屏控制页在前台。
- 「我的 → 我的预约」可开启本机预约上线提醒。允许通知后，应用打开或回到前台时检查排期，核实正片已上线才会通知。应用关闭时不定时轮询，本机预约不会自动上传。
- 账号暂时无法读取时会保留原资料，可手动重试。网络恢复后会重新验证之前因断网验证失败的账号。观看进度上报开关按账号保存。

## 当前版本边界

*（本节文字沿用自上游 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios) 的 README，GPL-3.0-only；Mac 版差异见「Mac 版特性」）*

- 支持 HTTP 分段读取的普通 MP4 与全样本 CENC 视频，按需下载并解密；索引位于文件尾部也能先读索引再起播。碎片化 MP4、子样本或模式加密暂不支持。
- 当前集的完整分块校验后缓存，退出时保留已完成分块并取消未完成的请求。下一集预加载默认开启（可在播放设置中关闭）：边下边播期间在当前集起播后提前解析下一集索引并预热开头两个分块，手动上滑可直接复用，临近结尾且开启自动连播时自动入队衔接。
- 只在前台播放（小窗除外）。三种风格按 iOS 原生控件适配，共用同一个播放器。
- 本机收藏与历史各最多 200 部，与账号数据分开管理。账号历史读取最近 50 部，预约读取 20 部，收藏展示已读取的批次；不提供完整的云端备份。
- 推荐、真人剧、漫剧三个频道各自记住最近 540 部作品，刷新或重开应用后继续去重；匿名与不同账号分别保存，不上传推荐浏览记录。超过窗口的旧作品仍可能再次出现。
- 本机片单读取失败时保留原文件并暂停写入，可在片单页面重试读取，避免空记录覆盖原数据。
- 账号收藏响应不确定时保留「待核对」状态，不会自动重发收藏请求。
- 云进度上报需主动开启，只上报开启后实际观看的内容，待发送记录按账号隔离并加密保存。

## 源码构建（上游 iOS）

需要完整 Xcode 及 **iOS 27.1 或更新的 SDK**（`Configuration/Release.json` 的 `minimumBuildSDK`），旧 SDK 构建的包在 iPhone Duo 展开后会按普通 iPhone 尺寸加黑边显示，构建脚本会直接拒绝。部署最低版本 iOS 16.0，无外部 Swift Package 依赖。

```sh
bash scripts/build-unsigned.sh
```

脚本会生成 Xcode 工程、编译 Release 设备目标（关闭代码签名）、打包标准 `Payload/Hongguo.app` 结构，并把 IPA 和 SHA-256 输出到 `dist/`。

在 Xcode 中开发：

```sh
python3 scripts/generate_project.py
open Hongguo.xcodeproj
```

版本号、build、最低系统与更新说明统一在 `Configuration/Release.json` 维护，工程由脚本从中生成。

## 验证

*（本节文字沿用自上游 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios) 的 README，GPL-3.0-only；Mac 版差异见「Mac 版特性」）*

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
python3 scripts/test-feeds.py
```

实网测试会访问内容源并下载视频，需要显式加 `--live`：

```sh
bash scripts/test-network-live.sh --live
bash scripts/test-media-live.sh --live
bash scripts/test-progressive-live.sh --live
```

测试不需要本人账号，也不会打印设备身份、Cookie、媒体密钥或完整媒体 URL。各版本的验证记录与尚未验证的部分见 [VALIDATION.md](VALIDATION.md)。

## 发布

Mac 分支不提供 iOS 无签名 IPA 与全能签软件源。

## 开源与来源

*（本节文字沿用自上游 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios) 的 README，GPL-3.0-only；Mac 版差异见「Mac 版特性」）*

最初移植自 [OOIUa/hongguo-android](https://github.com/OOIUa/hongguo-android) 0.7.5（`72d5531`），此后随 Android 版本同步功能。应用图标与应用内标识来自 Android 0.7.8（`69c1d5a`）的矢量素材，重新生成方式见 [Branding/README.md](Branding/README.md)。

本仓库 `keance1/hongguo-mac` 是基于上游的 Mac Catalyst 修改版，修改部分同样按 GPL-3.0-only 分发，保留上游许可证、原作者通知与第三方声明；修改说明与日期见 [docs/mac-catalyst.md](docs/mac-catalyst.md)。不提供任何明示或暗示担保。

项目按 GPL-3.0-only 分发，许可证和原作者通知保留在 `Resources/`。签名算法来自 `jackotom/hongguo-drama` 的开源实现，在本机由 JavaScriptCore 执行；设备注册、账号与媒体处理参考 Android 版及其列出的 GPL / MIT 来源。详见 `Resources/ThirdPartyNotices.txt`、`Sources/Networking/PureSign.js` 与各源文件注释。分发安装包时应同时提供对应源码及构建脚本，每个 Release 都附有源码 ZIP。

## Star History

<a href="https://www.star-history.com/#keance1/hongguo-mac&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=keance1/hongguo-mac&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=keance1/hongguo-mac&type=Date" />
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=keance1/hongguo-mac&type=Date" />
  </picture>
</a>
