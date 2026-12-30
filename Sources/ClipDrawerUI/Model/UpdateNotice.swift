import ClipDrawerCore

/// What a check for updates has to say, except for the update itself.
/// Sparkle says these in alerts that hold the whole app until they are answered: the menu goes grey, and a screenshot
/// started meanwhile covers the screen without reacting to anything. A notice holds nothing, and speaks the
/// language chosen in the settings.
@MainActor
public final class UpdateNotice {
    public enum Reason { case newest, newerThanPublished, needsNewerSystem, other }
    public enum Failure { case notVerified, other }

    let notice = Notice()
    public private(set) var isChecking = false
    private var cancel: () -> Void = {}

    public init() {}

    public func check(cancel: @escaping () -> Void) {
        isChecking = true
        self.cancel = cancel
        showCheck()
    }

    /// Again, when it was closed or is behind the person's back.
    public func showCheck() {
        notice.show(.checking { [weak self] in
            guard let self, isChecking else { return }
            isChecking = false
            cancel()
        })
    }

    /// Takes away only that it is looking. What it found stays to be read.
    public func endCheck() {
        guard isChecking else { return }
        isChecking = false
        notice.hide()
    }

    public func nothingNew(running: String, published: String?, _ reason: Reason) {
        endCheck()
        notice.show(.nothingNew(running: running, published: published, reason))
    }

    public func failed(_ failure: Failure) {
        endCheck()
        notice.show(.updateFailed(failure))
    }

    public func installed() { notice.show(.updateInstalled) }
}

extension Notice.Content {
    static func checking(cancel: @escaping () -> Void) -> Self {
        Self(symbol: "arrow.triangle.2.circlepath", title: L("正在检查更新…", "Checking for updates…"),
             detail: L("可以继续做别的事", "You can go on with your work"), action: (L("取消", "Cancel"), cancel), stays: true)
    }

    static func nothingNew(running: String, published: String?, _ reason: UpdateNotice.Reason) -> Self {
        switch (reason, published) {
        case (.newerThanPublished, let published?):
            Self(symbol: "checkmark.circle", title: L("没有更新的版本", "Nothing newer to install"),
                 detail: L("你用的 \(running) 比公开发布的 \(published) 还新", "Your \(running) is newer than \(published), the latest release"))
        case (.needsNewerSystem, let published?):
            Self(symbol: "exclamationmark.circle", title: L("新版 \(published) 需要更新的 macOS", "\(published) needs a newer macOS"),
                 detail: L("当前版本 \(running) 可以继续使用", "You can keep using \(running)"))
        case (.other, _):
            Self(symbol: "checkmark.circle", title: L("没有可安装的更新", "No update to install"),
                 detail: L("当前版本 \(running)", "You have \(running)"))
        default:
            Self(symbol: "checkmark.circle", title: L("已是最新版本", "You’re up to date"),
                 detail: L("当前版本 \(running)", "You have \(running)"))
        }
    }

    static func updateFailed(_ failure: UpdateNotice.Failure) -> Self {
        switch failure {
        case .notVerified:
            Self(symbol: "exclamationmark.shield", title: L("更新没有通过安全验证", "The update could not be verified"),
                 detail: L("没有安装，当前版本不受影响", "It was not installed. Your version is unchanged"))
        case .other:
            Self(symbol: "exclamationmark.circle", title: L("更新没有完成", "The update did not finish"),
                 detail: L("请检查网络，稍后再试", "Check your connection and try again later"))
        }
    }

    static var updateInstalled: Self {
        Self(symbol: "checkmark.circle", title: L("更新已安装", "The update is installed"),
             detail: L("重新打开 ClipDrawer 后生效", "Open ClipDrawer again to use it"))
    }
}
