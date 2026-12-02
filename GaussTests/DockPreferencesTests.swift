import Cocoa
import XCTest
@testable import Gauss

final class DockPreferencesTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "GaussDockPreferencesTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testExistingInstallGainsDockAccessWithoutLosingMenuBar() {
        let visibility = Settings(defaults: defaults).appVisibility
        XCTAssertEqual(visibility, .both)
        XCTAssertTrue(visibility.showsDock)
        XCTAssertTrue(visibility.showsMenuBar)
    }

    func testVisibilityChoicePersistsAcrossSettingsInstances() {
        let settings = Settings(defaults: defaults)
        for mode in AppVisibility.allCases {
            settings.appVisibility = mode
            XCTAssertEqual(Settings(defaults: defaults).appVisibility, mode)
        }
    }

    func testInvalidStoredModeFallsBackToAccessibleDefault() {
        defaults.set("unknown-mode", forKey: "appVisibility")
        XCTAssertEqual(Settings(defaults: defaults).appVisibility, .both)
    }

    func testEveryModeHasAnEntryPoint() {
        for mode in AppVisibility.allCases {
            XCTAssertTrue(mode.showsDock || mode.showsMenuBar, mode.rawValue)
        }
        XCTAssertFalse(AppVisibility.menuBar.showsDock)
        XCTAssertFalse(AppVisibility.dock.showsMenuBar)
    }

    func testDockMenuKeepsPreferencesAndQuitAccessible() {
        let delegate = AppDelegate()
        let menu = delegate.makeApplicationMenu()
        let appMenu = menu.items.first?.submenu
        let preferences = appMenu?.items.first(where: { $0.keyEquivalent == "," })
        let quit = appMenu?.items.first(where: { $0.keyEquivalent == "q" })
        XCTAssertNotNil(preferences?.action)
        XCTAssertTrue(preferences?.target === delegate)
        XCTAssertEqual(quit?.action, #selector(NSApplication.terminate(_:)))
        XCTAssertTrue(quit?.target === NSApp)
    }
}
