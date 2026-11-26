import Foundation

enum CodexStatus: Equatable, Sendable {
    case working(active: Int, executing: Int)
    case idle
    case unavailable

    var description: String {
        switch self {
        case .working(let active, let executing):
            executing > 0 ? "Codex 正在执行（\(active) 个对话在工作）" : "Codex 正在思考或回复（\(active) 个对话）"
        case .idle: "Codex 已空闲"
        case .unavailable: "无法读取 Codex 会话日志"
        }
    }
}

struct SessionSnapshot: Sendable {
    let status: CodexStatus
    var sessions: [ActiveSession] = []
}

struct ActiveSession: Sendable {
    let file: URL
    let title: String
    let startedAt: Date
    let isExecuting: Bool

    func elapsedDescription(now: Date) -> String {
        let seconds = Int(exactly: max(0, now.timeIntervalSince(startedAt)).rounded(.down)) ?? 0
        let hours = seconds / 3600
        let minutes = seconds / 60 % 60
        if hours > 0 { return "\(hours) 小时 \(minutes) 分 \(seconds % 60) 秒" }
        if minutes > 0 { return "\(minutes) 分 \(seconds % 60) 秒" }
        return "\(seconds) 秒"
    }
}

private struct SessionEvent: Decodable {
    let type: String
    let payload: Payload?
    let timestamp: String?

    var date: Date? {
        guard let timestamp else { return nil }
        return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(timestamp))
            ?? (try? Date.ISO8601FormatStyle().parse(timestamp))
    }

    struct Payload: Decodable {
        let type: String?
        let turn_id: String?
        let started_at: TimeInterval?
    }
}

private struct SessionLog {
    private static let initialReadLimit = 4 * 1024 * 1024
    private static let maximumLineSize = 4 * 1024 * 1024
    private static let eventType = Data("\"event_msg\"".utf8)
    private static let lifecycleTypes = ["task_started", "turn_started", "task_complete", "turn_complete", "turn_aborted"]
        .map { Data("\"\($0)\"".utf8) }
    private static let responseType = Data("\"response_item\"".utf8)
    private static let toolTypes = ["function_call", "custom_tool_call", "web_search_call", "local_shell_call", "computer_call"]
    private static let toolMarkers = toolTypes.map { Data("\"\($0)\"".utf8) }
    private var offset: UInt64 = 0
    private var pendingLine = Data()
    private var skipLine = false
    private var activeTurn: String?
    private(set) var startedAt: Date?
    private var foundLifecycleEvent = false
    private var lastModified: Date?

    var isWorking: Bool { activeTurn != nil }
    private(set) var isExecuting = false
    var isUnreadable = false

    mutating func update(file: URL, size: UInt64, modified: Date) {
        if !isUnreadable && lastModified == modified && offset == size { return }
        let reset = size <= offset || lastModified == nil
        if reset {
            self = SessionLog()
            offset = size > Self.initialReadLimit ? size - UInt64(Self.initialReadLimit) : 0
            skipLine = offset > 0
        }
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            let startedInTail = reset && offset > 0
            try read(handle, through: size)
            if startedInTail && !foundLifecycleEvent {
                self = SessionLog()
                try read(handle, through: size)
            }
            lastModified = modified
            isUnreadable = false
        } catch {
            isUnreadable = true
        }
    }

    private mutating func read(_ handle: FileHandle, through size: UInt64) throws {
        try handle.seek(toOffset: offset)
        while offset < size {
            let count = Int(min(size - offset, 128 * 1024))
            guard let chunk = try handle.read(upToCount: count), !chunk.isEmpty else { break }
            offset += UInt64(chunk.count)
            ingest(chunk)
        }
    }

    private mutating func ingest(_ chunk: Data) {
        var start = chunk.startIndex
        while start < chunk.endIndex {
            let newline = chunk[start...].firstIndex(of: 10)
            let end = newline ?? chunk.endIndex
            if !skipLine {
                if pendingLine.count + end - start <= Self.maximumLineSize {
                    pendingLine.append(contentsOf: chunk[start..<end])
                } else {
                    pendingLine.removeAll(keepingCapacity: true)
                    skipLine = true
                }
            }
            guard newline != nil else { break }
            if !skipLine { applyEvent(pendingLine) }
            pendingLine.removeAll(keepingCapacity: true)
            skipLine = false
            start = end + 1
        }
    }

    private mutating func applyEvent(_ line: Data) {
        let lifecycle = line.range(of: Self.eventType) != nil
            && Self.lifecycleTypes.contains { line.range(of: $0) != nil }
        let tool = isWorking && !isExecuting && line.range(of: Self.responseType) != nil
            && Self.toolMarkers.contains { line.range(of: $0) != nil }
        guard lifecycle || tool,
              let event = try? JSONDecoder().decode(SessionEvent.self, from: line),
              let payload = event.payload else { return }
        if event.type == "response_item", tool, let type = payload.type, Self.toolTypes.contains(type) {
            isExecuting = true
            return
        }
        guard event.type == "event_msg" else { return }
        switch payload.type {
        case "task_started", "turn_started":
            // The rollout describes one foreground turn at a time. A new turn replaces
            // an unfinished turn left behind by an earlier interruption.
            activeTurn = payload.turn_id ?? ""
            startedAt = event.date ?? payload.started_at.map { Date(timeIntervalSince1970: $0) } ?? Date()
            isExecuting = false
            foundLifecycleEvent = true
        case "task_complete", "turn_complete", "turn_aborted":
            if activeTurn == nil || payload.turn_id == nil || activeTurn == "" || activeTurn == payload.turn_id {
                activeTurn = nil
                startedAt = nil
                isExecuting = false
            }
            foundLifecycleEvent = true
        default:
            break
        }
    }

}

