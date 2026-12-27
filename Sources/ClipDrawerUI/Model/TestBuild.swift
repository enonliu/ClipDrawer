import Foundation

/// The build that the end-to-end scripts use. It keeps everything in a folder beside the app, so testing it on
/// a Mac where ClipDrawer is in use touches none of the person's files.
enum TestBuild {
    /// nil in the real app.
    static let folder: URL? = Bundle.main.bundleIdentifier?.hasSuffix(".test") == true
        ? Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("ClipDrawer Test Data", isDirectory: true)
        : nil
}
