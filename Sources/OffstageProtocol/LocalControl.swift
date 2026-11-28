import Darwin
import Dispatch
import Foundation

public enum LocalControl {
    public static var directory: URL {
        if let override = ProcessInfo.processInfo.environment["OFFSTAGE_RUNTIME_DIR"] {
            return URL(filePath: override, directoryHint: .isDirectory)
        }
        return URL.applicationSupportDirectory.appending(path: "offstage/run")
    }

    static func socketError() -> OffstageError {
        OffstageError("local_socket", String(cString: strerror(errno)))
    }

    static func withAddress<T>(_ body: (UnsafePointer<sockaddr>, socklen_t) -> T) throws -> T {
        let path = directory.appending(path: "control.sock").path.utf8CString
        var address = sockaddr_un()
        guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else {
            throw OffstageError("socket_path", "Socket path is too long: \(directory.path)")
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.offset(of: \.sun_path)! + path.count)
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(length)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.map(UInt8.init(bitPattern:))) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, length) }
        }
    }

    static func newSocket() throws -> Int32 {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw socketError() }
        return fd
    }

    static func readLine(from fd: Int32) throws -> Data {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else {
                if count < 0 { throw socketError() }
                throw OffstageError("connection_closed", "The local connection closed before the reply was complete.")
            }
            let part = buffer.prefix(count)
            if let end = part.firstIndex(of: 10) {
                result.append(contentsOf: part[..<end])
                return result
            }
            result.append(contentsOf: part)
        }
    }

    static func write<T: Encodable>(_ value: T, to fd: Int32) throws {
        var option: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &option, socklen_t(MemoryLayout.size(ofValue: option)))
        var payload = try JSONEncoder().encode(value)
        payload.append(10)
        try payload.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: sent), buffer.count - sent)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw socketError() }
                sent += count
            }
        }
    }

    public static func send(_ request: Request) throws -> Reply {
        let fd = try newSocket()
        defer { close(fd) }
        guard try withAddress({ connect(fd, $0, $1) }) == 0 else {
            throw OffstageError("host_unavailable", "Could not connect to offstage. Open offstage.app first.")
        }
        try write(request, to: fd)
        return try JSONDecoder().decode(Reply.self, from: readLine(from: fd))
    }
}

public final class ControlServer {
    private let listener: DispatchSourceRead
    private let lock: Int32
    private let path: String

    public init(handle: @escaping @Sendable (Request) async -> Reply) throws {
        let directory = LocalControl.directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        path = directory.appending(path: "control.sock").path
        lock = open(directory.appending(path: "host.lock").path, O_CREAT | O_CLOEXEC | O_RDWR, 0o600)
        guard lock >= 0 else { throw LocalControl.socketError() }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            close(lock)
            throw OffstageError("host_running", "offstage is already running.")
        }
        do {
            unlink(path)
            let fd = try LocalControl.newSocket()
            do {
                guard try LocalControl.withAddress({ bind(fd, $0, $1) }) == 0,
                      listen(fd, 8) == 0 else { throw LocalControl.socketError() }
            } catch {
                close(fd)
                throw error
            }
            listener = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global())
            listener.setEventHandler {
                let client = accept(fd, nil, nil)
                guard client >= 0 else { return }
                DispatchQueue.global().async {
                    do {
                        let request = try JSONDecoder().decode(Request.self, from: LocalControl.readLine(from: client))
                        Task {
                            try? LocalControl.write(await handle(request), to: client)
                            close(client)
                        }
                    } catch {
                        try? LocalControl.write(Reply(error: OffstageError("invalid_request", OffstageError.systemMessage(error))),
                                                to: client)
                        close(client)
                    }
                }
            }
            listener.setCancelHandler { close(fd) }
            listener.resume()
        } catch {
            close(lock)
            throw error
        }
    }

    deinit {
        listener.cancel()
        unlink(path)
        close(lock)
    }
}
