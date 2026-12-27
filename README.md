<p align="center"><img src="docs/images/icon.png" width="112" alt="ClipDrawer 图标"></p>
<h1 align="center">ClipDrawer</h1>
<p align="center">从屏幕顶部下拉的 Mac 小抽屉：剪贴板历史、收藏、待办、笔记和截图。</p>
<p align="center"><a href="https://github.com/enonliu/ClipDrawer/releases/latest/download/ClipDrawer.zip"><b>下载最新版</b></a> · <a href="https://github.com/enonliu/ClipDrawer/releases">所有版本</a> · <a href="README.en.md">English</a></p>

![打开的 ClipDrawer 面板，从左到右是剪贴板历史、收藏、待办和笔记](docs/images/drawer.png)

需要 Apple 芯片的 Mac 和 macOS 15 或更新版本。界面有中文和英文，默认跟随系统语言，也可以在设置里切换。

## 能做什么

- **剪贴板历史**：自动记下复制过的文字、图片和文件，点一下就能再次复制。文字可以改格式，图片可以标注。
- **收藏**：把常用的文字和图片加上星标，随时取用，也能直接拖进其他应用。
- **待办**：随手记一件事，分成收集箱、今天、等待和以后。
- **笔记**：每条笔记是一个普通的文本文件。输入什么就保存什么，`--` 和直引号不会被系统改写。
- **截图**：按 ⌘⇧A，点一下选中窗口，或拖动框选，再加方框、箭头、文字或马赛克，按回车复制。也能滚动页面拼成长图，或把截图钉在屏幕上。
- **同步**：笔记、待办和收藏可以放进 iCloud Drive，在几台 Mac 之间同步。

![截图时，鼠标下的窗口会高亮，点一下就选中](docs/images/capture.png)

## 安装

1. 下载 [ClipDrawer.zip](https://github.com/enonliu/ClipDrawer/releases/latest/download/ClipDrawer.zip)，解压后把 `ClipDrawer.app` 拖进“应用程序”。
2. 第一次打开时 macOS 会拦一下。到“系统设置 > 隐私与安全性”，在页面下方点“仍要打开”。

   这是个人维护的免费开源项目，没有加入 Apple 付费开发者计划，所以没有做公证（notarization）。源代码全部公开，可以自己查看或编译。
3. 要用截图，再到“隐私与安全性 > 录屏与系统录音”里允许 ClipDrawer。

以后的新版可以直接在应用里安装：打开 ClipDrawer 的设置，在“更新”里点“检查更新…”。每个更新都要通过签名校验才会安装。

## 怎么打开

- 鼠标移到屏幕顶端并向下滚动，或点菜单栏图标。
- 在带刘海或灵动岛的 MacBook 上，鼠标在那里停约半秒也会打开，可以在设置里关闭。

## 数据和隐私

- 没有账号，也不上传任何内容。应用只会联网检查和下载更新，可以在设置里关掉自动检查。
- 剪贴板历史在 `~/Library/Application Support/ClipDrawer/History`，只存本机，**不加密。复制过的密码也会留在里面。**
- 笔记、待办、收藏默认也在本机，可以改到 iCloud Drive 或任意文件夹。笔记是 `.txt` 文件，粗体、颜色等格式另存在旁边的 `NoteFormats` 文件夹，删掉它只会丢格式。

## 开发

```sh
swift test              # 数据层测试在 Linux 上也能跑
scripts/package.sh      # 生成 dist/ClipDrawer.app
swift run Snapshots out # 用示例数据把界面渲染成 PNG
```

`ClipDrawerCore` 是只依赖 Foundation 的数据层，`ClipDrawerUI` 是界面和窗口，`ClipDrawer` 是启动入口，并用 [Sparkle](https://sparkle-project.org) 更新应用。

应用整天在后台，所以内存占用有专门的设计和上限，见 [docs/memory.md](docs/memory.md)。测试方法见 [docs/testing.md](docs/testing.md)，发布方法见 [docs/releasing.md](docs/releasing.md)。

## 许可证

[MIT](LICENSE)。更新功能使用的 Sparkle 有它自己的 [MIT 许可证](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE)。
