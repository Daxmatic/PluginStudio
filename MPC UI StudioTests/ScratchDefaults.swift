import Foundation

/// A throwaway UserDefaults suite for one test.
///
/// `UserDefaults(suiteName:)` writes a real `.plist` into ~/Library/Preferences, so a test
/// that never cleans up leaves one file behind per run. Call `remove()` in a `defer`.
struct ScratchDefaults {
    let name: String
    let defaults: UserDefaults

    init(prefix: String = "mpcstudio-test") {
        name = "\(prefix)-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: name)!
    }

    /// Deletes the suite's values and its preferences file.
    func remove() {
        defaults.removePersistentDomain(forName: name)
        let file = URL.libraryDirectory.appending(path: "Preferences/\(name).plist")
        try? FileManager.default.removeItem(at: file)
    }
}
