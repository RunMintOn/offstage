import Foundation
import Network

private let loopback = "127.0.0.1"

final class WorkbenchServer: Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "offstage.workbench")

    init(port: UInt16?, route: @escaping @Sendable (String) async -> WebResponse) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(loopback),
                                                     port: port.flatMap(NWEndpoint.Port.init(rawValue:)) ?? .any)
        listener = try NWListener(using: parameters)
        let listener = self.listener
        let queue = self.queue
        listener.newConnectionHandler = { [weak listener] connection in
            guard let port = listener?.port else { connection.cancel(); return }
            connection.start(queue: queue)
            Self.receive(connection, host: "\(loopback):\(port.rawValue)", route: route)
        }
    }

    deinit { listener.cancel() }

    func start() async throws -> (url: URL, port: UInt16) {
        try await withCheckedThrowingContinuation { ready in
            listener.stateUpdateHandler = { [weak listener] state in
                switch state {
                case .ready:
                    guard let listener, let port = listener.port else {
                        ready.resume(throwing: URLError(.cannotConnectToHost))
                        return
                    }
                    listener.stateUpdateHandler = nil
                    ready.resume(returning: (URL(string: "http://\(loopback):\(port.rawValue)")!, port.rawValue))
                case .failed(let error), .waiting(let error):
                    listener?.stateUpdateHandler = nil
                    listener?.cancel()
                    ready.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    private static func receive(_ connection: NWConnection, host: String, buffer: Data = Data(),
                                route: @escaping @Sendable (String) async -> WebResponse) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, closed, error in
            let buffer = buffer + (data ?? Data())
            guard buffer.count <= 16_384, error == nil else { connection.cancel(); return }
            guard let end = buffer.range(of: Data([13, 10, 13, 10])) else {
                if closed { connection.cancel() }
                else { receive(connection, host: host, buffer: buffer, route: route) }
                return
            }
            let lines = String(decoding: buffer[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let request = lines[0].split(separator: " ")
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                let fields = line.split(separator: ":", maxSplits: 1)
                if fields.count == 2 {
                    headers[fields[0].lowercased()] = fields[1].trimmingCharacters(in: .whitespaces)
                }
            }
            let allowedSite = headers["sec-fetch-site"].map { $0 == "same-origin" || $0 == "none" } ?? true
            guard headers["host"] == host, allowedSite else {
                WebResponse.text("403 Forbidden", "This server accepts requests from the local workbench.").send(to: connection)
                return
            }
            guard request.count == 3, request[0] == "GET", request[1].hasPrefix("/") else {
                WebResponse.text("405 Method Not Allowed", "The workbench is read-only.").send(to: connection)
                return
            }
            let path = String(request[1].prefix { $0 != "?" })
            let range = headers["range"]
            Task { await route(path).send(to: connection, range: range) }
        }
    }
}

struct WebResponse: Sendable {
    var status = "200 OK"
    var type: String
    var body = Data()
    var file: URL?

    static func text(_ status: String, _ text: String) -> Self {
        WebResponse(status: status, type: "text/plain; charset=utf-8", body: Data(text.utf8))
    }

    func send(to connection: NWConnection, range: String? = nil) {
        guard let file else {
            let response = header(status: status, length: body.count) + body
            connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        guard let length = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              let handle = try? FileHandle(forReadingFrom: file) else {
            Self.text("404 Not Found", ui("The media file was removed.", "媒体文件已移除。")).send(to: connection)
            return
        }
        let selection = range.flatMap { Self.selection($0, length: length) }
        if range != nil, selection == nil {
            handle.closeFile()
            connection.send(content: header(status: "416 Range Not Satisfiable", length: 0,
                                             extra: "Content-Range: bytes */\(length)\r\n"),
                            completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        let bounds = selection ?? 0..<length
        do { try handle.seek(toOffset: UInt64(bounds.lowerBound)) }
        catch {
            handle.closeFile()
            connection.cancel()
            return
        }
        let headers = "Accept-Ranges: bytes\r\n" + (selection.map {
            "Content-Range: bytes \($0.lowerBound)-\($0.upperBound - 1)/\(length)\r\n"
        } ?? "")
        connection.send(content: header(status: selection == nil ? status : "206 Partial Content",
                                         length: bounds.count, extra: headers),
                        completion: .contentProcessed { error in
            if error == nil { Self.sendFile(handle, remaining: bounds.count, to: connection) }
            else { handle.closeFile(); connection.cancel() }
        })
    }

    private func header(status: String, length: Int, extra: String = "") -> Data {
        Data(("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(length)\r\n" +
              "Connection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n" +
              "Cross-Origin-Resource-Policy: same-origin\r\n" +
              "Content-Security-Policy: default-src 'self'; img-src 'self' blob:; frame-ancestors 'none'\r\n" +
              extra + "\r\n").utf8)
    }

    private static func selection(_ range: String, length: Int) -> Range<Int>? {
        guard length > 0, range.hasPrefix("bytes="), !range.contains(",") else { return nil }
        let pair = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
        guard pair.count == 2 else { return nil }
        if pair[0].isEmpty, let suffix = Int(pair[1]), suffix > 0 {
            return max(0, length - suffix)..<length
        }
        guard let start = Int(pair[0]), start >= 0, start < length,
              let end = pair[1].isEmpty ? length - 1 : Int(pair[1]), end >= start else { return nil }
        return start..<(min(length - 1, end) + 1)
    }

    private static func sendFile(_ handle: FileHandle, remaining: Int, to connection: NWConnection) {
        guard remaining > 0, let data = try? handle.read(upToCount: min(128 * 1024, remaining)), !data.isEmpty else {
            handle.closeFile()
            connection.cancel()
            return
        }
        connection.send(content: data, completion: .contentProcessed { error in
            if error == nil { sendFile(handle, remaining: remaining - data.count, to: connection) }
            else { handle.closeFile(); connection.cancel() }
        })
    }
}
