import Foundation

enum AppLanguage: String, CaseIterable {
    case chinese = "zh-Hans"
    case english = "en"

    private static let key = "interfaceLanguage"
    private(set) static var current: Self = load()
    func select() {
        save()
        Self.current = self
    }
    static func load(from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .chinese
    }
    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.key)
    }
    var title: String { L(self == .chinese ? .chinese : .english) }
}

enum CopyKey: String, CaseIterable {
    case shelfTitle, loginError, up, down, remove, addApps, display, automatic, unavailable, minimize,
        loginPending, login, checkNetwork, about, quit, addTitle, add, addHint, skipped, active, running, stopped,
        missing, language, chinese, english, top, bottom, badge, notification, openError, aboutText, offline,
        unreachable, checking, retry, online, reachable, empty, weekly, shortWindow, dragHint, closeShelf, ready,
        fileCount, dragLabel
}

enum Catalog {
    static let strings: [String: [String: String]] = {
        // Use the installed app resource first. SwiftPM bundles it separately in tests.
        guard
            let url = Bundle.main.url(forResource: "Translations", withExtension: "json")
                ?? Bundle.module.url(forResource: "Translations", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let table = try? JSONDecoder().decode([String: [String: String]].self, from: data)
        else { return [:] }
        return table
    }()

    static func text(_ key: CopyKey, language: AppLanguage) -> String {
        let entry = strings[key.rawValue]
        return entry?[language.rawValue] ?? entry?["en"] ?? key.rawValue
    }
}

func L(_ key: CopyKey, _ arguments: String...) -> String {
    let format = Catalog.text(key, language: .current)
    return arguments.isEmpty ? format : String(format: format, arguments: arguments)
}
