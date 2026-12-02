import Cocoa
import XCTest
@testable import Gauss

final class PasteNormalizationTests: XCTestCase {
    func testGroupedNumbersAndArithmetic() {
        let cases = [
            "1,234": "1234",
            "1,234 + 2,345": "1234 + 2345",
            "-1,234.50 + .5": "-1234.50 + .5",
            "1,234.5e-2 * 2E3": "1234.5e-2 * 2E3",
            "12,345,678": "12345678",
            "1,234% * 2": "1234% * 2",
        ]
        for (input, expected) in cases {
            XCTAssertEqual(NumericPasteNormalizer.normalize(input), expected, input)
        }
    }

    func testWhitespaceListsAndSignedScientificValues() {
        let cases = [
            "1 2 3": "(1,2,3)",
            "  1\t2\t3  ": "(1,2,3)",
            "1,234\t2,345": "(1234,2345)",
            "-1.5\t+2e3\t.25": "(-1.5,+2e3,.25)",
            "-1 2 -3": "(-1,2,-3)",
        ]
        for (input, expected) in cases {
            XCTAssertEqual(NumericPasteNormalizer.normalize(input), expected, input)
        }
    }

    func testExpressionsAndProseAreNotGuessedToBeLists() {
        let unchanged = [
            "1 -2", "1 +2", "1 - 2", "1 + 2 * 3", "1e3 + .5", "123", ".5",
            "invoice 1,234", "12,34", "1234,567", "1,23,456", "1,2,3", "1,234.5.6",
            "sum(1,2,3)", "sum(1,234)", "(1,2,3)", "rgb(1,234,5)", "\"1,234\"",
        ]
        for input in unchanged {
            XCTAssertEqual(NumericPasteNormalizer.normalize(input), input, input)
        }
    }

    func testNewlineDocumentsRetainTheirRows() {
        XCTAssertEqual(NumericPasteNormalizer.normalize("1,234\n2,345\nsum"), "1234\n2345\nsum")
        XCTAssertEqual(NumericPasteNormalizer.normalize("1 2\r\n3 4"), "1 2\r\n3 4")
        XCTAssertEqual(NumericPasteNormalizer.normalize("1,234\n"), "1234\n")
    }

    func testExistingFunctionContextKeepsArgumentCommas() {
        XCTAssertEqual(NumericPasteNormalizer.normalize("1,234", insideParentheses: true), "1,234")
        XCTAssertEqual(NumericPasteNormalizer.normalize("1\t2\t3", insideParentheses: true), "1,2,3")
        XCTAssertEqual(NumericPasteNormalizer.normalize("1 2 3", insideParentheses: true), "1,2,3")
        XCTAssertEqual(NumericPasteNormalizer.normalize("1,234\t2,345", insideParentheses: true), "1234,2345")
        XCTAssertEqual(NumericPasteNormalizer.normalize("1,234\n2,345", insideParentheses: true), "1,234\n2,345")
    }

    func testSelectionReplacementUsesItsStartContext() {
        let document = "sum(9,8)"
        XCTAssertEqual(NumericPasteNormalizer.normalize("1,234", in: document, replacing: NSRange(location: 4, length: 3)), "1,234")
        XCTAssertEqual(NumericPasteNormalizer.normalize("1,234", in: document, replacing: NSRange(location: 0, length: 8)), "1234")
        XCTAssertEqual(NumericPasteNormalizer.normalize("1\t2\t3", in: document, replacing: NSRange(location: 4, length: 3)), "1,2,3")
        XCTAssertEqual(NumericPasteNormalizer.normalize("1,234", in: "\"abc\"", replacing: NSRange(location: 2, length: 0)), "1,234")
    }

    func testPasteIsOneUndoableReplacement() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                              styleMask: [.titled], backing: .buffered, defer: true)
        let view = CalcTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        window.contentView = view
        window.makeFirstResponder(view)
        view.string = "before"
        view.setSelectedRange(NSRange(location: 0, length: 6))
        let undo = try XCTUnwrap(view.undoManager)
        undo.removeAllActions()
        view.insertNormalizedPaste("1,234\t2,345")
        XCTAssertEqual(view.string, "(1234,2345)")
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        XCTAssertEqual(view.string, "before")
        undo.redo()
        XCTAssertEqual(view.string, "(1234,2345)")
    }
}
