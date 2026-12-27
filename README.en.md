<p align="center"><img src="docs/images/icon.png" width="112" alt="ClipDrawer icon"></p>
<h1 align="center">ClipDrawer</h1>
<p align="center">A drawer that slides down from the top of your Mac's screen: clipboard history, favorites, to-dos, notes and screenshots.</p>
<p align="center"><a href="https://github.com/enonliu/ClipDrawer/releases/latest/download/ClipDrawer.zip"><b>Download</b></a> · <a href="https://github.com/enonliu/ClipDrawer/releases">All versions</a> · <a href="README.md">中文</a></p>

![The open drawer with clipboard history, favorites, to-dos and notes from left to right](docs/images/drawer-en.png)

Needs a Mac with Apple silicon and macOS 15 or later. The interface is in English and Chinese. It follows your Mac's language, and you can change it in settings.

## What it does

- **Clipboard history**: keeps the texts, pictures and files you copy, one click away from being copied again. Texts can be formatted and pictures annotated.
- **Favorites**: star the texts and pictures you use often, then copy them or drag them into other apps.
- **To-dos**: jot something down and sort it into inbox, today, waiting or later.
- **Notes**: each note is a plain text file and keeps exactly what you type. `--` and straight quotes stay as they are.
- **Screenshots**: press ⌘⇧A, click a window or drag over an area, add boxes, arrows, text or a mosaic, and press Return to copy. You can also scroll a page into one long picture, or pin a screenshot to the screen.
- **Sync**: notes, to-dos and favorites can live in iCloud Drive and follow you to your other Macs.

![While taking a screenshot, the window under the pointer is highlighted and a click selects it](docs/images/capture-en.png)

## Install

1. Download [ClipDrawer.zip](https://github.com/enonliu/ClipDrawer/releases/latest/download/ClipDrawer.zip), unzip it and drag `ClipDrawer.app` into Applications.
2. macOS blocks the first launch. Open System Settings > Privacy & Security and click Open Anyway near the bottom.

   This is a free, open source project maintained by one person, without a paid Apple Developer Program membership, so the app is not notarized. All of the source code is public, and you can read it or build the app yourself.
3. For screenshots, also allow ClipDrawer under Privacy & Security > Screen & System Audio Recording.

Later versions install from inside the app: open ClipDrawer's settings and click Check for Updates…. An update is only installed if its signature is valid.

## Open the drawer

- Move the pointer to the top edge of the screen and scroll down, or click the menu bar icon.
- On a MacBook with a notch or Dynamic Island, resting the pointer there for about half a second works too. You can turn this off in settings.

## Your data

- No account, and nothing is uploaded. The app only goes online to check for and download updates, and you can turn off the automatic check.
- The clipboard history is in `~/Library/Application Support/ClipDrawer/History`, on this Mac only. **It is not encrypted, and passwords you copy are kept in it too.**
- Notes, to-dos and favorites are on this Mac by default, and can be moved to iCloud Drive or any folder. Notes are `.txt` files. Their formatting is in the `NoteFormats` folder beside them, and deleting it loses only the formatting.

## Develop

```sh
swift test              # the tests of the data layer also run on Linux
scripts/package.sh      # builds dist/ClipDrawer.app
swift run Snapshots out # renders the interface with made-up data to PNG files
```

`ClipDrawerCore` is the data layer and needs only Foundation, `ClipDrawerUI` has the interface and windows, and `ClipDrawer` starts the app and updates it with [Sparkle](https://sparkle-project.org). The documents in `docs` are in Chinese.

## License

[MIT](LICENSE). Sparkle, which installs the updates, comes with [its own MIT license](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE).
