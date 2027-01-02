import Foundation

public struct WebDAVConfiguration: Sendable {
    public let baseURL: URL
    public let username: String
    public let password: String

    public init(baseURL: URL, username: String, password: String) {
        self.baseURL = baseURL
        self.username = username
        self.password = password
    }
}

public enum WebDAVRecordingSyncError: Error, LocalizedError {
    case invalidConfiguration
    case unauthorized
    case http(status: Int, message: String?)
    case invalidListing
    case invalidMetadata
    case missingAudio

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "WebDAV 地址或账号配置无效（需要 HTTPS 地址）。"
        case .unauthorized:
            return "WebDAV 认证失败，请检查用户名和应用密码。"
        case .http(let status, let message):
            if let message, !message.isEmpty {
                return "WebDAV 请求失败（HTTP \(status)）：\(message)"
            }
            return "WebDAV 请求失败（HTTP \(status)）。"
        case .invalidListing:
            return "无法解析 WebDAV 目录列表。"
        case .invalidMetadata:
            return "WebDAV 中的录音元数据无效。"
        case .missingAudio:
            return "WebDAV 中只有元数据，找不到音频文件。"
        }
    }
}

/// A generic WebDAV synchronization provider. It uses one folder on the
/// server; each recording is stored as `<uuid>.m4a` and `<uuid>.json`.
public final class WebDAVRecordingSyncProvider: RemoteRecordingSyncProvider, @unchecked Sendable {
    private let baseURL: URL
    private let authorization: String
    private let session: URLSession

    public init(configuration: WebDAVConfiguration, session: URLSession = .shared) {
        let base = configuration.baseURL
        self.baseURL = base.absoluteString.hasSuffix("/")
            ? base
            : URL(string: base.absoluteString + "/") ?? base
        let credentials = "\(configuration.username):\(configuration.password)"
        self.authorization = "Basic " + Data(credentials.utf8).base64EncodedString()
        self.session = session
    }

    public var displayName: String { "WebDAV" }

    public func upload(
        recordingID: UUID,
        startedAt: Date,
        duration: TimeInterval,
        audioURL: URL
    ) async throws {
        let audioRequest = authorizedRequest(
            url: baseURL.appendingPathComponent("\(recordingID.uuidString).m4a"),
            method: "PUT"
        )
        var audio = audioRequest
        audio.setValue("audio/mp4", forHTTPHeaderField: "Content-Type")
        let (_, audioResponse) = try await session.upload(for: audio, fromFile: audioURL)
        try validate(audioResponse, data: nil)

        let metadata = WebDAVMetadata(
            recordingID: recordingID.uuidString,
            startedAt: startedAt.timeIntervalSince1970,
            duration: duration
        )
        var detail = authorizedRequest(
            url: baseURL.appendingPathComponent("\(recordingID.uuidString).json"),
            method: "PUT"
        )
        detail.setValue("application/json", forHTTPHeaderField: "Content-Type")
        detail.httpBody = try JSONEncoder().encode(metadata)
        let (data, detailResponse) = try await session.data(for: detail)
        try validate(detailResponse, data: data)
    }

