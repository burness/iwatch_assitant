import Foundation
import Network
import Darwin
import WristNoteCore

/// Serves uploads from the Watch's high-level URLSession client.
///
/// watchOS blocks raw NWConnection networking for normal apps (TN3135), so
/// the Watch side speaks HTTP through URLSession. The iPhone listener still
/// uses Network.framework, where low-level networking is allowed.
@MainActor
final class PhoneLocalSyncServer: ObservableObject {
    enum State: Equatable {
        case stopped
        case waiting
        case receiving
        case failed(String)
    }

    @Published private(set) var state: State = .stopped
    @Published private(set) var receivedCount = 0
    @Published private(set) var lastMessage: String?

    /// Returns true only when the recording was imported (or already existed).
    /// The Watch receives HTTP 200 only in that case.
    var onIncomingFile: ((IncomingWatchRecording) -> Bool)?

    private final class Receiver: @unchecked Sendable {
        let connection: NWConnection
        var headerBuffer = Data()
        var recordingID: UUID?
        var startedAt: Date?
        var duration: TimeInterval = 0
        var fileHandle: FileHandle?
        var temporaryURL: URL?
        var bytesRemaining = 0
        var hasClosed = false

        init(connection: NWConnection) {
            self.connection = connection
        }
    }

    private let queue = DispatchQueue(label: "com.burness.wristnote.local-sync")
    private var listener: NWListener?
    private var receivers: [ObjectIdentifier: Receiver] = [:]

    var isListening: Bool {
        listener != nil
    }

    var statusText: String {
        switch state {
        case .stopped:
            return "未开启"
        case .waiting:
            return lastMessage ?? "等待 Apple Watch 连接…"
        case .receiving:
            return lastMessage ?? "正在接收录音…"
        case .failed(let message):
            return message
        }
    }

    func start() {
        guard listener == nil else { return }
        receivedCount = 0
        guard let ipv4 = localIPv4Address() else {
            state = .failed("iPhone 未连接 Wi‑Fi，无法开启直传")
            return
        }
        let port = UInt16.random(in: 50_000...60_000)
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            state = .failed("无法选择本地直传端口")
            return
        }
        lastMessage = "等待 Apple Watch 连接…"
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true

