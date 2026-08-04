import AppKit
import Foundation

func L(_ key: String) -> String {
    NSLocalizedString(key, bundle: .main, comment: "")
}

enum LanguageController {
    static func applyAndRelaunch(_ language: AppLanguage) {
        UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
        UserDefaults.standard.synchronize()

        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            NSApplication.shared.terminate(nil)
        }
    }
}

extension Locale {
    static var workbench: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "zh-Hans")
    }
}
