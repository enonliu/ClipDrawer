import AppKit
import ScreenCaptureKit

/// Pictures of the screen, taken with ScreenCaptureKit.
@MainActor
enum ScreenCapture {
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    static func openSystemSettings() {
        // Puts ClipDrawer in the list there. macOS asks by itself only the first time.
        CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    static func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    /// Everything visible on a screen, without the pointer.
    static func picture(of screen: NSScreen, in content: SCShareableContent) async throws -> CGImage {
        guard let display = content.displays.first(where: { $0.displayID == displayID(screen) }) else {
            throw CocoaError(.featureUnsupported)
        }
        return try await picture(SCContentFilter(display: display, excludingWindows: []),
                                 of: CGRect(origin: .zero, size: screen.frame.size), scale: screen.backingScaleFactor)
    }

    /// `area` is in points from the top left corner of the screen.
    static func picture(_ filter: SCContentFilter, of area: CGRect, scale: CGFloat) async throws -> CGImage {
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = area
        configuration.width = Int((area.width * scale).rounded())
        configuration.height = Int((area.height * scale).rounded())
        configuration.showsCursor = false
        configuration.captureResolution = .best
        configuration.colorSpaceName = CGColorSpace.sRGB
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    /// A screen as it is without ClipDrawer's own windows.
    static func filterWithoutOurWindows(for screen: NSScreen) async throws -> SCContentFilter {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID(screen) }) else {
            throw CocoaError(.featureUnsupported)
        }
        let own = content.applications.filter { $0.processID == getpid() }
        return SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
    }
}