final class SessionMonitor {
    private let directory: URL
    private var logs: [URL: SessionLog] = [:]
    private var titles = SessionTitles()

    init(directory: URL = SessionMonitor.defaultDirectory) {
        self.directory = directory
    }

    static var defaultDirectory: URL {
        if let path = ProcessInfo.processInfo.environment["CODEX_HOME"], !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
                .appendingPathComponent("sessions", isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sessions", isDirectory: true)
    }

    func snapshot(now: Date = Date()) -> SessionSnapshot {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        var readFailed = false
        guard FileManager.default.isReadableFile(atPath: directory.path),
              let files = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles],
                errorHandler: { _, _ in readFailed = true; return true }
              ) else { return SessionSnapshot(status: .unavailable) }

        // Ignore abandoned sessions after twelve hours without a log write.
        let cutoff = now.addingTimeInterval(-12 * 60 * 60)
        titles.refresh(from: directory.deletingLastPathComponent().appendingPathComponent("session_index.jsonl"))
        var recentFiles = Set<URL>()
        var sessions: [ActiveSession] = []
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let info = try? file.resourceValues(forKeys: keys),
                  info.isRegularFile == true,
                  let size = info.fileSize,
                  let modified = info.contentModificationDate else { continue }
            guard modified >= cutoff else { continue }
            recentFiles.insert(file)
            logs[file, default: SessionLog()].update(file: file, size: UInt64(size), modified: modified)
            if let log = logs[file], let startedAt = log.startedAt {
                sessions.append(ActiveSession(
                    file: file,
                    title: titles.title(for: file),
                    startedAt: startedAt,
                    isExecuting: log.isExecuting
                ))
            }
            readFailed = readFailed || logs[file]?.isUnreadable == true
        }
        for file in Array(logs.keys) where !recentFiles.contains(file) {
            logs.removeValue(forKey: file)
        }

        if !sessions.isEmpty {
            sessions.sort {
                if $0.startedAt == $1.startedAt { return $0.file.path < $1.file.path }
                return $0.startedAt < $1.startedAt
            }
            return SessionSnapshot(
                status: .working(active: sessions.count, executing: sessions.filter(\.isExecuting).count),
                sessions: sessions
            )
        }
        return SessionSnapshot(status: readFailed ? .unavailable : .idle)
    }
}

private struct SessionTitles {
    private struct Entry: Decodable {
        let id: String
        let thread_name: String
    }

    private var names: [String: String] = [:]
    private var modified: Date?
    private var size: Int?

    mutating func refresh(from file: URL) {
        guard let info = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { return }
        guard info.contentModificationDate != modified || info.fileSize != size,
              let data = try? Data(contentsOf: file) else { return }

        let decoder = JSONDecoder()
        var updated: [String: String] = [:]
        for line in data.split(separator: 10) {
            guard let entry = try? decoder.decode(Entry.self, from: line) else { continue }
            let title = entry.thread_name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            updated[entry.id.lowercased()] = title.isEmpty ? nil : title
        }
        names = updated
        modified = info.contentModificationDate
        size = info.fileSize
    }

    func title(for file: URL) -> String {
        let filename = file.deletingPathExtension().lastPathComponent
        let id = String(filename.suffix(36)).lowercased()
        return names[id] ?? "会话 \(filename.suffix(8))"
    }
}
