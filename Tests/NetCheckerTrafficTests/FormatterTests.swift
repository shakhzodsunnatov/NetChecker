import XCTest
@testable import NetCheckerTrafficCore

final class FormatterTests: XCTestCase {
    // MARK: - JSON

    func testJSONKeepsKeyOrderAndNumbers() {
        let json = #"{"b":1.10,"a":[],"n":{"id":12345678901234567890,"list":[1,2]},"e":{}}"#
        XCTAssertEqual(JSONFormatter.format(json), """
        {
          "b": 1.10,
          "a": [],
          "n": {
            "id": 12345678901234567890,
            "list": [
              1,
              2
            ]
          },
          "e": {}
        }
        """)
    }

    func testJSONReadableStrings() {
        XCTAssertEqual(
            JSONFormatter.format(#"["https:\/\/a.b","\u041f\u0440\u0438\u0432\u0435\u0442","\ud83d\ude00","a\"{,}\n"]"#),
            "[\n  \"https://a.b\",\n  \"Привет\",\n  \"😀\",\n  \"a\\\"{,}\\n\"\n]"
        )
    }

    func testFormattedJSONStaysEquivalent() throws {
        let json = #"{"a":"\u0022quoted\u0022 \\ \u0000","b":[{"c":null},true,-1.5e10],"":{"x":"}"}} "#
        let formatted = try XCTUnwrap(JSONFormatter.format(json))
        let original = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary
        XCTAssertEqual(try JSONSerialization.jsonObject(with: Data(formatted.utf8)) as? NSDictionary, original)
        XCTAssertEqual(JSONFormatter.format(formatted), formatted)
    }

    func testInvalidJSONIsNotFormatted() {
        XCTAssertNil(JSONFormatter.format("{\"a\": }"))
        XCTAssertNil(JSONFormatter.format(""))
    }

    func testJSONHidesSecrets() {
        XCTAssertEqual(
            JSONFormatter.format(#"{"Password":{"a":[1]},"login":"x"}"#, hiding: JSONFormatter.sensitiveFields),
            "{\n  \"Password\": \"***\",\n  \"login\": \"x\"\n}"
        )
    }

    // MARK: - Full API

    func testFullAPIText() {
        let text = FullAPIFormatter.text(for: makeRecord())
        let time = text.components(separatedBy: "\n").first { $0.hasPrefix("Time: ") } ?? ""
        XCTAssertEqual(text, """
        ══════ REQUEST ══════

        [POST] https://api.test.com/v1/login?key=abc&page=2

        \(time)

        ── Headers ──
        Authorization: Bearer token123
        X-App: 1

        ── Body ──
        {
          "password": "qwerty"
        }

        ══════ RESPONSE ══════

        Status: 200 | 13 B

        ── Headers ──
        Content-Type: application/json

        ── Body ──
        {
          "ok": true
        }

        """)
        XCTAssertTrue(time.hasSuffix(" | 250 ms"), time)
    }

    func testFullAPITextWithoutSecrets() {
        let text = FullAPIFormatter.text(for: makeRecord(), hidingSecrets: true)
        for secret in ["token123", "qwerty", "abc"] { XCTAssertFalse(text.contains(secret), secret) }
        XCTAssertTrue(text.contains("page=2"))
    }

    func testFullAPITextOfSeveralRequestsIsInSendingOrder() throws {
        let first = makeRecord(path: "/first", at: 0), second = makeRecord(path: "/second", at: 5)
        let text = FullAPIFormatter.text(for: [second, first])
        let firstRange = try XCTUnwrap(text.range(of: "/first")), secondRange = try XCTUnwrap(text.range(of: "/second"))
        XCTAssertLessThan(firstRange.lowerBound, secondRange.lowerBound)
        XCTAssertTrue(text.contains("▌ 2 / 2"))
    }

    func testFileNameHasNoPathSeparators() {
        let name = FullAPIFormatter.fileName(for: [makeRecord(path: "/a/b/../../c d")])
        XCTAssertFalse(name.contains("/"))
        XCTAssertFalse(name.contains(" "))
        XCTAssertTrue(name.hasPrefix("POST_"))
        XCTAssertTrue(name.hasSuffix(".txt"))
    }

    // MARK: - Telegram

    func testTelegramCodeBlockKeepsTheText() {
        XCTAssertEqual(TelegramMessage.codeBlock("a+b & c=d?\nпривет\n"), "```\na+b & c=d?\nпривет\n```")
    }

    func testTelegramCodeBlockIsNotClosedByTheText() {
        XCTAssertEqual(TelegramMessage.codeBlock("a\n```\nb"), "```\na\n``\u{200B}`\nb\n```")
    }

    // MARK: - Helpers

    private func makeRecord(path: String = "/v1/login?key=abc&page=2", at time: TimeInterval = 0) -> TrafficRecord {
        var record = TrafficRecord(
            timestamp: Date(timeIntervalSince1970: 1_700_000_000 + time),
            request: RequestData(
                url: URL(string: "https://api.test.com\(path.replacingOccurrences(of: " ", with: "%20"))")!,
                method: .post,
                headers: ["X-App": "1", "Authorization": "Bearer token123"],
                body: Data(#"{"password":"qwerty"}"#.utf8)
            )
        )
        record.complete(
            with: ResponseData(
                statusCode: 200,
                headers: ["Content-Type": "application/json"],
                body: Data(#"{"ok": true} "#.utf8)
            ),
            at: record.timestamp.addingTimeInterval(0.25)
        )
        return record
    }
}
