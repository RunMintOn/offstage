import Darwin
import Foundation
import OffstageProtocol

@main
struct CLI {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.isEmpty || arguments == ["--help"] || arguments == ["help"] {
            print("""
            offstage status | permissions | enable | disable | rebuild | windows
            offstage wait APP [--timeout SECONDS]
            offstage place APP | place --window ID
            offstage release --window ID
            offstage screenshot [--window ID] -o FILE
            offstage record start | record stop | recordings
            offstage mark "关键步骤"
            offstage workbench
            """)
            return
        }

        do {
            let reply = try LocalControl.send(parse(arguments))
            emit(reply)
            exit(reply.ok ? 0 : 1)
        } catch {
            emit(Reply(error: error as? OffstageError ?? OffstageError("cli_error", error.localizedDescription)))
            exit(1)
        }
    }

    static func parse(_ arguments: [String]) throws -> Request {
        let invalid = OffstageError("usage", "参数无效。运行 offstage --help 查看用法。")
        switch arguments[0] {
        case "record":
            if arguments == ["record", "start"] { return Request(.recordStart) }
            if arguments == ["record", "stop"] { return Request(.recordStop) }
            throw invalid
        case "mark":
            let summary = arguments.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !summary.isEmpty else { throw invalid }
            var request = Request(.mark)
            request.summary = summary
            return request
        default: break
        }
        guard let command = Request.Command(rawValue: arguments[0]),
              command != .recordStart, command != .recordStop else { throw invalid }
        var request = Request(command)
        var tokens = arguments.dropFirst()
        while let argument = tokens.popFirst() {
            switch argument {
            case "--window" where [.place, .release, .screenshot].contains(command):
                guard request.window == nil, let value = tokens.popFirst(), let id = UInt32(value) else {
                    throw invalid
                }
                request.window = id
            case "--timeout" where command == .wait:
                guard let value = tokens.popFirst(), let seconds = Double(value), seconds > 0, seconds <= 120 else {
                    throw invalid
                }
                request.timeout = seconds
            case "-o", "--output":
                guard command == .screenshot, let path = tokens.popFirst() else { throw invalid }
                request.path = URL(fileURLWithPath: path).standardizedFileURL.path
            default:
                guard [.wait, .place].contains(command), request.app == nil, !argument.hasPrefix("-") else {
                    throw invalid
                }
                request.app = argument
            }
        }
        switch command {
        case .place where (request.window == nil) == (request.app == nil),
             .wait where request.app == nil,
             .release where request.window == nil,
             .screenshot where request.path == nil:
            throw invalid
        default:
            return request
        }
    }

    static func emit(_ reply: Reply) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(reply) { print(String(decoding: data, as: UTF8.self)) }
    }
}
