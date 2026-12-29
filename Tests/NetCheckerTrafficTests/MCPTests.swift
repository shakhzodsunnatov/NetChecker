import XCTest
@testable import NetCheckerTrafficCore

@MainActor
final class MCPTests: XCTestCase {

    // MARK: - MCPLogEntry Codable

    func testMCPLogEntryEncoding() throws {
        let entry = MCPLogEntry(
            operationType: .apiCall,
            source: MCPSourceInfo(
                toolName: "claude-code",
                sessionId: "test-session"
            ),
            payload: .networkCall(MCPNetworkPayload(
                url: "https://api.example.com/users",
                method: "GET",
                statusCode: 200,
                responseBody: "{\"id\": 1}"
            )),
            severity: .info,
            tags: ["test"]
        )

        let data = try JSONEncoder().encode(entry)
        let decoded = try JSONDecoder().decode(MCPLogEntry.self, from: data)

        XCTAssertEqual(decoded.operationType, .apiCall)
        XCTAssertEqual(decoded.source.toolName, "claude-code")
        XCTAssertEqual(decoded.severity, .info)
        XCTAssertEqual(decoded.tags, ["test"])
    }

    func testMCPLogEntryWithFlowContext() throws {
        let flowId = UUID()
        let entry = MCPLogEntry(
            operationType: .fileWrite,
            source: MCPSourceInfo(toolName: "cursor", sessionId: "s1"),
            flowContext: MCPFlowContext(
                flowId: flowId,
                flowName: "Login Feature",
                sequenceNumber: 3
            ),
            payload: .fileOperation(MCPFilePayload(
                filePath: "/src/login.swift",
                operation: "write",
                lineCount: 42
            ))
        )

        let data = try JSONEncoder().encode(entry)
        let decoded = try JSONDecoder().decode(MCPLogEntry.self, from: data)

        XCTAssertEqual(decoded.flowContext?.flowId, flowId)
        XCTAssertEqual(decoded.flowContext?.flowName, "Login Feature")
        XCTAssertEqual(decoded.flowContext?.sequenceNumber, 3)
    }

    // MARK: - MCPPayload Variants

    func testNetworkPayloadCodable() throws {
        let payload = MCPPayload.networkCall(MCPNetworkPayload(
            url: "https://api.test.com",
            method: "POST",
            statusCode: 201,
            requestBody: "{\"name\": \"test\"}",
            responseBody: "{\"id\": 42}"
        ))

        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(MCPPayload.self, from: data)

        if case .networkCall(let net) = decoded {
            XCTAssertEqual(net.url, "https://api.test.com")
            XCTAssertEqual(net.method, "POST")
            XCTAssertEqual(net.statusCode, 201)
        } else {
            XCTFail("Expected networkCall payload")
        }
    }

    func testCommandPayloadCodable() throws {
        let payload = MCPPayload.commandResult(MCPCommandPayload(
            command: "swift build",
            exitCode: 0,
            stdout: "Build complete!",
            duration: 5.2
        ))

        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(MCPPayload.self, from: data)

        if case .commandResult(let cmd) = decoded {
            XCTAssertEqual(cmd.command, "swift build")
            XCTAssertEqual(cmd.exitCode, 0)
        } else {
            XCTFail("Expected commandResult payload")
        }
    }

    func testTestPayloadCodable() throws {
        let payload = MCPPayload.testResult(MCPTestPayload(
            testName: "testLogin",
            testSuite: "AuthTests",
            passed: false,
            errorMessage: "Expected 200 got 401"
        ))

        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(MCPPayload.self, from: data)

        if case .testResult(let test) = decoded {
            XCTAssertEqual(test.testName, "testLogin")
            XCTAssertFalse(test.passed)
        } else {
            XCTFail("Expected testResult payload")
        }
    }

    // MARK: - MCPRequestParser

    private func parse(_ raw: String) -> MCPHTTPRequest? {
        guard case .complete(let request) = MCPRequestParser.parse(Data(raw.utf8), maxBodySize: 100) else { return nil }
        return request
    }

    private func rejection(_ raw: String) -> Int? {
        guard case .invalid(let response) = MCPRequestParser.parse(Data(raw.utf8), maxBodySize: 100) else { return nil }
        return response.statusCode
    }

