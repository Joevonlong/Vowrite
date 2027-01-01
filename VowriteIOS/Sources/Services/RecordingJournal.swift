import Foundation
import SQLite3
import VowriteKit

/// No free-form message, field ID, model name or provider response is accepted.
struct RecordingDiagnostic: Codable, Equatable {
    enum Kind: String, Codable {
        case standbyStart = "待机开始", standbyEnd = "待机结束", killed = "被系统结束或划掉", lost = "掉线"
        case standbyFailed = "待机启动失败"
        case pipOn = "画中画开始", pipOff = "画中画停止", interrupted = "被打断", pipFailed = "画中画启动失败"
        case heard = "开麦请求至收到首个非零音频包", closed = "关麦", failed = "失败", legacyEstimate = "开麦到首声"
        case appeared = "键盘出现", hidden = "键盘收起", stalled = "键盘轮询延迟", interruption = "键盘中断"
        case ready = "就绪", preparing = "准备中", listening = "录音中", working = "处理中"
        case downMic = "按下话筒", downFinish = "按下完成", downCancel = "按下取消", downOther = "按下其他"
        case upMic = "抬手话筒", upFinish = "抬手完成", upCancel = "抬手取消", upOther = "抬手其他"
        case debounced = "忽略，连续操作", shortSwipe = "忽略，短划", quiet = "上滑未检测到说话，继续听"
        case closing = "忽略，上次麦克风尚未关闭"
        case early = "完成时尚无首声，取消", tapTranslation = "点按翻译", opening = "忽略，键盘仍在开麦"
        case hold = "长按开始", upZone = "滑入上区", downZone = "滑入下区", center = "滑回中区"
        case dictate = "松手听写", translate = "松手翻译", keep = "松手继续听", ignored = "松手忽略，已失效"
        case liftFinish = "松手完成", liftCancel = "松手取消", systemCancel = "系统取消手势"
        case busy = "忽略，处理中", duplicate = "已请求停止", noRequest = "无录音请求", notListening = "未录音"
        case stopSent = "键盘发停止", cancelSent = "键盘发取消", direct = "键盘开麦", directStop = "键盘停止"
        case timeout = "等待首声超时", fallback = "转键盘录音", unavailable = "开麦失败", sent = "键盘发开始"
        case receivedStart = "收到开始", receivedStop = "收到停止", receivedCancel = "收到取消", expired = "待机到期关闭"
        case user = "用户停止", cancelled = "取消", disconnected = "键盘失联", silence = "两秒无声音包", limit = "时长上限"
        case speech = "语音识别", polish = "润色或翻译", success = "成功", original = "退回原文", empty = "无可用结果"
        case invalidKey = "凭据错误", missing = "配置缺失", failedRequest = "服务错误", rate = "限流或额度"
        case held = "待确认插入", inserted = "已请求插入", retry = "重试"
    }

    let time: Date
    let kind: Kind
    let state: PiPRecordingState
    var ms: Int?
    var number: UInt32?
    var code: Int?
    var keyboard: Bool?

    static func record(_ kind: Kind, _ id: UUID? = nil, ms: Int? = nil, code: Int? = nil, at: Date = Date()) {
        let keyboard = Bundle.main.bundleURL.pathExtension == "appex"
        RecordingJournal.shared?.add([Self(time: at, kind: kind, state: .init(), ms: ms,
            number: id?.shortNumber, code: code, keyboard: keyboard)])
    }

    static func error(_ message: String) -> Kind {
        if LimitNotice(message) != nil { return .rate }
        switch message {
        case RecordingRejection.invalidKey.rawValue: return .invalidKey
        case RecordingRejection.tooLong.rawValue: return .limit
        case KeyboardMicStart.unavailable: return .unavailable
        case "No usable output": return .empty
        case "Missing configuration": return .missing
        default: return .failedRequest
        }
    }

    func line(in zone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = zone
        format.dateFormat = "MM-dd HH:mm:ss.SSS"
        var parts = [format.string(from: time), keyboard == true ? "键盘" : "App"]
        if let number { parts.append(String(format: "#%08X", number)) }
        parts.append(kind == .legacyEstimate ? "旧版首声估算" : kind.rawValue)
        if let ms { parts.append("\(ms) 毫秒") }
        if let code { parts.append("K\(code)") }
        if !state.route.isEmpty { parts.append("线路 \(state.route)") }
        if let level = state.battery { parts.append("电量 \(level)%") }
        return parts.joined(separator: " | ")
    }
}

extension UUID {
    var shortNumber: UInt32 { UInt32(uuidString.prefix(8), radix: 16) ?? 0 }
}

/// Port types only. Device names never enter the journal.
struct PiPRecordingState: Codable, Equatable {
    var battery: Int?
    var route = ""
}

