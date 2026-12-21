import Foundation
import SQLite3

enum ClipKind: String, Codable, CaseIterable {
    case text, link, image, files
    var label: String {
        switch self { case .text: return "文本"; case .link: return "链接"; case .image: return "图片"; case .files: return "文件" }
    }
    var icon: String {
        switch self { case .text: return "text.alignleft"; case .link: return "link"; case .image: return "photo"; case .files: return "folder" }
    }
    var isText: Bool { self == .text || self == .link }
    static func classify(_ text: String) -> Self {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: value), let scheme = url.scheme?.lowercased(),
           ["https","http"].contains(scheme), url.host != nil, !value.contains(where: { $0.isWhitespace }) { return .link }
        return .text
    }
}

struct Clip: Identifiable, Equatable {
    let id: Int64
    let kind: ClipKind
    let text: String
    let date: Date
}

struct Note: Identifiable, Equatable {
    let id: Int64
    let title: String
    let content: String
    let date: Date
}

enum Appearance: String, CaseIterable, Codable {
    case system, light, dark
    var title: String {
        switch self { case .system: return "跟随系统"; case .light: return "浅色"; case .dark: return "深色" }
    }
}

struct Preferences: Codable, Equatable {
    static let maximum = 1000
    var limit = 50
    var paused = false
    var appearance: Appearance = .system
    static func clamped(_ number: Int) -> Int { max(1, min(maximum, number)) }
}

