<p align="center"><img src="https://cdn.jsdelivr.net/gh/enonliu/ClipDrawer@d78c2db51d999b77a6e9de8d8feced3a20a71295/docs/images/icon.png" width="112" alt="ClipDrawer 图标"></p>
<h1 align="center">ClipDrawer</h1>
<p align="center">常驻 Mac 屏幕顶部的效率面板，集剪贴板历史、收藏、笔记、待办、专注计时和截图于一体。</p>
<p align="center"><a href="https://github.com/enonliu/ClipDrawer/releases/latest/download/ClipDrawer.zip"><b>下载最新版</b></a> · <a href="https://github.com/enonliu/ClipDrawer/releases">所有版本</a> · <a href="README.en.md">English</a></p>

![打开的 ClipDrawer 面板，从左到右是剪贴板历史、收藏和笔记](https://cdn.jsdelivr.net/gh/enonliu/ClipDrawer@d78c2db51d999b77a6e9de8d8feced3a20a71295/docs/images/drawer.webp)

在屏幕顶端向下滚动，或点菜单栏图标，即可打开面板，点面板以外的地方、按 Esc 或向上滑动就会收起。在带刘海或灵动岛的 MacBook 上，把鼠标停在那里也能打开。

需要 Apple 芯片的 Mac 和 macOS 15 或更新版本，支持简体中文和英文。

## 功能

- **剪贴板历史**：自动保存复制过的文字、图片和文件，支持搜索和按类型筛选，点一下即可再次复制，按住 ⌥ 点击则只复制纯文本。也可以选中多条，一起拖进其他应用。文字可以编辑格式，图片可以标注。
- **收藏**：为常用的文字和图片加星标，用标签注明用途并按标签筛选，随时复制，或直接拖进其他应用。
- **待办**：快速记录，按收集箱、今天、等待和以后整理，并可设置日期。
- **Focus**：番茄钟和背景声音。可以为一件待办开始计时，雨声、海浪、篝火等六种录音和三种噪音可以自由调配，也能单独播放。
- **笔记**：支持粗体、颜色、列表和打勾清单等格式，常用的可以置顶，内容自动保存为文本文件。
- **截图**：按 ⌘⇧A 自动识别窗口，也可以自由框选，支持逐像素对准、测量、标注、马赛克、识别文字、滚动长截图、多图拼接和钉在屏幕上。
- **iCloud 同步**：笔记、待办和收藏可以存进 iCloud Drive，在多台 Mac 之间同步。

![Focus 屏，从左到右是待办、番茄钟和背景声音](https://cdn.jsdelivr.net/gh/enonliu/ClipDrawer@d78c2db51d999b77a6e9de8d8feced3a20a71295/docs/images/focus.webp)

![截图时，鼠标下的窗口会高亮，点一下就选中](https://cdn.jsdelivr.net/gh/enonliu/ClipDrawer@d78c2db51d999b77a6e9de8d8feced3a20a71295/docs/images/capture.webp)

## 内存占用小

ClipDrawer 是原生 Mac 应用，为全天在后台运行而设计。在 M4 iMac 上，把开关面板、截图、标注和播放声音连续做一遍，面板收起后约占 35 到 75 MB 内存。截图和标注时会短暂升高，完成后自动释放。

测量条件和完整数据见[内存设计](docs/memory.md)。

## 安装

1. 下载 [ClipDrawer.zip](https://github.com/enonliu/ClipDrawer/releases/latest/download/ClipDrawer.zip)，解压后把 `ClipDrawer.app` 拖进“应用程序”。
2. 第一次打开时 macOS 会拦下应用。到“系统设置 > 隐私与安全性”，在页面下方点“仍要打开”。
3. 使用截图前，在“隐私与安全性 > 录屏与系统录音”里允许 ClipDrawer。

> 这是个人维护的免费开源项目，没有加入 Apple 付费开发者计划，所以没有做公证（notarization）。源代码全部公开，可以自己查看或编译。

以后的新版可以在“设置 > 更新”里直接安装，每个更新都经过签名校验。

## 隐私

ClipDrawer 不需要账号，也不会上传你的内容，联网只用于检查和下载更新。剪贴板历史只保存在本机，没有加密，复制过的密码也会留在里面，可以随时删除。

## 开发

```sh
swift test          # 运行测试
scripts/package.sh  # 生成 dist/ClipDrawer.app
```

更多说明见[测试](docs/testing.md)和[发布](docs/releasing.md)。

## 许可证

[MIT](LICENSE)。更新功能使用 [Sparkle](https://sparkle-project.org)，它有自己的 [MIT 许可证](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE)。
