import XCTest
@testable import GaussEngine

final class PercentageArithmeticTests: XCTestCase {
    private var engine: GaussEngine!

    override func setUpWithError() throws { engine = try GaussEngine() }

    private func assertNumber(_ input: String, _ expected: Double, file: StaticString = #filePath, line: UInt = #line) {
        guard case .number(let value) = engine.evaluateLine(input).value else {
            return XCTFail("Expected a number for \(input)", file: file, line: line)
        }
        XCTAssertEqual(value, expected, accuracy: 1e-12, input, file: file, line: line)
    }

    func testOrdinaryArithmeticUsesFractionsInBothOperandPositions() {
        let examples: [(String, Double)] = [
            ("10% / 1", 0.1), ("10% / 2", 0.05), ("1 / 10%", 10),
            ("10% * 1", 0.1), ("1 * 10%", 0.1), ("10% / 5%", 2),
            ("10% * 10%", 0.01), ("10% + 5%", 0.15), ("10% - 5%", 0.05),
            ("100 + 10%", 100.1), ("100 - 10%", 99.9),
            ("10% + 1", 1.1), ("10% - 1", -0.9), ("1 - 10%", 0.9),
            ("10% ^ 2", 0.01), ("2 ^ 100%", 2),
        ]
        for (input, expected) in examples { assertNumber(input, expected) }
    }

    func testGroupingSignsZeroAndScientificNotation() {
        let examples: [(String, Double)] = [
            ("(10%) / (2)", 0.05), ("(10% + 5%) * 2", 0.3),
            ("10% / 2 / 5", 0.01), ("1 / (10% * 2)", 5),
            ("-10% / 2", -0.05), ("10% / -2", -0.05), ("-10% * -2", 0.2),
            ("0% / 1", 0), ("0 * 10%", 0), ("1e2% / 2", 0.5),
        ]
        for (input, expected) in examples { assertNumber(input, expected) }
        XCTAssertEqual(engine.evaluateLine("1 / 0%").value, .infinity(false))
        XCTAssertEqual(engine.evaluateLine("-10% / 0").value, .infinity(true))
    }

    func testVariablesReferencesAndCompoundAssignmentsRetainMagnitude() {
        let results = engine.evaluateDocument("rate = 10%\nrate / 1\n@1 / 2\nrate *= 2\nrate / 1")
        XCTAssertEqual(results[0].value, .percentage(10))
        XCTAssertEqual(results[1].value, .number(0.1))
        XCTAssertEqual(results[2].value, .number(0.05))
        XCTAssertEqual(results[3].value, .number(0.2))
        XCTAssertEqual(results[4].value, .number(0.2))
        XCTAssertEqual(engine.evaluateDocument("10%\nprev / 1").last?.value, .number(0.1))
    }

    func testExplicitPercentagePhrasesKeepTheirRelativeMeaning() {
        assertNumber("10% of 100", 10)
        assertNumber("10% on 100", 110)
        assertNumber("10% off 100", 90)
        assertNumber("20% of 10%", 0.02)
        for assignment in ["rate = 10%", "rate = 10"] {
            let values = engine.evaluateDocument(assignment + "\nrate of 100\nrate on 100\nrate off 100")
            XCTAssertEqual(values.dropFirst().map(\.value), [.number(10), .number(110), .number(90)])
        }
        XCTAssertEqual(engine.evaluateLine("10% is what % of 20%").value, .percentage(50))
        assertNumber("20% of what is 10%", 0.5)
    }

    func testCurrenciesAndUnitsUseTheSameOperandOrder() {
        XCTAssertEqual(engine.evaluateLine("10% * $100").value, .currency(10, "USD"))
        XCTAssertEqual(engine.evaluateLine("$100 + 10%").value, .currency(100.1, "USD"))
        XCTAssertEqual(engine.evaluateLine("10% / $2").value, .currency(0.05, "USD"))
        let value = engine.evaluateLine("10% * 100 km").value
        XCTAssertEqual(value.numericValue, 10)
        XCTAssertEqual(engine.evaluateLine("100 km * 10%").value, value)
    }

    func testFunctionsAndDocumentAggregatesUseFractionalValues() {
        let examples: [(String, Double)] = [
            ("sum", 0.6), ("mean", 0.2), ("avg", 0.2), ("median", 0.2),
            ("product", 0.006), ("min", 0.1), ("max", 0.3), ("count", 3),
        ]
        for (function, expected) in examples { assertNumber(function + "(10%,20%,30%)", expected) }
        assertNumber("sqrt(25%)", 0.5)
        let sum = engine.evaluateDocument("10%\n20%\nsum").last!.value.numericValue!
        XCTAssertEqual(sum, 0.3, accuracy: 1e-12)
        let average = engine.evaluateDocument("10%\n20%\naverage").last!.value.numericValue!
        XCTAssertEqual(average, 0.15, accuracy: 1e-12)
    }

    func testFormattingDoesNotRescaleArithmeticTwice() {
        XCTAssertEqual(engine.evaluateLine("10%").formatted, "10 %")
        XCTAssertEqual(engine.evaluateLine("10% / 1").formatted, "0.1")
        XCTAssertEqual(engine.evaluateLine("1 / 10%").formatted, "10")
        XCTAssertEqual(Value.percentage(10).numericValue, 0.1)
    }
}
