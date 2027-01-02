# 发布流程（Mac 分支）

1. 改 `Configuration/Release.json`：`version`、`build`、`releaseNotes`（必要时 `minimumOSVersion`），运行 `python3 scripts/generate_project.py` 重新生成工程。
2. 构建 Mac Catalyst Release：

```sh
xcodebuild -project Hongguo.xcodeproj -scheme Hongguo -configuration Release \
  -destination 'platform=macOS,arch=arm64,variant=Mac Catalyst' \
  -derivedDataPath /tmp/hg_dd ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

3. 打包并上传：`ditto -c -k --keepParent --norsrc Hongguo.app Hongguo-macOS-<version>-<build>.zip`，建并推送标签 `v<version>`，发布 GitHub Release 并附上 zip。
4. 更新 `distribution/update.json`：写入实际 `size`、`sha256`、`downloadURL` 与 `publishedAt`。

上游 iOS 的 `scripts/release*.sh`、`scripts/generate-feeds.py` 与全能签源不适用于本分支。
