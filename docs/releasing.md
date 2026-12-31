# 发布新版

安装好的应用读取最新一个 GitHub Release 里的 `appcast.xml`，再从那里下载 `ClipDrawer.zip`。

## 钥匙

发布需要两样秘密，由 `scripts/make-keys.sh` 生成一次，放在仓库之外的文件夹里，绝不提交：

- **更新私钥** `update-key`：应用只安装用它签名的更新。丢了它，已安装的应用再也收不到更新，只能重新下载安装；泄露了，别人就能伪造更新。
- **签名证书** `signing.p12` 和它的密码 `signing-password`：macOS 靠它认出每一版都是同一个应用。换了证书，录屏等权限要重新允许。

整个文件夹要另外备份一份。

## 步骤

1. 在 `docs/releases/<版本>.md` 里只写这一版的变化。更新窗口会从新到旧列出用户错过的每一版（`scripts/release-notes.sh`），已经装过的版本由应用自己略去。
   0.10.4 及更早的版本不会略去：从 0.10.4 更新时，新内容下面还会看到 0.10.4 自己的说明。
2. 在 Mac 上打包：

   ```sh
   KEYS=<钥匙文件夹> VERSION=0.6.0 scripts/release.sh
   ```

   版本号写成三段，后两段不超过 99。脚本会检查公钥和本机路径，任何一项不对就停下。
3. 在 GitHub 上新建 Release，标签（tag）是 `v` 加版本号，附上 `dist/ClipDrawer.zip` 和 `dist/appcast.xml`。文件名不能改，不要勾选“pre-release”，否则应用找不到。

发布前可以先在本机走一遍更新：用 `TEST=1 FEED=http://localhost:8123/appcast.xml DOWNLOAD=http://localhost:8123` 打出两个版本的测试版，再用 `python3 -m http.server 8123` 提供较新的那一个。

## 说明页的图片

README 里的图片用 jsDelivr 的完整地址，并固定到提交号。相对路径会转到 `raw.githubusercontent.com`，它在部分网络下经常返回 503，图片打不开。换图时先提交并推送图片，再把地址里的提交号换成那次提交的完整 SHA。
