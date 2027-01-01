<p align="center"><img src="https://cdn.jsdelivr.net/gh/enonliu/ClipDrawer@d78c2db51d999b77a6e9de8d8feced3a20a71295/docs/images/icon.png" width="112" alt="ClipDrawer icon"></p>
<h1 align="center">ClipDrawer</h1>
<p align="center">Clipboard history, favorites, notes, to-dos, a focus timer and screenshots in one panel at the top of your Mac's screen.</p>
<p align="center"><a href="https://github.com/enonliu/ClipDrawer/releases/latest/download/ClipDrawer.zip"><b>Download</b></a> · <a href="https://github.com/enonliu/ClipDrawer/releases">All versions</a> · <a href="README.md">中文</a></p>

![The open drawer with clipboard history, favorites and notes from left to right](https://cdn.jsdelivr.net/gh/enonliu/ClipDrawer@d78c2db51d999b77a6e9de8d8feced3a20a71295/docs/images/drawer-en.webp)

Scroll down at the top edge of the screen, or click the menu bar icon, to open the drawer. Click anywhere else, press Esc or swipe up to close it. On a MacBook with a notch or Dynamic Island, resting the pointer there opens it too.

Requires a Mac with Apple silicon and macOS 15 or later. Available in English and Simplified Chinese.

## Features

- **Clipboard history**: saves the text, images and files you copy. Search them or show only one kind, and click one to copy it again, or ⌥-click to copy it as plain text. You can also select several and drag them into another app together. Text can be formatted and images annotated.
- **Favorites**: star the text and images you use often, tag them by purpose and filter by tag, then copy them or drag them into other apps.
- **To-dos**: capture tasks quickly, sort them into Inbox, Today, Waiting and Later, and give them dates.
- **Focus**: a timer with background sounds. Start it for a to-do, and mix six recordings such as rain, waves and a fire with three kinds of noise, or play them on their own.
- **Notes**: bold, colors, lists, checklists and more, with important notes pinned to the top, saved automatically as text files.
- **Screenshots**: press ⌘⇧A to select a window automatically or drag over any area. Adjust it pixel by pixel, measure, annotate, blur with a mosaic, copy the text in it, capture a long scrolling page, combine several pictures, or pin the result to the screen.
- **iCloud sync**: keep notes, to-dos and favorites in iCloud Drive to sync them between Macs.

![The Focus page with to-dos, the timer and background sounds from left to right](https://cdn.jsdelivr.net/gh/enonliu/ClipDrawer@d78c2db51d999b77a6e9de8d8feced3a20a71295/docs/images/focus-en.webp)

![While taking a screenshot, the window under the pointer is highlighted and a click selects it](https://cdn.jsdelivr.net/gh/enonliu/ClipDrawer@d78c2db51d999b77a6e9de8d8feced3a20a71295/docs/images/capture-en.webp)

## Light on memory

ClipDrawer is a native Mac app designed to run in the background all day. On an M4 iMac, going through the drawer, screenshots, annotations and sounds one after another, it uses about 35 to 75 MB of memory once the drawer is closed. Memory use rises briefly while you take or annotate a screenshot, and is released afterwards.

The conditions and all measurements are in [docs/memory.md](docs/memory.md) (in Chinese).

## Install

1. Download [ClipDrawer.zip](https://github.com/enonliu/ClipDrawer/releases/latest/download/ClipDrawer.zip), unzip it and drag `ClipDrawer.app` into Applications.
2. macOS blocks the first launch. Open System Settings > Privacy & Security and click Open Anyway near the bottom.
3. Before taking screenshots, allow ClipDrawer under Privacy & Security > Screen & System Audio Recording.

> This is a free, open source project maintained by one person, without a paid Apple Developer Program membership, so the app is not notarized. All of the source code is public, and you can read it or build the app yourself.

Install later versions from Updates in the app's settings. The signature of every update is verified.

## Privacy

ClipDrawer needs no account and does not upload your content. It only goes online to check for and download updates. The clipboard history stays on your Mac. It is not encrypted and includes any passwords you copy, and you can delete it at any time.

## Development

```sh
swift test          # run the tests
scripts/package.sh  # build dist/ClipDrawer.app
```

See also [testing](docs/testing.md) and [releasing](docs/releasing.md) (in Chinese).

## License

[MIT](LICENSE). Updates use [Sparkle](https://sparkle-project.org), which has [its own MIT license](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE).