        do {
            let listener = try NWListener(using: parameters, on: nwPort)
            let service = LocalSyncService(ipv4: ipv4, port: port)
            listener.service = NWListener.Service(
                name: service.serviceName,
                type: LocalSyncProtocol.serviceType
            )
            listener.stateUpdateHandler = { [weak self] newState in
                Task { @MainActor in self?.handleListenerState(newState) }
            }
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            self.listener = listener
            state = .waiting
            print("WristNotePhone: local sync listener starting ip=\(ipv4) port=\(port)")
            listener.start(queue: queue)
        } catch {
            lastMessage = "无法启动本地直连：\(error.localizedDescription)"
            state = .failed(lastMessage ?? "无法启动本地直连")
        }
    }

    func stop() {
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil

        for receiver in Array(receivers.values) {
            cleanup(receiver, deleteTemporaryFile: true)
        }
        receivers.removeAll()
        state = .stopped
        lastMessage = nil
    }

    private func handleListenerState(_ newState: NWListener.State) {
        switch newState {
        case .ready:
            if state != .receiving { state = .waiting }
        case .failed(let error):
            listener?.cancel()
            listener = nil
            let message = "无法启动本地直连：\(error.localizedDescription)"
            state = .failed(message)
            lastMessage = message
        case .waiting(let error):
            state = .failed("本地直连未就绪：\(error.localizedDescription)")
        default:
            break
        }
    }

    private func accept(_ connection: NWConnection) {
        guard listener != nil else {
            connection.cancel()
            return
        }

        let receiver = Receiver(connection: connection)
        print("WristNotePhone: local sync connection accepted")
        receivers[ObjectIdentifier(connection)] = receiver
        connection.stateUpdateHandler = { [weak self] newState in
            Task { @MainActor in self?.handleConnectionState(newState, receiver: receiver) }
        }
        connection.start(queue: queue)
    }

    private func handleConnectionState(
        _ newState: NWConnection.State,
        receiver: Receiver
    ) {
        guard !receiver.hasClosed else { return }
        switch newState {
        case .ready:
            state = .receiving
            lastMessage = "手表已连接，正在接收录音…"
            receiveHeader(for: receiver)
        case .failed(let error):
            cleanup(receiver, deleteTemporaryFile: true)
            state = .waiting
            lastMessage = "连接中断：\(error.localizedDescription)"
        case .cancelled:
            cleanup(receiver, deleteTemporaryFile: true)
            if listener != nil, state == .receiving { state = .waiting }
        default:
            break
        }
    }

    private func receiveHeader(for receiver: Receiver) {
        receiver.connection.receive(
            minimumIncompleteLength: 1,
            maximumLength: 4_096
        ) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                self?.handleHeaderChunk(
                    data,
                    isComplete: isComplete,
                    error: error,
                    receiver: receiver
                )
            }
        }
    }

    private func handleHeaderChunk(
        _ data: Data?,
        isComplete: Bool,
        error: NWError?,
        receiver: Receiver
    ) {
        guard !receiver.hasClosed else { return }
        if let data, !data.isEmpty {
            receiver.headerBuffer.append(data)
        }

        let separator = Data("\r\n\r\n".utf8)
        if let range = receiver.headerBuffer.range(of: separator) {
            let headerData = receiver.headerBuffer.subdata(in: 0..<range.lowerBound)
            let remainder = receiver.headerBuffer.subdata(
                in: range.upperBound..<receiver.headerBuffer.count
            )
            receiver.headerBuffer = Data()
            beginRequest(headerData: headerData, remainder: remainder, receiver: receiver)
        } else if error != nil || isComplete || receiver.headerBuffer.count > 16_384 {
            reject(receiver, status: "400 Bad Request", message: "HTTP 请求头不完整")
        } else {
            receiveHeader(for: receiver)
        }
    }

    private func beginRequest(headerData: Data, remainder: Data, receiver: Receiver) {
        guard let text = String(data: headerData, encoding: .utf8) else {
            reject(receiver, status: "400 Bad Request", message: "HTTP 请求头编码无效")
            return
        }
        let lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            reject(receiver, status: "400 Bad Request", message: "缺少 HTTP 请求行")
            return
        }
        let requestParts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard requestParts.count >= 3,
              requestParts[0] == "POST",
              let components = URLComponents(string: "http://wristnote.local\(requestParts[1])"),
              components.path.hasPrefix("/recording/"),
              let recordingID = UUID(uuidString: String(components.path.dropFirst("/recording/".count)))
        else {
            reject(receiver, status: "404 Not Found", message: "无效的录音上传地址")
            return
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }

        guard let startedString = components.queryItems?.first(where: { $0.name == "startedAt" })?.value,
              let startedSeconds = Double(startedString),
              let durationString = components.queryItems?.first(where: { $0.name == "duration" })?.value,
              let duration = Double(durationString),
              let lengthString = headers["content-length"],
              let length = Int(lengthString),
              length > 0,
              length <= LocalSyncProtocol.maxAudioByteCount
        else {
            reject(receiver, status: "400 Bad Request", message: "录音请求头无效")
            return
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wristnote-localsync-\(recordingID.uuidString).m4a")
        try? FileManager.default.removeItem(at: url)
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: url) else {
            reject(receiver, status: "500 Internal Server Error", message: "无法创建录音临时文件")
            return
        }

        receiver.recordingID = recordingID
        receiver.startedAt = Date(timeIntervalSince1970: startedSeconds)
        receiver.duration = max(0, duration)
        receiver.temporaryURL = url
        receiver.fileHandle = handle
        receiver.bytesRemaining = length

        if headers["expect"]?.lowercased().contains("100-continue") == true {
            receiver.connection.send(
                content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8),
                contentContext: .defaultMessage,
                isComplete: false,
                completion: .contentProcessed { _ in }
            )
        }

        if !remainder.isEmpty {
            appendAudio(remainder, receiver: receiver)
        } else {
            receiveBody(receiver)
        }
    }

    private func receiveBody(_ receiver: Receiver) {
        guard !receiver.hasClosed, receiver.bytesRemaining > 0 else {
            if receiver.bytesRemaining == 0 { finishFile(receiver) }
            return
        }
        let maximumLength = min(64 * 1024, receiver.bytesRemaining)
        receiver.connection.receive(
            minimumIncompleteLength: 1,
            maximumLength: maximumLength
        ) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self, !receiver.hasClosed else { return }
                if let data, !data.isEmpty {
                    self.appendAudio(data, receiver: receiver)
                } else if error != nil || isComplete {
                    self.reject(receiver, status: "400 Bad Request", message: "录音传输中断")
                } else {
                    self.receiveBody(receiver)
                }
            }
        }
    }

    private func appendAudio(_ data: Data, receiver: Receiver) {
        let count = min(data.count, receiver.bytesRemaining)
        guard count > 0 else { return }
        let chunk = data.subdata(in: 0..<count)
        do {
            try receiver.fileHandle?.write(contentsOf: chunk)
        } catch {
            reject(receiver, status: "500 Internal Server Error", message: "写入录音失败")
            return
        }
        receiver.bytesRemaining -= count
        if receiver.bytesRemaining == 0 {
            finishFile(receiver)
        } else {
            receiveBody(receiver)
        }
    }

    private func finishFile(_ receiver: Receiver) {
        guard let recordingID = receiver.recordingID,
              let startedAt = receiver.startedAt,
              let url = receiver.temporaryURL
        else {
            reject(receiver, status: "400 Bad Request", message: "录音内容不完整")
            return
        }
        try? receiver.fileHandle?.close()
        receiver.fileHandle = nil

        let incoming = IncomingWatchRecording(
            recordingID: recordingID,
            startedAt: startedAt,
            duration: receiver.duration,
            temporaryAudioURL: url
        )
        let accepted = onIncomingFile?(incoming) ?? false
        if accepted {
            receivedCount += 1
            lastMessage = "已收到 \(receivedCount) 条录音"
            state = .waiting
            print("WristNotePhone: local sync received id=\(recordingID.uuidString)")
        } else {
            lastMessage = "录音导入失败，等待设备重试…"
            state = .waiting
        }

        sendResponse(
            receiver,
            status: accepted ? "200 OK" : "500 Internal Server Error",
            body: accepted ? "OK\n" : "ERR\n",
            deleteTemporaryFile: !accepted
        )
    }

    private func reject(_ receiver: Receiver, status: String, message: String) {
        guard !receiver.hasClosed else { return }
        lastMessage = message
        state = listener == nil ? .stopped : .waiting
        sendResponse(receiver, status: status, body: "ERR\n", deleteTemporaryFile: true)
    }

    private func sendResponse(
        _ receiver: Receiver,
        status: String,
        body: String,
        deleteTemporaryFile: Bool
    ) {
        let bodyData = Data(body.utf8)
        let headers = "HTTP/1.1 \(status)\r\n" +
            "Content-Type: text/plain; charset=utf-8\r\n" +
            "Content-Length: \(bodyData.count)\r\n" +
            "Connection: close\r\n\r\n"
        var response = Data(headers.utf8)
        response.append(bodyData)
        receiver.connection.send(
            content: response,
            contentContext: .defaultMessage,
            isComplete: true,
            completion: .contentProcessed { [weak self] _ in
                Task { @MainActor in
                    self?.cleanup(receiver, deleteTemporaryFile: deleteTemporaryFile)
                }
            }
        )
    }

    private func cleanup(_ receiver: Receiver, deleteTemporaryFile: Bool) {
        guard !receiver.hasClosed else { return }
        receiver.hasClosed = true
        receiver.connection.stateUpdateHandler = nil
        receiver.connection.cancel()
        try? receiver.fileHandle?.close()
        receiver.fileHandle = nil
        if deleteTemporaryFile, let url = receiver.temporaryURL {
            try? FileManager.default.removeItem(at: url)
        }
        receivers.removeValue(forKey: ObjectIdentifier(receiver.connection))
    }

    /// The Bonjour instance name must include an address that the Watch can
    /// use directly. Prefer Wi-Fi (en0) over other interfaces on the phone.
    private func localIPv4Address() -> String? {
        var addressPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addressPointer) == 0, let first = addressPointer else {
            return nil
        }
        defer { freeifaddrs(first) }

        var candidates: [(name: String, address: String)] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            defer { pointer = current.pointee.ifa_next }
            guard let address = current.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(cString: current.pointee.ifa_name)
            if name.hasPrefix("lo") { continue }
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(
                address,
                socklen_t(address.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            ) == 0 else { continue }
            let ip = String(cString: hostname)
            if ip == "0.0.0.0" || ip.hasPrefix("169.254.") { continue }
            candidates.append((name, ip))
        }
        return candidates.first(where: { $0.name == "en0" })?.address
            ?? candidates.first?.address
    }
}
