import AppKit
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
    @State private var checksAutomatically: Bool
    private let updater: Updater?

    public init(model: AppModel, updater: Updater? = nil) {
        self.model = model
        self.updater = updater
        _checksAutomatically = State(initialValue: updater?.checksAutomatically ?? false)
        settings = model.settings
    }

    public var body: some View {
        Form {
            Section("打开方式") {
                Toggle("鼠标移到屏幕顶端并向下滚动", isOn: $settings.opensByScrolling)
                if hasNotch { Toggle("鼠标停在刘海或灵动岛上", isOn: $settings.opensAtNotch) }
                Toggle("显示菜单栏图标", isOn: $settings.showsMenuBarIcon)
                Toggle("开机启动", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
            }
            if let updater {
                Section("更新") {
                    LabeledContent("当前版本 \(updater.version)") {
                        Button("检查更新…") { updater.check() }
                    }
                    Toggle("每天自动检查", isOn: $checksAutomatically)
                        .onChange(of: checksAutomatically) { updater.checksAutomatically = checksAutomatically }
                    Text("有新版时会先问你，点“安装”后才更新。历史、笔记和设置都会保留。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("面板") {
                Picker("主题", selection: $settings.theme) {
                    ForEach(Theme.allCases) { Text($0.title).tag($0) }
                }
                ForEach(Column.allCases) { column in
                    Toggle("显示\(column.title)", isOn: Binding(
                        get: { !settings.hiddenColumns.contains(column.rawValue) },
                        set: { settings.setVisible(column, $0) }))
                    .disabled(settings.visibleColumns == [column])
                }
                Picker("剪贴板历史保留", selection: $settings.historyLimit) {
                    ForEach(AppSettings.historyLimits, id: \.self) { Text("\($0) 条").tag($0) }
                }
                .onChange(of: settings.historyLimit) { model.applyHistoryLimit() }
            }
            Section("截图") {
                ShortcutPicker(settings: settings)
                if let problem = settings.captureShortcutProblem {
                    Text(problem).font(.caption).foregroundStyle(.red)
                }
                LabeledContent("屏幕录制权限") {
                    if canCapture {
                        Text("已允许").foregroundStyle(.secondary)
                    } else {
                        Button("去系统设置打开…") { ScreenCapture.openSystemSettings() }
                    }
                }
            }
            Section("存储与同步") {
                LabeledContent("笔记、待办和收藏") {
                    Text(displayPath).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
                HStack {
                    if let drive = AppModel.iCloudDrive {
                        Button("使用 iCloud Drive") { FolderChooser.use(FolderChooser.iCloudFolder(in: drive), model: model) }
                    }
                    Button("选择文件夹…") { FolderChooser.choose(model: model) }
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([model.folder.root]) }
                }
                Text("另一台 Mac 选择同一个 iCloud 文件夹就能同步。剪贴板历史只存在这台 Mac 上。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("导入 Unclutter 笔记…") { importNotes() }
            }
            Section("剪贴板权限") {
                Text(pasteboardStatus).font(.callout)
                Button("打开“隐私与安全性”设置") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
                }
            }
            if let message { Text(message).foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
        // These can change while this window stays open.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            opensAtLogin = SMAppService.mainApp.status == .enabled
            pasteboardStatus = Self.currentPasteboardStatus
            canCapture = ScreenCapture.isAllowed
            hasNotch = NotchTrigger.isAvailable
        }
    }

    private var displayPath: String {
        model.folder.root == model.localFolder ? "只存本机" : (model.folder.root.path as NSString).abbreviatingWithTildeInPath
    }

    private static var currentPasteboardStatus: String {
        guard #available(macOS 15.4, *) else { return "这个系统版本不限制读取剪贴板。" }
        switch NSPasteboard.general.accessBehavior {
        case .alwaysDeny: return "系统已禁止 ClipDrawer 读取剪贴板，历史不会更新。请在系统设置里改为允许。"
        case .ask: return "系统每次都会询问。请在系统设置里把 ClipDrawer 改为允许。"
        case .alwaysAllow: return "已允许读取剪贴板。"
        default: return "系统还没有限制 ClipDrawer 读取剪贴板。"
        }
    }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            message = SMAppService.mainApp.status == .requiresApproval
                ? "还需要在“系统设置 > 通用 > 登录项”里允许 ClipDrawer。" : nil
        } catch {
            message = "设置开机启动失败：\(error.localizedDescription)"
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func importNotes() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "选择 Unclutter 的笔记文件夹。笔记会复制一份，原文件不变。"
        panel.prompt = "导入"
        panel.directoryURL = FolderChooser.unclutterNotes
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let count = model.importNotes(from: url) {
            message = count == 0 ? "没有找到新的笔记。" : "已导入 \(count) 条笔记。"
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
        alert.messageText = "把笔记、待办和收藏放进 iCloud Drive？"
        alert.informativeText = "会在 iCloud Drive 里建一个“\(folderName)”文件夹，另一台 Mac 选择同一个文件夹就能同步。剪贴板历史始终只存在这台 Mac 上。之后可以在设置里更改。"
        alert.addButton(withTitle: "使用 iCloud Drive")
        alert.addButton(withTitle: "只存本机")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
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
        panel.message = "选择存放笔记、待办和收藏的文件夹。"
        panel.prompt = "使用"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        use(url, model: model)
    }

    static func use(_ url: URL, model: AppModel) {
        var merging = true
        if url.standardizedFileURL != model.folder.root.standardizedFileURL,
           AppModel.holdsData(url), AppModel.holdsData(model.folder.root) {
            let alert = NSAlert()
            alert.messageText = "这个文件夹里已经有 ClipDrawer 的数据"
            alert.informativeText = "可以直接使用那里的数据，或把当前的数据也合并进去。当前文件夹里的内容不会被删除。"
            alert.addButton(withTitle: "直接使用")
            alert.addButton(withTitle: "合并")
            alert.addButton(withTitle: "取消")
            switch alert.runModal() {
            case .alertFirstButtonReturn: merging = false
            case .alertSecondButtonReturn: merging = true
            default: return
            }
        }
        model.useFolder(url, merging: merging)
    }
}