/// One database in the App Group cache. A serial worker per process and SQLite's
/// writer lock keep inserts and retention atomic without blocking input.
final class RecordingJournal: @unchecked Sendable {
    static let limit = 2_000
    static let shared: RecordingJournal? = {
        #if os(iOS)
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: VowriteStorage.appGroupID)
        else { return nil }
        return RecordingJournal(directory: root.appendingPathComponent("Library/Caches/RecordingDiagnostics"))
        #else
        return nil
        #endif
    }()

    private let file: URL
    private let queue = DispatchQueue(label: "com.vowrite.diagnostics", qos: .utility)

    init(directory: URL) { file = directory.appendingPathComponent("events.sqlite") }

    private func write(_ work: @escaping (Progress) -> Void) {
        queue.asyncExpiring(reason: "Recording diagnostics", work)
    }

    private func access(_ lifetime: Progress = Progress(totalUnitCount: 1), recover: Bool = true, _ body: (OpaquePointer) -> Void) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        // Serialize corruption recovery too. A suspended process must not block other writers indefinitely.
        let fd = open(file.path + ".lock", O_RDWR | O_CREAT, 0o600)
        guard fd >= 0 else { return }
        defer { close(fd) }
        let until = ContinuousClock.now + .seconds(1)
        while !lifetime.isCancelled && flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK, ContinuousClock.now < until else { return }
            usleep(1_000)
        }
        guard !lifetime.isCancelled else { return }
        let status = sqlite3_open(file.path, &handle)
        guard let db = handle else { return }
        sqlite3_busy_timeout(db, 10)
        let setup = """
        CREATE TABLE IF NOT EXISTS events(stamp REAL NOT NULL, value BLOB NOT NULL);
        CREATE INDEX IF NOT EXISTS ordered ON events(stamp);
        CREATE TRIGGER IF NOT EXISTS trim AFTER INSERT ON events BEGIN
          DELETE FROM events WHERE rowid IN (SELECT rowid FROM events ORDER BY stamp DESC,rowid DESC LIMIT -1 OFFSET \(Self.limit));
        END;
        DELETE FROM events WHERE stamp < \(Date().timeIntervalSince1970 - 7 * 86400);
        """
        let result = status == SQLITE_OK ? sqlite3_exec(db, setup, nil, nil, nil) : status
        if result == SQLITE_OK, !lifetime.isCancelled { body(db) }
        let error = result == SQLITE_OK ? sqlite3_errcode(db) : result
        sqlite3_close(db)
        guard !lifetime.isCancelled, recover, [SQLITE_CORRUPT, SQLITE_NOTADB].contains(error) else { return }
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(atPath: file.path + "-journal")
        flock(fd, LOCK_UN)
        access(lifetime, recover: false, body)
    }

    func add(_ entries: [RecordingDiagnostic], onCommit: (() -> Void)? = nil) {
        write { [self] lifetime in
            access(lifetime) { db in
                var insert: OpaquePointer?
                guard sqlite3_prepare_v2(db, "INSERT INTO events VALUES(?,?)", -1, &insert, nil) == SQLITE_OK else { return }
                defer { sqlite3_finalize(insert) }
                // Closing the handle rolls back an incomplete batch. Only retire old defaults after commit.
                guard sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { return }
                for entry in entries where entry.time.timeIntervalSinceNow >= -7 * 86400 {
                    guard !lifetime.isCancelled, let data = try? JSONEncoder().encode(entry) else { return }
                    sqlite3_reset(insert)
                    sqlite3_bind_double(insert, 1, entry.time.timeIntervalSince1970)
                    let result = data.withUnsafeBytes { bytes in
                        sqlite3_bind_blob(insert, 2, bytes.baseAddress, Int32(bytes.count), nil)
                        defer { sqlite3_clear_bindings(insert) }
                        return sqlite3_step(insert)
                    }
                    guard result == SQLITE_DONE else { return }
                }
                guard !lifetime.isCancelled else { return }
                if sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK { onCommit?() }
            }
        }
    }

    func read() -> [RecordingDiagnostic] {
        queue.sync {
            var records = [RecordingDiagnostic]()
            access { db in
                var query: OpaquePointer?
                guard sqlite3_prepare_v2(db, "SELECT value FROM events ORDER BY stamp,rowid", -1, &query, nil) == SQLITE_OK else { return }
                defer { sqlite3_finalize(query) }
                while sqlite3_step(query) == SQLITE_ROW, let bytes = sqlite3_column_blob(query, 0) {
                    let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(query, 0)))
                    if let entry = try? JSONDecoder().decode(RecordingDiagnostic.self, from: data) { records.append(entry) }
                }
            }
            return records
        }
    }

    func clear() { write { [self] lifetime in access(lifetime) { _ = sqlite3_exec($0, "DELETE FROM events", nil, nil, nil) } } }
}

extension RecordingDiagnostic {
    static func result(_ payload: RecordingMailbox.Payload, _ id: UUID) {
        switch payload {
        case .recording: break
        case .done(_, let warning): record(warning == nil ? .success : .original, id)
        case .cancelled: record(.cancelled, id)
        case .error(let message): record(error(message), id)
        }
    }
}
