import AppKit
import ClipDrawerCore
import ServiceManagement
import SwiftUI

public struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var pasteboardStatus = Self.currentPasteboardStatus
    @State private var canCapture = ScreenCapture.isAllowed
    @State private var hasNotch = NotchTrigger.isAvailable
    @State private var message: String?
    @State private var confirmsHidingIcon = false
    @State private var checksAutomatically: Bool
    private let updater: Updater?
    private let height: CGFloat

    public init(model: AppModel, updater: Updater? = nil, height: CGFloat = 640) {
        self.model = model
        self.updater = updater
        self.height = height
        _checksAutomatically = State(initialValue: updater?.checksAutomatically ?? false)
        settings = model.settings
    }

    public var body: some View {
        Form {
            Section {
                // Also named in English, for people who cannot read the rest.
                Picker(L("语言 Language", "Language"), selection: $settings.language) {
                    Text(L("跟随系统", "Same as System")).tag(Language?.none)
                    ForEach(Language.allCases, id: \.self) { Text($0.name).tag(Language?.some($0)) }
                }
                if settings.needsReopeningForLanguage {
                    Text(L("重新打开 ClipDrawer 后，更新窗口和选择文件夹等系统窗口也会换成这个语言。",
                           "Update and folder windows change to this language after you reopen ClipDrawer."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section(L("打开方式", "Opening")) {
                Toggle(L("鼠标移到屏幕顶端并向下滚动", "Scroll down at the top edge of the screen"), isOn: $settings.opensByScrolling)
                if hasNotch { Toggle(L("鼠标停在刘海或灵动岛上", "Rest the pointer on the notch or Dynamic Island"), isOn: $settings.opensAtNotch) }
                Toggle(L("显示菜单栏图标", "Show icon in the menu bar"), isOn: Binding(
                    get: { settings.showsMenuBarIcon },
                    set: { if $0 { settings.showsMenuBarIcon = true } else { confirmsHidingIcon = true } }))
                Text(settings.showsMenuBarIcon
                     ? L("番茄钟计时时，图标旁会显示剩余时间。如果看不到图标，请在“系统设置 > 菜单栏”里允许 ClipDrawer。",
                         "The time left is shown next to it while the focus timer runs. If you can’t see the icon, allow ClipDrawer in System Settings > Menu Bar.")
                     : L("番茄钟的剩余时间只在面板里显示。每个阶段结束时，屏幕顶部仍会弹出提醒。",
                         "The time left on the focus timer is only shown in the drawer. A reminder still appears at the top of the screen when it ends."))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L("开机启动", "Open at login"), isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
            }
            if let updater {
                Section(L("更新", "Updates")) {
                    LabeledContent(L("当前版本 \(updater.version)", "Version \(updater.version)")) {
                        Button(L("检查更新…", "Check for Updates…")) { updater.check() }
                    }
                    Toggle(L("每天自动检查", "Check every day"), isOn: $checksAutomatically)
                        .onChange(of: checksAutomatically) { updater.checksAutomatically = checksAutomatically }
                    Text(L("有新版时会先问你，点“安装”后才更新。历史、笔记和设置都会保留。", "You are asked first, and nothing is installed until you agree. Your history, notes and settings stay."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section(L("面板", "Drawer")) {
                Picker(L("主题", "Theme"), selection: $settings.theme) {
                    ForEach(Theme.allCases) { Text($0.title).tag($0) }
                }
                ForEach(Column.allCases) { column in
                    Toggle(L("显示\(column.title)", "Show \(column.title)"), isOn: Binding(
                        get: { !settings.hiddenColumns.contains(column.rawValue) },
                        set: { settings.setVisible(column, $0) }))
                    .disabled(settings.visibleColumns == [column])
                }
                Picker(L("剪贴板历史保留", "Keep in clipboard history"), selection: $settings.historyLimit) {
                    ForEach(AppSettings.historyLimits, id: \.self) { Text(L("\($0) 条", "\($0) items")).tag($0) }
                }
                .onChange(of: settings.historyLimit) { model.applyHistoryLimit() }
            }
            Section(L("截图", "Screenshots")) {
                ShortcutPicker(title: L("快捷键", "Shortcut"), settings: settings, shortcut: \.captureShortcut, standard: .capture)
                if let problem = settings.captureShortcutProblem, let shortcut = settings.captureShortcut {
                    Text(problem.text(shortcut)).font(.caption).foregroundStyle(.red)
                }
                ShortcutPicker(title: L("再截一次上次的区域", "Same area as last time"), settings: settings, shortcut: \.repeatShortcut)
                if let problem = settings.repeatShortcutProblem, let shortcut = settings.repeatShortcut {
                    Text(problem.text(shortcut)).font(.caption).foregroundStyle(.red)
                }
                LabeledContent(L("保存位置", "Save to")) {
                    HStack(spacing: 6) {
                        Text(settings.saveFolder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? L("每次询问", "Ask every time"))
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Button(L("选择文件夹…", "Choose Folder…")) { chooseSaveFolder() }
                        if settings.saveFolder != nil { Button(L("每次询问", "Ask Every Time")) { settings.saveFolder = nil } }
                    }
                }
                LabeledContent(L("屏幕录制权限", "Screen recording permission")) {
                    if canCapture {
                        Text(L("已允许", "Allowed")).foregroundStyle(.secondary)
                    } else {
                        Button(L("去系统设置打开…", "Allow in System Settings…")) { ScreenCapture.openSystemSettings() }
                    }
                }
            }
            Section(L("存储与同步", "Storage and Sync")) {
                LabeledContent(L("笔记、待办和收藏", "Notes, to-dos and favorites")) {
                    Text(displayPath).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
                HStack {
                    if let drive = AppModel.iCloudDrive {
                        Button(L("使用 iCloud Drive", "Use iCloud Drive")) { FolderChooser.use(FolderChooser.iCloudFolder(in: drive), model: model) }
                    }
                    Button(L("选择文件夹…", "Choose Folder…")) { FolderChooser.choose(model: model) }
                    Button(L("在访达中显示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([model.folder.root]) }
                }
                Text(L("另一台 Mac 选择同一个 iCloud 文件夹就能同步。剪贴板历史只存在这台 Mac 上。", "Choose the same iCloud folder on another Mac to sync. The clipboard history stays on this Mac."))
                    .font(.caption).foregroundStyle(.secondary)
                Button(L("导入 Unclutter 笔记…", "Import Unclutter Notes…")) { importNotes() }
            }
            Section(L("剪贴板权限", "Clipboard Permission")) {
                Text(pasteboardStatus).font(.callout)
                Button(L("打开“隐私与安全性”设置", "Open Privacy & Security Settings")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
                }
            }
            if let message { Text(message).foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
        .alert(L("关闭菜单栏图标？", "Hide the menu bar icon?"), isPresented: $confirmsHidingIcon) {
            Button(L("关闭图标", "Hide Icon")) { settings.showsMenuBarIcon = false }
            Button(L("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(hidingIconMeans)
        }
        .frame(width: 520, height: height)
        .environment(\.locale, Language.current.locale)
        .onChange(of: settings.language) {
            pasteboardStatus = Self.currentPasteboardStatus
            message = nil
        }
        // These can change while this window stays open.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            opensAtLogin = SMAppService.mainApp.status == .enabled
            pasteboardStatus = Self.currentPasteboardStatus
            canCapture = ScreenCapture.isAllowed
            hasNotch = NotchTrigger.isAvailable
        }
    }

    private var hidingIconMeans: String {
        let timer = L("菜单栏里就看不到番茄钟的倒计时了，剩余时间只在面板里显示。每个阶段结束时，屏幕顶部仍会弹出提醒。\n\n想再显示图标时，重新打开一次 ClipDrawer，就会进入设置。",
                      "The countdown of the focus timer is then only shown in the drawer. A reminder still appears at the top of the screen when it ends.\n\nTo bring the icon back, open ClipDrawer again, which shows these settings.")
        guard !settings.opensByScrolling, !(hasNotch && settings.opensAtNotch) else { return timer }
        return timer + L("\n\n注意：其他打开面板的方式也都关着，关闭图标后就打不开面板了。", "\n\nThe other ways to open the drawer are off too, so you could no longer open it.")
    }

    private var displayPath: String {
        model.folder.root == model.localFolder ? L("只存本机", "On this Mac only") : (model.folder.root.path as NSString).abbreviatingWithTildeInPath
    }

    private static var currentPasteboardStatus: String {
        guard #available(macOS 15.4, *) else { return L("这个系统版本不限制读取剪贴板。", "This version of macOS does not restrict reading the clipboard.") }
        switch NSPasteboard.general.accessBehavior {
        case .alwaysDeny: return L("系统已禁止 ClipDrawer 读取剪贴板，历史不会更新。请在系统设置里改为允许。", "macOS keeps ClipDrawer from reading the clipboard, so the history is not updated. Allow it in System Settings.")
        case .ask: return L("系统每次都会询问。请在系统设置里把 ClipDrawer 改为允许。", "macOS asks every time. Set ClipDrawer to Allow in System Settings.")
        case .alwaysAllow: return L("已允许读取剪贴板。", "ClipDrawer may read the clipboard.")
        default: return L("系统还没有限制 ClipDrawer 读取剪贴板。", "macOS has not restricted ClipDrawer from reading the clipboard.")
        }
    }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            message = SMAppService.mainApp.status == .requiresApproval
                ? L("还需要在“系统设置 > 通用 > 登录项”里允许 ClipDrawer。", "Also allow ClipDrawer in System Settings > General > Login Items.") : nil
        } catch {
            message = L("设置开机启动失败：\(error.localizedDescription)", "Couldn’t change opening at login: \(error.localizedDescription)")
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = L("截图点保存后直接存进这个文件夹。", "Screenshots you save go straight into this folder.")
        panel.prompt = L("使用", "Use")
        if panel.runInFront() == .OK, let url = panel.url { settings.saveFolder = url.path }
    }

    private func importNotes() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = L("选择 Unclutter 的笔记文件夹。笔记会复制一份，原文件不变。", "Choose Unclutter’s notes folder. The notes are copied, and the originals stay as they are.")
        panel.prompt = L("导入", "Import")
        panel.directoryURL = FolderChooser.unclutterNotes
        guard panel.runInFront() == .OK, let url = panel.url else { return }
        if let result = model.importNotes(from: url) {
            message = result.count == 0 ? L("没有找到新的笔记。", "No new notes found.") : L("已导入 \(result.count) 条笔记。", "Notes imported: \(result.count).")
            if let first = result.unreadable.first {
                let count = result.unreadable.count
                message! += L("有 \(count) 个文件读不出文字，没有导入，例如“\(first)”。", " Files without readable text, not imported: \(count), such as “\(first)”.")
            }
        }
    }
}

@MainActor
public enum FolderChooser {
    static let folderName = "ClipDrawer"

    static var unclutterNotes: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Containers/com.softwareambience.Unclutter/Data/Library/Application Support/Unclutter/Notes")
    }

    static func iCloudFolder(in drive: URL) -> URL { drive.appendingPathComponent(folderName, isDirectory: true) }

    /// Asked once, at the first launch.
    public static func askAtFirstLaunch(model: AppModel) {
        guard model.settings.dataFolderPath == nil else { return }
        guard let drive = AppModel.iCloudDrive else {
            model.settings.dataFolderPath = model.localFolder.path
            return
        }
        let alert = NSAlert()
        alert.messageText = L("把笔记、待办和收藏放进 iCloud Drive？", "Keep notes, to-dos and favorites in iCloud Drive?")
        alert.informativeText = L("会在 iCloud Drive 里建一个“\(folderName)”文件夹，另一台 Mac 选择同一个文件夹就能同步。剪贴板历史始终只存在这台 Mac 上。之后可以在设置里更改。", "This creates a “\(folderName)” folder in iCloud Drive. Choose the same folder on another Mac to sync. The clipboard history always stays on this Mac. You can change this later in Settings.")
        alert.addButton(withTitle: L("使用 iCloud Drive", "Use iCloud Drive"))
        alert.addButton(withTitle: L("只存本机", "On this Mac only"))
        if alert.runInFront() == .alertFirstButtonReturn {
            use(iCloudFolder(in: drive), model: model)
        } else {
            model.settings.dataFolderPath = model.localFolder.path
        }
    }

    static func choose(model: AppModel) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = L("选择存放笔记、待办和收藏的文件夹。", "Choose a folder for notes, to-dos and favorites.")
        panel.prompt = L("使用", "Use")
        guard panel.runInFront() == .OK, let url = panel.url else { return }
        use(url, model: model)
    }

    static func use(_ url: URL, model: AppModel) {
        var merging = true
        if url.standardizedFileURL != model.folder.root.standardizedFileURL,
           AppModel.holdsData(url), AppModel.holdsData(model.folder.root) {
            let alert = NSAlert()
            alert.messageText = L("这个文件夹里已经有 ClipDrawer 的数据", "This folder already has ClipDrawer data")
            alert.informativeText = L("可以直接使用那里的数据，或把当前的数据也合并进去。当前文件夹里的内容不会被删除。", "You can use the data that is there, or merge your current data into it. Nothing is deleted from the current folder.")
            alert.addButton(withTitle: L("直接使用", "Use As Is"))
            alert.addButton(withTitle: L("合并", "Merge"))
            alert.addButton(withTitle: L("取消", "Cancel"))
            switch alert.runInFront() {
            case .alertFirstButtonReturn: merging = false
            case .alertSecondButtonReturn: merging = true
            default: return
            }
        }
        model.useFolder(url, merging: merging)
    }
}
