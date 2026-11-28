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
            offstage handoff begin|take|resume --window ID
            offstage handoff end --window ID --operation TOKEN
            offstage screenshot [--window ID] -o FILE
            offstage record start | record stop | recordings
            offstage mark "Step summary"
            offstage workbench
            """)
            return
        }

        do {
            let reply = try LocalControl.send(parse(arguments))
            emit(reply)
            exit(reply.ok ? 0 : 1)
        } catch {
            emit(Reply(error: error as? OffstageError ?? OffstageError("cli_error", OffstageError.systemMessage(error))))
            exit(1)
        }
    }

    static func parse(_ arguments: [String]) throws -> Request {
        let invalid = OffstageError("usage", "Invalid arguments. Run offstage --help for usage.")
        let handoff: [String: Request.Command] = [
            "begin": .handoffBegin, "end": .handoffEnd, "take": .handoffTake, "resume": .handoffResume,
        ]
        let command: Request.Command
        var tokens = arguments.dropFirst()
        switch arguments[0] {
        case "handoff":
            guard let action = tokens.popFirst(), let target = handoff[action] else { throw invalid }
            command = target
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
        default:
            guard let target = Request.Command(rawValue: arguments[0]),
                  target != .recordStart, target != .recordStop, !handoff.values.contains(target)
            else { throw invalid }
            command = target
        }
        var request = Request(command)
        let needsWindow = command == .release || handoff.values.contains(command)
        while let argument = tokens.popFirst() {
            switch argument {
            case "--window" where needsWindow || command == .place || command == .screenshot:
                guard request.window == nil, let value = tokens.popFirst(), let id = UInt32(value) else {
                    throw invalid
                }
                request.window = id
            case "--operation" where command == .handoffEnd:
                guard request.operation == nil, let value = tokens.popFirst(),
                      let operation = UUID(uuidString: value) else { throw invalid }
                request.operation = operation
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
        if needsWindow && request.window == nil { throw invalid }
        switch command {
        case .place where (request.window == nil) == (request.app == nil),
             .wait where request.app == nil,
             .handoffEnd where request.operation == nil,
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
