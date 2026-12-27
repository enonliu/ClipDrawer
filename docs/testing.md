# 在 Mac 上测试

需要 Apple silicon Mac、macOS 26 以上，以及 Xcode 或命令行工具（Command Line Tools）里的 Swift 6。

```sh
swift test                      # 单元测试，不碰你的数据
TEST=1 scripts/package.sh       # 生成测试版 dist-test/ClipDrawer Test.app
for name in e2e capture-e2e memory; do
  swiftc scripts/$name.swift -o .build/$name
  .build/$name "dist-test/ClipDrawer Test.app" .build/shots
done
```

后三个脚本用真实的鼠标、键盘和剪贴板操作测试版，运行时不要用电脑，并先退出 Unclutter 和正式的 ClipDrawer：
否则测试内容会进入它们的历史，快捷键也会冲突。脚本会清空测试版的数据，所以只接受测试版。
测试版的数据在 `~/Library/Application Support/ClipDrawer Test`，设置在 `com.enonliu.clipdrawer.test`，与正式版分开。

运行脚本的终端需要“辅助功能”和“录屏与系统录音”权限。

GitHub Actions 只能手动启动，因为私有仓库的 macOS 运行时间要计费。