struct StorageError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// One owner on the main thread. Large image/file payloads stay on disk until requested.
final class Database {
    private var handle: OpaquePointer?
    private enum Value { case id(Int64), number(Double), text(String), data(Data?) }
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let path = directory.appendingPathComponent("Library.sqlite3").path
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let error = failure()
            sqlite3_close(handle)
            handle = nil
            throw error
        }
        sqlite3_busy_timeout(handle, 2000)
        try run("PRAGMA secure_delete = ON")
        try run("CREATE TABLE IF NOT EXISTS clips (id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, body TEXT NOT NULL, created REAL NOT NULL, payload BLOB)")
        try run("CREATE TABLE IF NOT EXISTS notes (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, body TEXT NOT NULL, modified REAL NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS settings (id INTEGER PRIMARY KEY, prefs BLOB NOT NULL)")
    }
    deinit { sqlite3_close(handle) }

    private func failure() -> StorageError {
        StorageError(handle.map { String(cString: sqlite3_errmsg($0)) } ?? "无法打开本地数据库")
    }
    private func run(_ sql: String, _ values: [Value] = [], row: ((OpaquePointer) throws -> Void)? = nil) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let st = statement else { throw failure() }
        defer { sqlite3_finalize(st) }
        for (n, value) in values.enumerated() {
            let index = Int32(n + 1)
            let result: Int32
            switch value {
            case .id(let value): result = sqlite3_bind_int64(st, index, value)
            case .number(let value): result = sqlite3_bind_double(st, index, value)
            case .text(let value):
                guard value.utf8.count <= Int32.max else { throw StorageError("文本过大，无法保存") }
                result = sqlite3_bind_text(st, index, value, Int32(value.utf8.count), transient)
            case .data(let value):
                if let value {
                    result = value.withUnsafeBytes { sqlite3_bind_blob64(st, index, $0.baseAddress, UInt64($0.count), transient) }
                } else { result = sqlite3_bind_null(st, index) }
            }
            if result != SQLITE_OK { throw failure() }
        }
        while true {
            switch sqlite3_step(st) {
            case SQLITE_ROW: try row?(st)
            case SQLITE_DONE: return
            default: throw failure()
            }
        }
    }
    private func transaction(_ body: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do { try body(); try run("COMMIT") }
        catch { try? run("ROLLBACK"); throw error }
    }
    private func string(_ st: OpaquePointer, _ index: Int32) -> String {
        let p = sqlite3_column_text(st, index)
        return String(decoding: UnsafeBufferPointer(start: p, count: Int(sqlite3_column_bytes(st, index))), as: UTF8.self)
    }
    private func blob(_ st: OpaquePointer, _ index: Int32) -> Data? {
        guard let p = sqlite3_column_blob(st, index) else { return nil }
        return Data(bytes: p, count: Int(sqlite3_column_bytes(st, index)))
    }
    func settings() throws -> Preferences {
        var result = Preferences()
        try run("SELECT prefs FROM settings WHERE id=1") { st in
            if let value = self.blob(st, 0) { result = try JSONDecoder().decode(Preferences.self, from: value) }
        }
        result.limit = Preferences.clamped(result.limit)
        return result
    }
    func saveSettings(_ prefs: Preferences) throws {
        var safe = prefs
        safe.limit = Preferences.clamped(prefs.limit)
        try transaction {
            try run("INSERT OR REPLACE INTO settings VALUES(1,?)", [.data(try JSONEncoder().encode(safe))])
            try trim(to: safe.limit)
        }
    }
    private func trim(to count: Int) throws {
        try run("DELETE FROM clips WHERE id <= (SELECT id FROM clips ORDER BY id DESC LIMIT 1 OFFSET ?)",
                [.id(Int64(Preferences.clamped(count)))])
    }
    func history() throws -> [Clip] {
        var results = [Clip]()
        try run("SELECT id, kind, body, created FROM clips ORDER BY id DESC") { st in
            guard let kind = ClipKind(rawValue: self.string(st, 1)) else { return }
            results.append(Clip(id: sqlite3_column_int64(st, 0), kind: kind, text: self.string(st, 2),
                                date: Date(timeIntervalSince1970: sqlite3_column_double(st, 3))))
        }
        return results
    }
    @discardableResult func add(kind: ClipKind, text: String, payload: Data? = nil, limit: Int, date: Date = Date()) throws -> Clip {
        var id: Int64 = 0
        try transaction {
            try run("INSERT INTO clips(kind,body,created,payload) VALUES(?,?,?,?)",
                    [.text(kind.rawValue), .text(text), .number(date.timeIntervalSince1970), .data(payload)])
            id = sqlite3_last_insert_rowid(handle)
            try trim(to: limit)
        }
        return Clip(id: id, kind: kind, text: text, date: date)
    }
    func payload(_ id: Int64) throws -> Data? {
        var result: Data?
        try run("SELECT payload FROM clips WHERE id=?", [.id(id)]) { result = self.blob($0, 0) }
        return result
    }
    func deleteClip(_ id: Int64) throws { try run("DELETE FROM clips WHERE id=?", [.id(id)]) }
    func clearHistory() throws { try run("DELETE FROM clips") }
    func notes() throws -> [Note] {
        var results = [Note]()
        try run("SELECT id,title,body,modified FROM notes ORDER BY modified DESC, id DESC") { st in
            results.append(Note(id: sqlite3_column_int64(st, 0), title: self.string(st, 1), content: self.string(st, 2),
                                date: Date(timeIntervalSince1970: sqlite3_column_double(st, 3))))
        }
        return results
    }
    @discardableResult func saveNote(id: Int64?, title: String, content: String) throws -> Note {
        let date = Date()
        let args: [Value] = [.text(title), .text(content), .number(date.timeIntervalSince1970)]
        if let id {
            try run("UPDATE notes SET title=?,body=?,modified=? WHERE id=?", args + [.id(id)])
            guard sqlite3_changes(handle) == 1 else { throw StorageError("找不到这段文本") }
        } else {
            try run("INSERT INTO notes(title,body,modified) VALUES(?,?,?)", args)
        }
        return Note(id: id ?? sqlite3_last_insert_rowid(handle), title: title, content: content, date: date)
    }
    func deleteNote(_ id: Int64) throws { try run("DELETE FROM notes WHERE id=?", [.id(id)]) }
}

enum TextExporter {
    static func save(title: String, content: String, directory: URL) throws -> URL {
        let forbidden = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
        var base = title.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while base.lowercased().hasSuffix(".txt") { base.removeLast(4) }
        base = base.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        while base.utf8.count > 230 { base.removeLast() }
        guard !base.isEmpty else { throw StorageError("请填写有效的文本名称") }
        let data = Data(content.utf8)
        for index in 1...99999 {
            let suffix = index == 1 ? "" : " (\(index))"
            let target = directory.appendingPathComponent(base + suffix + ".txt", isDirectory: false)
            do {
                try data.write(to: target, options: .withoutOverwriting)
                return target
            } catch let e as CocoaError where e.code == .fileWriteFileExists { continue }
        }
        throw StorageError("同名文件过多，请换一个名称")
    }
}
