# 更新清单

`update.json` 供应用内「检查更新」读取。应用默认请求：

- 官方直连：`https://raw.githubusercontent.com/keance1/hongguo-mac/main/distribution/update.json`
- 加速线路：`https://gh-proxy.com/`、`https://ghfast.top/`、`https://gh.monlor.com/` 加前缀

字段与上游一致：`version` / `build` / `minimumOSVersion` / `releaseNotes` / `publishedAt` / `downloadURL` / `sha256` / `size` / `mirrors`。`downloadURL` 必须是本仓库 Release 的下载地址（`https://github.com/keance1/hongguo-mac/releases/download/<tag>/<文件>.zip` 或 `.ipa`），应用会校验大小与 SHA-256。

发版步骤：

1. 改 `Configuration/Release.json` 的 `version`、`build`、`releaseNotes`，重新生成工程并构建 Mac 版。
2. 把 `Hongguo.app` 用 `ditto -c -k --keepParent` 压成 `Hongguo-macOS-<version>-<build>.zip`，并用 `hdiutil` 打成同名 `.dmg`（内含 Applications 链接）；建 tag `v<version>` 发布 Release，上传 zip 与 dmg。
3. 按实际 zip 的字节数、SHA-256 更新本目录 `update.json`（`minimumOSVersion` 为 macOS 最低版本，如 `14.0`）。

`distribution/icon.png` 为本分支图标（512px），由 AppIcon 缩放而来。上游 iOS 的全能签软件源（`source.json`）与发布脚本在本分支已移除或不再适用。