    func testParseValidHTTPRequest() {
        let request = parse("POST /log HTTP/1.1\r\nContent-Type: application/json\r\nContent-Length: 14\r\n\r\n{\"test\": true}")

        XCTAssertEqual(request?.method, "POST")
        XCTAssertEqual(request?.path, "/log")
        XCTAssertEqual(request?.headers["content-type"], "application/json")
        XCTAssertEqual(request?.body, Data(#"{"test": true}"#.utf8))
    }

    func testParseGETRequest() {
        let request = parse("GET /status?limit=5 HTTP/1.1\r\nHost: localhost:9876\r\n\r\n")

        XCTAssertEqual(request?.method, "GET")
        XCTAssertEqual(request?.cleanPath, "/status")
        XCTAssertEqual(request?.queryInt("limit"), 5)
        XCTAssertNil(request?.body)
    }

    func testParserWaitsForTheRestOfTheRequest() {
        for raw in ["POST /log HTTP/1.1\r\nContent-Type: application/json\r\n",
                    "POST /log HTTP/1.1\r\nContent-Length: 14\r\n\r\n{\"test\""] {
            guard case .incomplete = MCPRequestParser.parse(Data(raw.utf8)) else {
                return XCTFail("Запрос пришёл не полностью, а парсер его уже разобрал: \(raw)")
            }
        }
    }

    func testParserRejectsBadRequests() {
        XCTAssertEqual(rejection("nonsense\r\n\r\n"), 400)
        XCTAssertEqual(rejection("POST / HTTP/1.1\r\nContent-Length: -5\r\n\r\n"), 400)
        XCTAssertEqual(rejection("POST / HTTP/1.1\r\nContent-Length: 101\r\n\r\n"), 413)
        XCTAssertEqual(rejection("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n"), 411)
    }

    // MARK: - Доступ к серверу

    func testServerRefusesWebPagesAndWrongTokens() {
        func refusal(_ headers: [String: String], token: String? = nil) -> Int? {
            let request = MCPHTTPRequest(method: "GET", path: "/records", headers: headers, body: nil)
            return MCPServer.refusal(for: request, token: token)?.statusCode
        }
        XCTAssertNil(refusal(["host": "192.168.1.5:9876"]))
        XCTAssertNil(refusal(["host": "localhost:9876"]))
        XCTAssertNil(refusal(["host": "my-iphone.local:9876"]))
        XCTAssertEqual(refusal(["host": "evil.example:9876"]), 403)
        XCTAssertEqual(refusal(["host": "localhost:9876", "origin": "https://evil.example"]), 403)
        XCTAssertEqual(refusal(["host": "localhost:9876"], token: "secret"), 401)
        XCTAssertNil(refusal(["host": "localhost:9876", "authorization": "Bearer secret"], token: "secret"))
    }

    func testErrorsFilterFindsServerErrorsBeforeApplyingTheLimit() async throws {
        let store = TrafficStore.shared
        store.clear()
        defer { store.clear() }
        for index in 0..<10 {
            var record = TrafficRecord(request: RequestData(url: URL(string: "https://api.test.com/\(index)")!))
            record.complete(with: ResponseData(statusCode: index == 0 ? 500 : 200))
            store.add(record)
        }
        let request = MCPHTTPRequest(method: "GET", path: "/records?filter=errors&limit=3", headers: [:], body: nil)
        let response = await MCPRouter().handle(request)
        let json = try JSONSerialization.jsonObject(with: XCTUnwrap(response.body)) as? [String: Any]
        XCTAssertEqual(json?["returned"] as? Int, 1)
    }

    func testToolNameWithSpacesDoesNotCrash() {
        let entry = MCPLogEntry(
            operationType: .commandExecution,
            source: MCPSourceInfo(toolName: "my tool / [x]", sessionId: "s1"),
            payload: .raw("text")
        )
        XCTAssertEqual(MCPRecordMapper.record(from: entry).url.scheme, "mcp")
    }

    // MARK: - MCPSchemaValidator

    func testValidateStatusCodeMismatch() {
        let entry = MCPLogEntry(
            operationType: .apiCall,
            source: MCPSourceInfo(toolName: "test", sessionId: "s1"),
            payload: .networkCall(MCPNetworkPayload(
                url: "https://api.test.com",
                method: "GET",
                statusCode: 500
            )),
            expectations: MCPExpectations(expectedStatusCode: 200)
        )

        let validated = MCPSchemaValidator.validate(entry)

        XCTAssertFalse(validated.expectations?.met ?? true)
        XCTAssertEqual(validated.expectations?.violations?.count, 1)
        XCTAssertEqual(validated.expectations?.violations?.first?.field, "statusCode")
        XCTAssertEqual(validated.expectations?.violations?.first?.expected, "200")
        XCTAssertEqual(validated.expectations?.violations?.first?.actual, "500")
    }

    func testValidateMissingFields() {
        let entry = MCPLogEntry(
            operationType: .apiCall,
            source: MCPSourceInfo(toolName: "test", sessionId: "s1"),
            payload: .networkCall(MCPNetworkPayload(
                url: "https://api.test.com",
                method: "GET",
                statusCode: 200,
                responseBody: "{\"token\": \"abc\"}"
            )),
            expectations: MCPExpectations(
                expectedStatusCode: 200,
                expectedFields: ["token", "refreshToken", "expiresIn"]
            )
        )

        let validated = MCPSchemaValidator.validate(entry)

        // token есть, refreshToken и expiresIn — нет
        let violations = validated.expectations?.violations ?? []
        XCTAssertEqual(violations.count, 2)

        let violatedFields = Set(violations.map { $0.field })
        XCTAssertTrue(violatedFields.contains("refreshToken"))
        XCTAssertTrue(violatedFields.contains("expiresIn"))
    }

    func testValidateNoViolationsWhenExpectationsMet() {
        let entry = MCPLogEntry(
            operationType: .apiCall,
            source: MCPSourceInfo(toolName: "test", sessionId: "s1"),
            payload: .networkCall(MCPNetworkPayload(
                url: "https://api.test.com",
                method: "GET",
                statusCode: 200,
                responseBody: "{\"token\": \"abc\", \"refreshToken\": \"def\"}"
            )),
            expectations: MCPExpectations(
                expectedStatusCode: 200,
                expectedFields: ["token", "refreshToken"]
            )
        )

        let validated = MCPSchemaValidator.validate(entry)
        XCTAssertTrue(validated.expectations?.met ?? false)
    }

    func testValidateTestFailure() {
        let entry = MCPLogEntry(
            operationType: .testExecution,
            source: MCPSourceInfo(toolName: "test", sessionId: "s1"),
            payload: .testResult(MCPTestPayload(
                testName: "testLogin",
                passed: false,
                errorMessage: "Auth failed"
            )),
            expectations: MCPExpectations()
        )

        let validated = MCPSchemaValidator.validate(entry)

        let violations = validated.expectations?.violations ?? []
        XCTAssertEqual(violations.count, 1)
        XCTAssertEqual(violations.first?.field, "testPassed")
    }

    // MARK: - MCPOperationType

    func testOperationTypeProperties() {
        XCTAssertTrue(MCPOperationType.apiCall.isNetworkRelated)
        XCTAssertTrue(MCPOperationType.webhookReceived.isNetworkRelated)
        XCTAssertFalse(MCPOperationType.fileRead.isNetworkRelated)
        XCTAssertFalse(MCPOperationType.testExecution.isNetworkRelated)
    }

    // MARK: - MCPSeverity

    func testSeverityComparable() {
        XCTAssertTrue(MCPSeverity.debug < MCPSeverity.info)
        XCTAssertTrue(MCPSeverity.info < MCPSeverity.warning)
        XCTAssertTrue(MCPSeverity.warning < MCPSeverity.error)
        XCTAssertTrue(MCPSeverity.error < MCPSeverity.critical)
    }

    // MARK: - TrafficRecord Conversion

    func testMCPLogEntryToTrafficRecord() {
        let entry = MCPLogEntry(
            operationType: .apiCall,
            source: MCPSourceInfo(toolName: "claude-code", sessionId: "s1"),
            payload: .networkCall(MCPNetworkPayload(
                url: "https://api.example.com/users",
                method: "GET",
                statusCode: 200,
                responseBody: "{\"users\": []}"
            )),
            tags: ["auth"]
        )

        let record = MCPRecordMapper.record(from: entry)

        XCTAssertEqual(record.url.absoluteString, "https://api.example.com/users")
        XCTAssertEqual(record.method, .get)
        XCTAssertEqual(record.statusCode, 200)
        XCTAssertNotNil(record.metadata.mcpSource)
        XCTAssertEqual(record.metadata.mcpSource?.toolName, "claude-code")
        XCTAssertTrue(record.metadata.tags.contains("mcp"))
        XCTAssertTrue(record.metadata.tags.contains("apiCall"))
        XCTAssertTrue(record.metadata.tags.contains("auth"))
    }

    func testFileOperationToTrafficRecord() {
        let entry = MCPLogEntry(
            operationType: .fileWrite,
            source: MCPSourceInfo(toolName: "cursor", sessionId: "s1"),
            payload: .fileOperation(MCPFilePayload(
                filePath: "/src/app.swift",
                operation: "write",
                lineCount: 100
            ))
        )

        let record = MCPRecordMapper.record(from: entry)

        XCTAssertTrue(record.url.absoluteString.contains("mcp://"))
        XCTAssertTrue(record.url.absoluteString.contains("cursor"))
        XCTAssertTrue(record.metadata.tags.contains("fileWrite"))
    }

    // MARK: - TrafficFilter MCP

    func testMCPOnlyFilter() {
        var filter = TrafficFilter()
        filter.onlyMCP = true

        let mcpRecord = createMCPRecord()
        let regularRecord = TrafficRecord(request: RequestData(
            url: URL(string: "https://api.test.com")!
        ))

        let filtered = filter.apply(to: [mcpRecord, regularRecord])

        XCTAssertEqual(filtered.count, 1)
        XCTAssertNotNil(filtered.first?.metadata.mcpSource)
    }

    // MARK: - Helpers

    private func createMCPRecord() -> TrafficRecord {
        let entry = MCPLogEntry(
            operationType: .apiCall,
            source: MCPSourceInfo(toolName: "test-tool", sessionId: "s1"),
            payload: .networkCall(MCPNetworkPayload(
                url: "https://api.test.com/data",
                method: "GET",
                statusCode: 200
            ))
        )
        return MCPRecordMapper.record(from: entry)
    }
}
