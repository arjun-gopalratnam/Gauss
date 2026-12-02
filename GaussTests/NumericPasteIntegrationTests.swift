import XCTest
import GaussEngine
@testable import Gauss

final class NumericPasteIntegrationTests: XCTestCase {
    func testGroupedSpreadsheetRowCanBeSummed() throws {
        let list = NumericPasteNormalizer.normalize("1,234\t2,345")
        XCTAssertEqual(list, "(1234,2345)")
        let engine = try GaussEngine()
        XCTAssertEqual(engine.evaluateLine("sum" + list).value, .number(3579))
    }

    func testPastedListWorksWithEveryAggregateName() throws {
        let list = NumericPasteNormalizer.normalize("1 2 3 4")
        let engine = try GaussEngine()
        let examples: [(String, Double)] = [
            ("sum", 10), ("mean", 2.5), ("avg", 2.5), ("median", 2.5),
            ("product", 24), ("min", 1), ("max", 4), ("count", 4),
        ]
        for (name, expected) in examples {
            XCTAssertEqual(engine.evaluateLine(name + list).value, .number(expected), name)
        }
    }

    func testPastedFunctionArgumentsRemainArguments() throws {
        let input = NumericPasteNormalizer.normalize("sum(1,234)")
        XCTAssertEqual(input, "sum(1,234)")
        XCTAssertEqual(try GaussEngine().evaluateLine(input).value, .number(235))
    }

    func testGroupedArithmeticPasteCanBeEvaluated() throws {
        let input = NumericPasteNormalizer.normalize("1,234 + 2,345")
        XCTAssertEqual(try GaussEngine().evaluateLine(input).value, .number(3579))
    }

    func testTabsPastedInsideExistingFunctionDoNotAddNestedList() throws {
        let arguments = NumericPasteNormalizer.normalize("1\t2\t3", insideParentheses: true)
        XCTAssertEqual(arguments, "1,2,3")
        XCTAssertEqual(try GaussEngine().evaluateLine("sum(" + arguments + ")").value, .number(6))
        let grouped = NumericPasteNormalizer.normalize("1,234\t2,345", insideParentheses: true)
        XCTAssertEqual(grouped, "1234,2345")
        XCTAssertEqual(try GaussEngine().evaluateLine("sum(" + grouped + ")").value, .number(3579))
    }
}
