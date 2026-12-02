import XCTest
@testable import GaussEngine

final class AggregateFunctionTests: XCTestCase {
    private var engine: GaussEngine!

    override func setUpWithError() throws {
        engine = try GaussEngine()
    }

    func testAllAggregateFunctions() {
        let cases: [(String, Double)] = [
            ("sum(1,2,3)", 6), ("mean(1,2,3)", 2), ("avg(1,2,3)", 2),
            ("median(4,1,3,2)", 2.5), ("median(9,1,3)", 3),
            ("product(2,3,4)", 24), ("min(-3,-1,-2)", -3),
            ("max(-3,-1,-2)", -1), ("count(3,3,3)", 3),
        ]
        for (input, expected) in cases {
            XCTAssertEqual(engine.evaluateLine(input).value, .number(expected), input)
        }
    }

    func testNumericSyntaxAndWhitespace() {
        XCTAssertEqual(engine.evaluateLine("SUM( -1e3, +.5, +2E2 )").value, .number(-799.5))
        XCTAssertEqual(engine.evaluateLine("product(-2,3,-4)").value, .number(24))
        XCTAssertEqual(engine.evaluateLine("product(-2,0,4)").value, .number(0))
        XCTAssertEqual(engine.evaluateLine("sum(1,234)").value, .number(235))
    }

    func testSingleValueLists() {
        for function in ["sum", "mean", "avg", "median", "product", "min", "max"] {
            XCTAssertEqual(engine.evaluateLine("\(function)(-2.5)").value, .number(-2.5), function)
        }
        XCTAssertEqual(engine.evaluateLine("count(-2.5)").value, .number(1))
    }

    func testEmptyListIdentitiesAndUndefinedStatistics() {
        XCTAssertEqual(engine.evaluateLine("sum()").value, .number(0))
        XCTAssertEqual(engine.evaluateLine("product()").value, .number(1))
        XCTAssertEqual(engine.evaluateLine("count()").value, .number(0))
        for function in ["mean", "avg", "median", "min", "max"] {
            XCTAssertEqual(engine.evaluateLine("\(function)()").value, .undefined, function)
        }
    }

    func testCompositionAndArgumentExpressions() {
        XCTAssertEqual(engine.evaluateLine("2 * sum(1+2, product(3,4), -5)").value, .number(20))
        XCTAssertEqual(engine.evaluateLine("sqrt(sum(4,5))").value, .number(3))
        XCTAssertEqual(engine.evaluateLine("sum((1+2), (3*4))").value, .number(15))
        let results = engine.evaluateDocument("x = 5\ny = sum(x,2)\nmean(y,3)")
        XCTAssertEqual(results.map(\.value), [.number(5), .number(7), .number(5)])
    }

    func testMalformedCallsDoNotShowPartialResults() {
        for input in [
            "sum(", "sum(1", "sum(1,", "sum(1,)", "sum(,1)", "sum(1,,2)",
            "sum(1 2)", "sum(1+,2)", "sum(1+)", "sum((1+2,3)",
            "sum(1,2)3", "sum(1,2))", "sum(1,2) + median(",
            "x = sum(1,)", "x = sum(1,2)3", "sum(1,) in km",
        ] {
            XCTAssertEqual(engine.evaluateLine(input).value, .undefined, input)
        }
    }

    func testInvalidArgumentsAreNotSilentlyDropped() {
        for function in ["sum", "mean", "avg", "median", "product", "min", "max", "count"] {
            for args in ["1,missing,3", "1,$2", "1,2km", "1,20%", "1,1/0"] {
                XCTAssertEqual(engine.evaluateLine("\(function)(\(args))").value, .undefined, "\(function)(\(args))")
            }
        }
    }

    func testLegacyDocumentAggregatesStillWork() {
        for keyword in ["sum", "total"] {
            XCTAssertEqual(engine.evaluateDocument("10\n20\n\(keyword)").last?.value, .number(30))
        }
        for keyword in ["avg", "average"] {
            XCTAssertEqual(engine.evaluateDocument("10\n20\n\(keyword)").last?.value, .number(15))
        }
    }

    func testExistingFunctionsAndColorsRetainTheirSyntax() {
        XCTAssertEqual(engine.evaluateLine("root(3,27)").value, .number(3))
        XCTAssertEqual(engine.evaluateLine("sqrt(144)").value, .number(12))
        XCTAssertEqual(engine.evaluateLine("rgb(255,87,51)").value, .color(.rgb(255,87,51)))
    }

    func testCommaTokensAndAggregateAutocomplete() {
        let tokenizer = Tokenizer(definitions: engine.definitions)
        XCTAssertEqual(tokenizer.tokenize("sum(1,2)"), [.identifier("sum"), .leftParen, .number(1), .comma, .number(2), .rightParen])
        XCTAssertTrue(engine.completionProvider.completions(for: "med").contains("median"))
        XCTAssertTrue(engine.completionProvider.completions(for: "pro").contains("product"))
    }
}
