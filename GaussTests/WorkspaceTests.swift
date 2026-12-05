import Cocoa
import XCTest
import GaussEngine
@testable import Gauss

final class WorkspaceTests: XCTestCase {
    private var directory: URL!
    private var workspace: CalculatorWorkspaceController?

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("GaussWorkspaceTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workspace {
            try workspace.prepareToQuit()
            workspace.calculators.forEach { $0.window?.close() }
        }
        workspace = nil
        try FileManager.default.removeItem(at: directory)
    }

    private func makeWorkspace() -> CalculatorWorkspaceController {
        let result = CalculatorWorkspaceController(store: WorkspaceStore(directory: directory))
        workspace = result
        return result
    }

    private func editor(_ controller: CalculatorWindowController) throws -> CalcTextView {
        controller.focusEditor()
        return try XCTUnwrap(controller.window?.firstResponder as? CalcTextView)
    }

    func testCommandNOpensIndependentWindowWithoutClearingOriginal() throws {
        let workspace = makeWorkspace()
        try workspace.restore()
        try workspace.present()
        let first = try XCTUnwrap(workspace.activeCalculator)
        let input = try editor(first)
        input.insertText("x = 12\nx * 2", replacementRange: NSRange(location: 0, length: 0))
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: first.window!.windowNumber, context: nil,
            characters: "n", charactersIgnoringModifiers: "n", isARepeat: false, keyCode: 45))
        XCTAssertTrue(input.performKeyEquivalent(with: event))
        XCTAssertEqual(workspace.calculators.count, 2)
        XCTAssertEqual(first.documentText, "x = 12\nx * 2")
        let second = try XCTUnwrap(workspace.activeCalculator)
        XCTAssertNotEqual(first.documentID, second.documentID)
        XCTAssertEqual(second.documentText, "")
        let secondInput = try editor(second)
        secondInput.insertText("x", replacementRange: NSRange(location: 0, length: 0))
        // Independent engines must not resolve the first window's variable.
        XCTAssertEqual(second.evaluatedResults.last?.value, .undefined)
        XCTAssertEqual(first.evaluatedResults.last?.value, .number(24))
    }

    func testQuitImmediatelyAfterTypingRestoresAllWindowsAndFrames() throws {
        let original = makeWorkspace()
        try original.restore()
        try original.present()
        let first = try XCTUnwrap(original.activeCalculator)
        try editor(first).insertText("100 + 23", replacementRange: NSRange(location: 0, length: 0))
        first.window?.setFrame(NSRect(x: 150, y: 150, width: 600, height: 420), display: false)
        let second = try original.newWindow()
        // This empty window must also survive, without waiting for a debounce timer.
        let expected = original.calculators.map(\.savedState)
        try original.prepareToQuit()
        let restored = CalculatorWorkspaceController(store: WorkspaceStore(directory: directory))
        defer { restored.calculators.forEach { $0.window?.close() } }
        try restored.restore()
        XCTAssertEqual(restored.calculators.map(\.documentID), expected.map(\.id))
        XCTAssertEqual(restored.calculators.map(\.documentText), ["100 + 23", ""])
        XCTAssertEqual(restored.activeWindowID, second.documentID)
        XCTAssertEqual(restored.calculators.first?.window?.frame, first.window?.frame)
    }

    func testExplicitlyClosedWindowDoesNotReappear() throws {
        let workspace = makeWorkspace()
        try workspace.restore()
        try workspace.present()
        let firstID = try XCTUnwrap(workspace.activeCalculator?.documentID)
        let second = try workspace.newWindow()
        try editor(second).insertText("closed calculation", replacementRange: NSRange(location: 0, length: 0))
        second.window?.performClose(nil)
        let archive = directory.appendingPathComponent("history/\(second.documentID).gauss")
        XCTAssertEqual(try String(contentsOf: archive, encoding: .utf8), "closed calculation")
        XCTAssertEqual(workspace.calculators.map(\.documentID), [firstID])
        try workspace.prepareToQuit()
        XCTAssertEqual(try WorkspaceStore(directory: directory).load().windows.map(\.id), [firstID])
    }

    func testReopenReusesHiddenOrMinimizedWindowAndFocusesEditor() throws {
        let workspace = makeWorkspace()
        try workspace.restore()
        try workspace.present()
        let original = try XCTUnwrap(workspace.activeCalculator)
        original.window?.orderOut(nil)
        try workspace.present()
        XCTAssertEqual(workspace.calculators.count, 1)
        XCTAssertTrue(original.window?.isVisible == true)
        XCTAssertTrue(original.window?.firstResponder is CalcTextView)
        original.window?.miniaturize(nil)
        try workspace.present()
        XCTAssertFalse(original.window?.isMiniaturized == true)
        XCTAssertTrue(original.window?.firstResponder is CalcTextView)
        original.window?.performClose(nil)
        try workspace.present()
        XCTAssertEqual(workspace.calculators.count, 1)
        XCTAssertNotEqual(workspace.activeCalculator?.documentID, original.documentID)
    }

    func testCurrencyUpdatesReachEveryIndependentWindow() throws {
        let workspace = makeWorkspace()
        try workspace.restore()
        try workspace.present()
        let first = try XCTUnwrap(workspace.activeCalculator)
        try editor(first).insertText("100 USD in EUR", replacementRange: NSRange(location: 0, length: 0))
        let second = try workspace.newWindow()
        try editor(second).insertText("10 USD in EUR", replacementRange: NSRange(location: 0, length: 0))
        workspace.updateCurrencyRates(["USD": 1, "EUR": 2])
        XCTAssertEqual(first.evaluatedResults.last?.value, .currency(200, "EUR"))
        XCTAssertEqual(second.evaluatedResults.last?.value, .currency(20, "EUR"))
    }

    func testWindowMenuSupportsSwitchingAndMinimizing() {
        let delegate = AppDelegate()
        let menu = delegate.makeApplicationMenu()
        let windowMenu = menu.items.first(where: { $0.title == "Window" })?.submenu
        XCTAssertNotNil(windowMenu)
        XCTAssertTrue(windowMenu === NSApp.windowsMenu)
        XCTAssertEqual(windowMenu?.items.first(where: { $0.keyEquivalent == "m" })?.action,
                       #selector(NSWindow.performMiniaturize(_:)))
    }

    func testLegacyNotebookMigrationRetainsOriginalData() throws {
        let legacy = directory.appendingPathComponent("current.gauss")
        try "salary = 42\nsalary * 2".write(to: legacy, atomically: true, encoding: .utf8)
        let store = WorkspaceStore(directory: directory)
        let migrated = try store.load(legacyFrame: "{{100,100},{480,400}}")
        XCTAssertEqual(migrated.windows.first?.text, "salary = 42\nsalary * 2")
        try store.save(migrated)
        XCTAssertEqual(try store.load(), migrated)
        XCTAssertEqual(try String(contentsOf: legacy, encoding: .utf8), "salary = 42\nsalary * 2")
    }

    func testPendingSaveFlushAndEmptyWorkspaceRemainDistinctFromMigration() throws {
        let store = WorkspaceStore(directory: directory)
        let document = SavedCalculatorWindow(text: "last edit")
        let expected = SavedWorkspace(windows: [document], activeWindowID: document.id)
        store.scheduleSave(expected)
        try store.flush()
        XCTAssertEqual(try store.load(), expected)
        try store.save(SavedWorkspace(windows: [], activeWindowID: nil))
        XCTAssertTrue(try store.load().windows.isEmpty)
    }

    func testSaveFailurePreventsClosingOrQuittingWithUnsavedData() throws {
        let workspace = makeWorkspace()
        try workspace.restore()
        try workspace.present()
        let controller = try XCTUnwrap(workspace.activeCalculator)
        try editor(controller).insertText("unsaved edit", replacementRange: NSRange(location: 0, length: 0))
        let blockedFile = directory.appendingPathComponent("workspace.json")
        try FileManager.default.createDirectory(at: blockedFile, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: blockedFile) }
        var errors = 0
        workspace.onError = { _ in errors += 1 }
        controller.window?.performClose(nil)
        XCTAssertEqual(errors, 1)
        XCTAssertEqual(workspace.calculators.count, 1)
        XCTAssertEqual(controller.documentText, "unsaved edit")
        XCTAssertThrowsError(try workspace.prepareToQuit())
    }

    func testCorruptWorkspaceIsReportedInsteadOfOverwritten() throws {
        let file = directory.appendingPathComponent("workspace.json")
        let contents = Data("broken workspace".utf8)
        try contents.write(to: file)
        XCTAssertThrowsError(try WorkspaceStore(directory: directory).load())
        XCTAssertEqual(try Data(contentsOf: file), contents)
    }
}
