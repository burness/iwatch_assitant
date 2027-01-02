import XCTest
@testable import WristNote
import WristNoteCore

private final class DeepSeekURLProtocolStub: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class DeepSeekSummaryServiceTests: XCTestCase {
    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DeepSeekURLProtocolStub.self]
        return URLSession(configuration: configuration)
    }

    private func requestBody(_ request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4_096)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: 4_096)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }

    func testSummarizeUsesJSONModeAndParsesSummary() async throws {
        DeepSeekURLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.deepseek.com/chat/completions")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")

            let body = try XCTUnwrap(self.requestBody(request))
            let json = try XCTUnwrap(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            XCTAssertEqual(json["model"] as? String, "deepseek-flash")
            XCTAssertEqual(
                (json["response_format"] as? [String: Any])?["type"] as? String,
                "json_object"
            )
            XCTAssertEqual(
                (json["thinking"] as? [String: Any])?["type"] as? String,
                "disabled"
            )
            let messages = json["messages"] as? [[String: Any]]
            let userPrompt = messages?.last?["content"] as? String ?? ""
            XCTAssertTrue(userPrompt.contains("2027-01-02 16:50:00"))
            XCTAssertTrue(userPrompt.contains("calendarProposals"))

            let responseBody = """
            {
              "choices": [{
                "message": {
                  "content": "{\\"title\\":\\"发布计划\\",\\"tldr\\":\\"讨论了上线时间。\\",\\"keyPoints\\":[\\"确定发布日\\"],\\"decisions\\":[],\\"actions\\":[],\\"openQuestions\\":[],\\"kind\\":\\"meeting\\",\\"calendarProposals\\":[{\\"title\\":\\"发布评审\\",\\"start\\":\\"2027-01-03T09:00:00+08:00\\",\\"end\\":null,\\"isAllDay\\":false,\\"location\\":null,\\"notes\\":null,\\"sourceStart\\":0,\\"sourceEnd\\":2}]}"
                },
                "finish_reason": "stop"
              }]
            }
            """
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(responseBody.utf8))
        }
        defer { DeepSeekURLProtocolStub.handler = nil }

        let service = DeepSeekSummaryService(
            session: makeSession(),
            apiKeyProvider: { "sk-test" },
            modelProvider: { "deepseek-flash" }
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let reference = calendar.date(
            from: DateComponents(year: 2027, month: 1, day: 2, hour: 16, minute: 50)
        )!
        let summary = try await service.summarize(
            transcript: [TranscriptSegment(start: 0, end: 2, text: "今天讨论发布计划。")],
            duration: 60,
            context: SummaryContext(
                referenceDate: reference,
                timeZoneIdentifier: calendar.timeZone.identifier
            )
        )

        XCTAssertEqual(summary.title, "发布计划")
        XCTAssertEqual(summary.tldr, "讨论了上线时间。")
        XCTAssertEqual(summary.keyPoints, ["确定发布日"])
        XCTAssertEqual(summary.calendarProposals.count, 1)
        XCTAssertEqual(summary.calendarProposals.first?.title, "发布评审")
    }

    func testMissingKeyProducesActionableError() async {
        let service = DeepSeekSummaryService(
            session: makeSession(),
            apiKeyProvider: { nil },
            modelProvider: { "deepseek-flash" }
        )
        do {
            _ = try await service.summarize(transcript: [], duration: 1)
            XCTFail("Expected missingAPIKey")
        } catch {
            XCTAssertEqual(
                (error as? LocalizedError)?.errorDescription,
                "尚未配置 DeepSeek API Key。请到 设置 → AI 整理（DeepSeek）填写。"
            )
        }
    }

    func testUnauthorizedResponseIsMappedToKeyError() async {
        DeepSeekURLProtocolStub.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data("{\"error\":{\"message\":\"invalid key\"}}".utf8))
        }
        defer { DeepSeekURLProtocolStub.handler = nil }

        let service = DeepSeekSummaryService(
            session: makeSession(),
            apiKeyProvider: { "sk-bad" },
            modelProvider: { "deepseek-flash" }
        )
        do {
            _ = try await service.summarize(transcript: [], duration: 1)
            XCTFail("Expected HTTP 401")
        } catch {
            XCTAssertEqual(
                (error as? LocalizedError)?.errorDescription,
                "DeepSeek API Key 无效或已过期，请到「设置 → AI 整理」重新填写。"
            )
        }
    }
}
