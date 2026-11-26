import Foundation

let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let sessions = root.appendingPathComponent("sessions")
try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }

let firstID = "00000000-0000-4000-8000-000000000001"
let secondID = "00000000-0000-4000-8000-000000000002"
let first = sessions.appendingPathComponent("rollout-2026-11-26T06-00-00-\(firstID).jsonl")
let second = sessions.appendingPathComponent("rollout-2026-11-26T06-00-00-\(secondID).jsonl")
let index = root.appendingPathComponent("session_index.jsonl")
let monitor = SessionMonitor(directory: sessions)
let base = try Date.ISO8601FormatStyle().parse("2026-11-26T06:00:00Z")

func event(_ type: String, _ id: String, at timestamp: String) -> String {
    #"{"timestamp":"\#(timestamp)","type":"event_msg","payload":{"type":"\#(type)","turn_id":"\#(id)"}}"#
}

func append(_ text: String, to file: URL) throws {
    if !FileManager.default.fileExists(atPath: file.path) {
        try Data().write(to: file)
    }
    let handle = try FileHandle(forWritingTo: file)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(text.utf8))
}

precondition(monitor.snapshot().status == .idle)
try append(#"{"id":"\#(firstID)","thread_name":"整理文档"}"# + "\n", to: index)
let start = event("task_started", "first", at: "2026-11-26T06:00:00.250Z")
try append(String(start.prefix(15)), to: first)
precondition(monitor.snapshot().sessions.isEmpty)
try append(String(start.dropFirst(15)) + "\n", to: first)
precondition(monitor.snapshot().status == .working(active: 1, executing: 0))
try append(event("task_started", "second", at: "2026-11-26T06:00:59Z") + "\n", to: second)
let now = base.addingTimeInterval(64)
let both = monitor.snapshot()
precondition(both.status == .working(active: 2, executing: 0))
precondition(both.sessions.map(\.title) == ["整理文档", "会话 00000002"])
precondition(both.sessions.map { $0.elapsedDescription(now: now) } == ["1 分 3 秒", "5 秒"])

try append(#"{"id":"\#(secondID)","thread_name":"修改代码"}"# + "\n", to: index)
try append(#"{"id":"\#(firstID)","thread_name":"整理新版文档"}"# + "\n", to: index)
let renamed = monitor.snapshot()
precondition(renamed.sessions.map(\.title) == ["整理新版文档", "修改代码"])
precondition(renamed.sessions.map { $0.elapsedDescription(now: now.addingTimeInterval(1)) } == ["1 分 4 秒", "6 秒"])

try append(event("task_complete", "wrong", at: "2026-11-26T06:01:04Z") + "\n", to: first)
precondition(monitor.snapshot().status == .working(active: 2, executing: 0))
try append(#"{"type":"response_item","payload":{"type":"custom_tool_call"}}"# + "\n", to: first)
precondition(monitor.snapshot().status == .working(active: 2, executing: 1))
try append(event("task_complete", "first", at: "2026-11-26T06:01:05Z") + "\n", to: first)
let remaining = monitor.snapshot()
precondition(remaining.status == .working(active: 1, executing: 0))
precondition(remaining.sessions.map(\.title) == ["修改代码"])
precondition(remaining.sessions.first?.elapsedDescription(now: now.addingTimeInterval(1)) == "6 秒")

try append(event("task_started", "third", at: "2026-11-26T06:01:06Z") + "\n", to: first)
let restarted = monitor.snapshot()
precondition(restarted.sessions.map(\.title) == ["修改代码", "整理新版文档"])
precondition(restarted.sessions.map { $0.elapsedDescription(now: now.addingTimeInterval(2)) } == ["7 秒", "0 秒"])
try append(event("turn_aborted", "second", at: "2026-11-26T06:01:07Z") + "\n", to: second)
try append(event("task_complete", "third", at: "2026-11-26T06:01:08Z") + "\n", to: first)
precondition(monitor.snapshot().status == .idle)
precondition(monitor.snapshot().sessions.isEmpty)

try append(event("task_started", "fourth", at: "2026-11-26T06:01:09Z") + "\n", to: second)
precondition(monitor.snapshot(now: Date().addingTimeInterval(13 * 60 * 60)).status == .idle)
try FileManager.default.removeItem(at: root)
precondition(monitor.snapshot().status == .unavailable)
print("Passed concurrent session titles, independent timers, renaming, row removal, empty idle list and timer reset.")
