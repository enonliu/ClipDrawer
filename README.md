# ClipDrawer

从屏幕顶部下拉的 Mac 小工具：剪贴板历史、收藏、待办和笔记。原生支持 Apple 芯片，需要 macOS 15 或更新版本。

## 安装

1. 从仓库的 Releases 页面下载草稿“ClipDrawer 试用版”里的 `ClipDrawer.zip`，解压后把 `ClipDrawer.app` 拖进“应用程序”。
2. 第一次打开会被 macOS 拦下，因为应用没有 Apple 开发者签名。到“系统设置 > 隐私与安全性”，在页面下方点“仍要打开”。

## 打开和拖拽

- 鼠标移到屏幕顶端并向下滚动，或点菜单栏图标。带刘海或灵动岛的 MacBook 上，鼠标在那里停约半秒也会打开，可在设置里关闭。点灵动岛仍是系统自己的操作。
- 收藏和历史里的图片、文字可以直接拖进其他应用。图片同时以文件和图片数据提供；只收纯文字的输入框放不了图片，可能会变成文件路径。拖出面板后面板会让开。

## 截图

按 ⌘⇧A（可在设置里修改）框选区域，可以加方框、圆圈、箭头、画笔、马赛克和文字，然后按回车复制，图片同时进入剪贴板历史。也可以保存、钉在屏幕上、分享，或滚动页面拼成长图。Retina 屏上默认按 2 倍输出，和屏幕一样清晰；点工具条上的“1×”改为 1 倍，尺寸减半。

第一次使用要在“系统设置 > 隐私与安全性 > 录屏与系统录音”里允许 ClipDrawer。应用没有 Apple 开发者签名，所以每次更新后可能要在那里移除再重新添加。

## 数据放在哪里

- 剪贴板历史：`~/Library/Application Support/ClipDrawer/History`，只存本机，不加密。复制过的密码也在里面。
- 笔记、待办、收藏：默认同在本机，可在设置里改到 iCloud Drive 或任意文件夹。每条笔记是一个 `.txt` 文件，只有原样的文字；粗体、颜色等格式另存在旁边的 `NoteFormats` 文件夹，删掉它只会丢格式，不会丢文字。

## 内存

应用平时收在后台，所以内存占用有专门的设计和上限，用 `scripts/memory.swift` 实测。设计见 [docs/memory.md](docs/memory.md)，测试方法见 [docs/testing.md](docs/testing.md)。

## 开发

```sh
swift test              # 数据层测试在 Linux 上也能跑
scripts/package.sh      # 生成 dist/ClipDrawer.app
swift run Snapshots out # 用示例数据把界面渲染成 PNG
```

`ClipDrawerCore` 是只依赖 Foundation 的数据层，`ClipDrawerUI` 是界面和窗口，`ClipDrawer` 是启动入口。