    public func fetchPending(limit: Int = 20) async throws -> [RemoteRecordingPayload] {
        let names = try await listFileNames()
        let metadataNames = names.filter { $0.hasSuffix(".json") }.sorted()
        var payloads: [RemoteRecordingPayload] = []

        for metadataName in metadataNames {
            guard payloads.count < limit else { break }
            guard let recordingID = UUID(
                uuidString: String(metadataName.dropLast(".json".count))
            ) else { continue }
            let audioName = "\(recordingID.uuidString).m4a"
            guard names.contains(audioName) else {
                // Metadata is uploaded after audio, so a metadata-only entry is
                // the leftover of an interrupted delete. Reclaim it.
                try? await deleteNamedFile(metadataName)
                continue
            }

            let (metadataData, metadataResponse) = try await session.data(
                for: authorizedRequest(url: baseURL.appendingPathComponent(metadataName), method: "GET")
            )
            try validate(metadataResponse, data: metadataData)
            guard let metadata = try? JSONDecoder().decode(WebDAVMetadata.self, from: metadataData),
                  metadata.recordingID.uppercased() == recordingID.uuidString.uppercased()
            else { throw WebDAVRecordingSyncError.invalidMetadata }

            let (audioData, audioResponse) = try await session.data(
                for: authorizedRequest(url: baseURL.appendingPathComponent(audioName), method: "GET")
            )
            try validate(audioResponse, data: audioData)
            guard !audioData.isEmpty else { throw WebDAVRecordingSyncError.missingAudio }

            let localURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("wristnote-webdav-\(recordingID.uuidString).m4a")
            try? FileManager.default.removeItem(at: localURL)
            try audioData.write(to: localURL)
            payloads.append(RemoteRecordingPayload(
                recordingID: recordingID,
                startedAt: Date(timeIntervalSince1970: metadata.startedAt),
                duration: max(0, metadata.duration),
                audioURL: localURL
            ))
        }
        return payloads.sorted { $0.startedAt < $1.startedAt }
    }

    public func confirmDelivered(recordingID: UUID) async throws {
        for extensionName in ["m4a", "json"] {
            try await deleteNamedFileWithRetry("\(recordingID.uuidString).\(extensionName)")
        }
    }

    private func deleteNamedFileWithRetry(_ name: String) async throws {
        var lastError: Error?
        for attempt in 0..<2 {
            do {
                try await deleteNamedFile(name)
                return
            } catch {
                lastError = error
                if attempt == 0 {
                    try? await Task.sleep(for: .milliseconds(600))
                }
            }
        }
        if let lastError { throw lastError }
    }

    private func deleteNamedFile(_ name: String) async throws {
        let (data, response) = try await session.data(
            for: authorizedRequest(
                url: baseURL.appendingPathComponent(name),
                method: "DELETE"
            )
        )
        if let http = response as? HTTPURLResponse, http.statusCode == 404 { return }
        try validate(response, data: data)
    }

    private func listFileNames() async throws -> [String] {
        var request = authorizedRequest(url: baseURL, method: "PROPFIND")
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let body = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>
        """
        request.httpBody = Data(body.utf8)
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)

        let hrefs = try WebDAVMultiStatusParser().parse(data)
        return hrefs.compactMap { href in
            guard let url = URL(string: href, relativeTo: baseURL)?.absoluteURL else {
                return nil
            }
            return url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        }
    }

    private func authorizedRequest(url: URL, method: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 60
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        return request
    }

    private func validate(_ response: URLResponse, data: Data?) throws {
        guard let http = response as? HTTPURLResponse else {
            throw WebDAVRecordingSyncError.invalidConfiguration
        }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw WebDAVRecordingSyncError.unauthorized
            }
            let message = data.flatMap { String(data: $0, encoding: .utf8) }
                .map { String($0.prefix(240)) }
            throw WebDAVRecordingSyncError.http(status: http.statusCode, message: message)
        }
    }

    private struct WebDAVMetadata: Codable {
        let recordingID: String
        let startedAt: TimeInterval
        let duration: TimeInterval
    }
}

private final class WebDAVMultiStatusParser: NSObject, XMLParserDelegate {
    private var hrefs: [String] = []
    private var currentHref: String?

    func parse(_ data: Data) throws -> [String] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else { throw WebDAVRecordingSyncError.invalidListing }
        return hrefs
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = (qName ?? elementName).lowercased()
        if name == "href" || name.hasSuffix(":href") {
            currentHref = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentHref? += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = (qName ?? elementName).lowercased()
        if name == "href" || name.hasSuffix(":href"), let href = currentHref {
            hrefs.append(href.trimmingCharacters(in: .whitespacesAndNewlines))
            currentHref = nil
        }
    }
}
