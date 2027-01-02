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

`e2e` 和 `capture-e2e` 默认用中文界面，在命令前加上 `LANGUAGE=en` 就改用英文界面。

后三个脚本用真实的鼠标、键盘和剪贴板操作测试版，运行时不要用电脑，并先退出 Unclutter 和正式的 ClipDrawer：
否则测试内容会进入它们的历史，快捷键也会冲突。脚本会清空测试版的数据，所以只接受测试版。
测试版的数据和保存的截图都在它旁边的 `ClipDrawer Test Data` 文件夹里，设置在 `com.enonliu.clipdrawer.test`，与正式版分开。

运行脚本的应用需要“录屏与系统录音”权限，以及控制其他应用的权限。后者在 macOS 27.3 里从“辅助功能”移到了
“隐私与安全性 > System & App Protection Override”。权限很大，测完请关掉。不想授权时，可以只测不需要模拟操作的内存部分：
`NO_INPUT=1 .build/memory "dist-test/ClipDrawer Test.app" .build/shots`。ClipDrawer 自己不需要这项权限。

截图的内存可以单独测，不需要任何权限，也不碰剪贴板和你的数据：

```sh
swift run -c release CaptureMemory
```

加上 `drawer` 则改测面板用过之后平时留下的内存：打开面板、滚动、编辑文字和笔记、关闭，重复三轮，约一分半钟。
静默时超过 60 MB，或者每轮还在增长，就报失败。

加上 `focus` 则测番茄钟计时时占用的 CPU 和内存：Focus 页打开时，以及面板收起后，约一分半钟。和另一个版本轮流对比用
`scripts/compare-focus.sh <提交> [轮数]`。

加上 `day` 则在同一个进程里把一天会做的事都做一遍：开关面板、长文字、4K 图片、标注、截图、长截图，再播放 Focus 的全部声音，
最后放着不动五分多钟。约十五分钟，静默时超过 100 MB 就报失败。它要读取录音，先编译再运行：

```sh
swift build -c release --product CaptureMemory
cp -R Resources/Sounds "$(swift build -c release --show-bin-path)/"
MallocLargeCache=0 MallocSpaceEfficient=1 "$(swift build -c release --show-bin-path)/CaptureMemory" day
```

`MallocLargeCache=0` 和 `MallocSpaceEfficient=1` 和正式应用的设置一致，见 docs/memory.md 的原则 7。

加上 `read` 则测文字识别（OCR）的准确率：把中文、英文、泰文和混排的样句按不同字号、深浅背景画成图片，识别后逐字比较，打印错字率。
结果随 macOS 版本变化，所以只有完全读不出时才报失败。

不加时，它用编造的画面走一遍真实的截图界面。约两分钟内会断续盖住所有屏幕，期间不要用电脑。峰值超过 200 MB 就报失败。

更新功能用 `scripts/update-e2e.sh <截图文件夹>` 测：它用临时的钥匙打出两个测试版，从旧版更新到新版，再确认被改动过或用别的钥匙签名的更新会被拒绝，没有新版时的提示也不会挡住应用。它需要“控制其他应用”的权限。

GitHub Actions 会在每个 PR 和 `main` 的每次推送上运行以上测试。

## A 键贴合得准不准

`scripts/fit.swift` 在一张截图里的每个轮廓周围模拟 36 次随手框选，统计贴合后每条边误差不超过 1 像素的比例。用法和输入格式写在文件开头。截图常有私人内容，不要提交到仓库。
