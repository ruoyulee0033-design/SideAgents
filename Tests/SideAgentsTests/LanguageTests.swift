import Foundation
import XCTest

@testable import SideAgents

final class LanguageTests: XCTestCase {
    func testChineseDefaultAndSavedSelection() throws {
        let suite = "SideAgentsTests." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        XCTAssertEqual(AppLanguage.load(from: preferences), .chinese)
        AppLanguage.english.save(to: preferences)
        let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(AppLanguage.load(from: reopened), .english)
        AppLanguage.chinese.save(to: reopened)
        XCTAssertEqual(AppLanguage.load(from: preferences), .chinese)
        preferences.set("unsupported", forKey: "interfaceLanguage")
        XCTAssertEqual(AppLanguage.load(from: preferences), .chinese)
    }

    func testTranslationCoverageAndPlaceholders() throws {
        XCTAssertEqual(Set(Catalog.strings.keys), Set(CopyKey.allCases.map(\.rawValue)))
        for key in CopyKey.allCases {
            let entry = try XCTUnwrap(Catalog.strings[key.rawValue])
            XCTAssertEqual(Set(entry.keys), Set(AppLanguage.allCases.map(\.rawValue)))
            for language in AppLanguage.allCases {
                let value = Catalog.text(key, language: language)
                XCTAssertFalse(value.isEmpty)
                let count = key == .dragLabel ? 2 : ([.badge, .openError, .fileCount].contains(key) ? 1 : 0)
                XCTAssertEqual(value.components(separatedBy: "%@").count - 1, count, key.rawValue)
            }
        }
        XCTAssertNotEqual(Catalog.text(.language, language: .chinese), Catalog.text(.language, language: .english))
    }
}
