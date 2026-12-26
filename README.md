# ClipDrawer

从屏幕顶部下拉的 Mac 小工具：剪贴板历史、收藏、待办和笔记。原生支持 Apple 芯片，需要 macOS 15 或更新版本。

## 安装

1. 从仓库的 Releases 页面下载草稿“ClipDrawer 试用版”里的 `ClipDrawer.zip`，解压后把 `ClipDrawer.app` 拖进“应用程序”。
2. 第一次打开会被 macOS 拦下，因为应用没有 Apple 开发者签名。到“系统设置 > 隐私与安全性”，在页面下方点“仍要打开”。

## 数据放在哪里

- 剪贴板历史：`~/Library/Application Support/ClipDrawer/History`，只存本机，不加密。复制过的密码也在里面。
- 笔记、待办、收藏：默认同在本机，可在设置里改到 iCloud Drive 或任意文件夹。每条笔记是一个 `.txt` 文件。

## 开发

```sh
swift test              # 数据层测试在 Linux 上也能跑
scripts/package.sh      # 生成 dist/ClipDrawer.app
swift run Snapshots out # 用示例数据把界面渲染成 PNG
```

`ClipDrawerCore` 是只依赖 Foundation 的数据层，`ClipDrawerUI` 是界面和窗口，`ClipDrawer` 是启动入口。
