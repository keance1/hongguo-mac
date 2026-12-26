<div align="center">

<img src="distribution/icon.png" width="112" alt="有个果 logo">

# 有个果 · Mac 版

**把红果短剧搬进 Mac：原生 SwiftUI + AVFoundation 的 Mac Catalyst 桌面客户端。**

[![License](https://img.shields.io/badge/License-GPL--3.0--only-blue)](LICENSE) [![macOS](https://img.shields.io/badge/macOS-14.0%2B%20Catalyst-000000?logo=apple&logoColor=white)](#mac-版特性) [![Upstream](https://img.shields.io/badge/upstream-OOIUa%2Fhongguo--ios-F15A2B)](https://github.com/OOIUa/hongguo-ios)

[Mac 版特性](#mac-版特性) · [构建](#构建mac) · [Hammerspoon 模块](#hammerspoon-模块可选) · [更新清单](#更新清单) · [功能一览](#功能一览)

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

[hammerspoon/hongguo-aspect.lua](https://github.com/keance1/hongguo-mac/blob/main/hammerspoon/hongguo-aspect.lua) 负责播放页窗口按视频比例贴合。安装：把文件放进 `~/.hammerspoon/modules/`，并在 `~/.hammerspoon/init.lua` 的 `MODULE_NAMES` 里加上 `"hongguo-aspect"`。

| 热键 | 作用 |
| --- | --- |
| `⌘⇧K` | 立刻按当前画面比例贴合 |
| `⌘⇧Y` / `⌘⇧X` | 窗口面积 ×1.2 / ÷1.2（保比例、居中、顶到最小尺寸停） |
| `⌥⌘R` | 还原到上次贴合前的尺寸 |
| `⌥⌘A` | 自动贴合开关 |

app 把当前视频画面尺寸写到 `/tmp/hongguo-player.txt`（`宽 高 是否在播放页`），模块每 0.3 秒读一次，几乎零开销；只在播放页生效，手动改窗停稳 0.5 秒后复贴。

## 更新清单

应用内「我的 → 关于软件 → 检查更新」读取本仓库的 `distribution/update.json`：

- 官方直连：`https://raw.githubusercontent.com/keance1/hongguo-mac/main/distribution/update.json`
- 加速线路：给上面的地址分别加 `https://gh-proxy.com/`、`https://ghfast.top/`、`https://gh.monlor.com/` 前缀

Release 同时提供两种产物：`Hongguo-macOS-<version>-<build>.dmg`（手动安装：打开后把有个果拖进「应用程序」）和同名 `.zip`（供应用内更新下载；更新管道按 ZIP 头与大小/SHA-256 校验）。

清单字段（`version` / `build` / `minimumOSVersion` / `releaseNotes` / `publishedAt` / `downloadURL` / `sha256` / `size` / `mirrors`）与上游一致；`downloadURL` 指向本仓库 Release 的安装包（`.zip` 或 `.ipa` 均可），应用下载后会校验大小与 SHA-256 再允许导出。发新版时：改 `Configuration/Release.json` 的 `version`、`build`、`releaseNotes` → 重新构建 → 建 tag `v<版本>` 并上传 `Hongguo-macOS-<版本>-<build>.zip` → 用 `hdiutil` 打成 `Hongguo-macOS-<version>-<build>.dmg`（内含 app 与 Applications 链接），再按实际 zip 大小与 SHA-256 更新 `distribution/update.json`。上游 iOS 专用的发布脚本（`scripts/release*.sh`、`scripts/generate-feeds.py`、`RELEASING.md`）是上游遗留，本分支不适用。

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
| 下载管理 | 从详情页或播放页「更多 → 下载」选择集数和清晰度，在「我的 → 下载管理」播放、重试或删除 |
| 电视投屏 | 播放页「更多」提供 AirPlay 入口和 DLNA 电视控制。投屏期间请保持应用在前台 |
| 边下边播 | 读取视频索引后即可起播，不等整集下完；拖动时按需补齐目标片段，已校验的分块缓存复用 |
| 播放手势 | 轻点显示或隐藏控件；双击任意位置暂停或继续；长按临时加速（至少 2×），长按后左右拖动调整进度；竖屏上下滑动切集；双指外拉清屏 |
| 横屏手势 | 默认左侧上下滑动调亮度、右侧调音量，左右滑动调进度。轻点画面可查看时间和电量 |
| 播放控制 | 清晰度切换与默认清晰度设置（自动 / 480p / 720p / 1080p，缺档就近回退）、选集面板、无缝自动连播、可选下一集预加载。点击顶部剧名打开详情 |
| 播放倍速 | 0.5× 到 3× 无级调节，支持 0.01× 微调和五个常用倍速。拖动时实时预览，松手保存。「我的 → 软件设置 → 外观设置」可选悬浮玻璃卡（默认）、滚动刻度尺或单手竖滑 |
| 播放恢复 | 在线播放遇到临时错误时，按 3、6、12 秒依次尝试恢复。可立即重试或取消。手动暂停、退出播放、定时暂停后停止重试 |
| 分集评论 | 首页试看和正片均可边看边读评论。竖屏从底部展开，横屏从右侧展开，轻点视频收起 |
| 播放弹幕 | 支持官方表情与文字混排，可调密度、覆盖范围、字号、透明度与速度。20 赞起展示高赞角标。默认将 3 秒内的相同弹幕合并为一条并显示次数，可在弹幕设置中关闭 |
| 全屏与小窗 | 横屏播放可锁定防误触，轻点亮度或音量按钮可展开滑杆，长按或上下拖动可直接调节。播放页支持手动小窗。「我的 → 软件设置 → 播放设置」可开启离开应用自动画中画，默认关闭。与后台播放同时开启时优先尝试画中画 |
| 片单与历史 | 登录后按剧集合并展示本机与当前账号的收藏和历史。单集看完可从下一集续看，末集标记为已看完。在片单中移除历史只影响这台设备 |
| 观看统计 | 在「我的」查看今日、本周、近 730 天的观看时长及连续观看天数。可在近 16 周热力图上按天查看。首页试看、全屏播放和画中画均按实际观看时间计入，数据保存在本机，可在存储设置中单独清空 |
| 红果账号 | 支持扫码、手机验证码或官网登录。可粘贴以 + 或 00 开头的国际号码，支持 18 个常用区号及自定义区号。账号收藏写入后回读核对，云进度上报默认关闭 |
| 界面风格 | 暖白精修、沉浸暗场、内容卡片三种布局，浅色、深色或跟随系统 |
| iPhone Duo | 用 iOS 27.1 以上 SDK 构建，展开后按内屏尺寸运行；海报网格随屏幕宽度增加列数 |

## 快速上手

*（本节文字沿用自上游 [OOIUa/hongguo-ios](https://github.com/OOIUa/hongguo-ios) 的 README，GPL-3.0-only；Mac 版差异见「Mac 版特性」）*

1. 从「首页」「发现」或搜索选剧，进入详情后选择集数开始播放。
2. 播放中轻点画面呼出控件，双击任意位置暂停或继续。长按临时加速到至少 2×，长按后左右拖动调整进度。
3. 退出播放器后，在首页或「我的」继续上次的集数与位置。
4. 「我的 → 软件设置」按外观、播放、账号、存储分组，可切换主题样式与外观模式、调整默认清晰度/倍速/弹幕、管理云进度同步，以及按类别查看并清理视频、图片与更新安装包缓存。
5. 「我的」顶部的账号卡片进入红果账号登录。官网会话和手机业务身份分别验证，云账号确认后才开放账号收藏、历史与预约。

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

Mac 分支不提供 iOS 无签名 IPA 与全能签软件源，发布流程见上文「更新清单」。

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
