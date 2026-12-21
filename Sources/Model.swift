import SwiftUI
import ApplicationServices

enum Page: Equatable { case library, editor, history, settings }

struct AccessibilityPermission {
    var check: () -> Bool
    var request: () -> Bool
    var openSettings: () -> Bool
    var resetOwnEntry: (@escaping (Bool) -> Void) -> Void = { completion in completion(false) }

    static let system = AccessibilityPermission(
        check: { AXIsProcessTrusted() },
        request: {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        },
        openSettings: {
            guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return false }
            return NSWorkspace.shared.open(url)
        },
        resetOwnEntry: { completion in
            // Never reset all apps, other services, or the production app from a preview build.
            guard Bundle.main.bundleIdentifier == "app.qingtie.Pasteboard" else { completion(false); return }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            task.arguments = ["reset", "Accessibility", "app.qingtie.Pasteboard"]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            task.terminationHandler = { task in
                let success = task.terminationReason == .exit && task.terminationStatus == 0
                DispatchQueue.main.async { completion(success) }
            }
            do { try task.run() } catch { completion(false) }
        }
    )
}

enum Choice: Identifiable, Equatable {
    case note(Note), clip(Clip)
    var id: String {
        switch self { case .note(let n): return "n\(n.id)"; case .clip(let c): return "c\(c.id)" }
    }
    var title: String {
        switch self { case .note(let n): return n.title; case .clip(let c): return c.text.preview }
    }
    var date: Date {
        switch self { case .note(let n): return n.date; case .clip(let c): return c.date }
    }
    func matches(_ q: String) -> Bool {
        if q.isEmpty { return true }
        switch self {
        case .note(let n): return n.title.localizedCaseInsensitiveContains(q) || n.content.localizedCaseInsensitiveContains(q)
        case .clip(let c): return c.text.localizedCaseInsensitiveContains(q)
        }
    }
}

extension String {
    var preview: String {
        let trimmed = String(prefix(300)).components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return trimmed.isEmpty ? "空白文本" : trimmed
    }
    var cleaned: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
extension Date {
    var shortTime: String {
        let cal = Calendar.current
        let time = formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "zh_CN")))
        if cal.isDateInToday(self) { return time }
        if cal.isDateInYesterday(self) { return "昨天 " + time }
        return formatted(.dateTime.month(.defaultDigits).day().locale(Locale(identifier: "zh_CN")))
    }
}

final class Model: ObservableObject {
    let db: Database
    let clipboard: Clipboard
    let thumbnails = ThumbnailCache()
    let desktop: URL
    var appIcon: NSImage = NSApp.applicationIconImage ?? NSImage(size: NSSize(width: 48, height: 48))
    @Published private(set) var clips: [Clip]
    @Published private(set) var notes: [Note]
    @Published private(set) var prefs: Preferences
    @Published var page: Page = .library
    @Published var current: Note?
    @Published var name = ""
    @Published var body = ""
    @Published var notice = ""
    @Published var noticeError = false
    @Published private(set) var hasAccess: Bool
    @Published private(set) var showPermissionHint = false
    @Published private(set) var checkingAccess = false
    @Published private(set) var resettingAccess = false
    private let accessibility: AccessibilityPermission
    private var didCheckLaunchAccess = false
    private var accessibilityTimer: Timer?
    @Published var hotkeyErrors: [String] = []
    @Published var storageProblem = ""
    @Published var focusEditor = UUID()
    @Published var searchTrigger = UUID()
    var showPanel: (() -> Void)?
    var refreshMenu: (() -> Void)?
    var openMain: (() -> Void)?
    private var dismissNotice: DispatchWorkItem?

    deinit { accessibilityTimer?.invalidate() }

    init(db: Database, clipboard: Clipboard, desktop: URL, accessibility: AccessibilityPermission = .system) throws {
        self.db = db
        self.clipboard = clipboard
        self.desktop = desktop
        self.accessibility = accessibility
        hasAccess = accessibility.check()
        prefs = try db.settings()
        notes = try db.notes()
        clips = try db.history()
    }

    func observe() {
        clipboard.start { [weak self] in self?.capture() }
    }
    func capture() {
        guard !prefs.paused, let sample = clipboard.changed() else { return }
        do {
            let row = try db.add(kind: sample.kind, text: sample.text, payload: sample.payload, limit: prefs.limit)
            clips = [row] + clips.prefix(prefs.limit - 1)
            if !storageProblem.isEmpty { storageProblem = "" }
        } catch {
            storageProblem = "无法保存新记录 · " + error.localizedDescription
            toast(storageProblem, error: true)
        }
    }
    func update(_ edit: (inout Preferences) -> Void) {
        var next = prefs
        edit(&next)
        next.limit = Preferences.clamped(next.limit)
        if next == prefs { return }
        if next.limit < clips.count && !confirm("将移除最早的 \(clips.count - next.limit) 条记录", "会保留最近的 \(next.limit) 条剪贴记录。已保存的文本不受影响。", "调整上限") { return }
        do {
            try db.saveSettings(next)
            if prefs.paused != next.paused { clipboard.skipCurrent() }
            if next.limit < clips.count { clips = Array(clips.prefix(next.limit)); thumbnails.clear() }
            prefs = next
            applyAppearance()
            refreshMenu?()
        } catch { toast(error.localizedDescription, error: true) }
    }
    func applyAppearance() {
        switch prefs.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
    func remove(_ clip: Clip) {
        do {
            try db.deleteClip(clip.id)
            clips.removeAll { $0.id == clip.id }
            if clip.kind == .image { thumbnails.clear() }
        } catch { toast(error.localizedDescription, error: true) }
    }
    func clear() {
        guard !clips.isEmpty, confirm("清空全部剪贴历史？", "将删除 \(clips.count) 条本地记录。我的文本和原文件都会保留。", "清空历史") else { return }
        do { try db.clearHistory(); clips = []; thumbnails.clear(); toast("剪贴历史已清空") }
        catch { toast(error.localizedDescription, error: true) }
    }
    func put(_ value: Choice) throws {
        capture()
        switch value {
        case .note(let n): try clipboard.writeText(n.content)
        case .clip(let c): try clipboard.write(clip: c, database: db)
        }
    }
    func copy(_ value: Choice) {
        do { try put(value); toast("已复制到剪贴板") }
        catch { toast(error.localizedDescription, error: true) }
    }
    func copyDraft() {
        do { capture(); try clipboard.writeText(body); toast("已复制到剪贴板") }
        catch { toast(error.localizedDescription, error: true) }
    }

    var dirty: Bool { page == .editor && (name != (current?.title ?? "") || body != (current?.content ?? "")) }
    var valid: Bool { !name.cleaned.isEmpty && !body.isEmpty }
    func canLeave() -> Bool {
        guard dirty else { return true }
        let alert = NSAlert()
        alert.messageText = "要保存对文本的更改吗？"
        alert.informativeText = "离开后，未保存的更改会丢失。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "不保存").hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }
    func navigate(_ next: Page) {
        guard page != next, canLeave() else { return }
        page = next
        if next == .settings { refreshAccessibility() }
    }
    func edit(_ note: Note? = nil, from text: String = "") {
        if let note, page == .editor, current?.id == note.id { return }
        guard canLeave() else { return }
        current = note
        name = note?.title ?? ""
        body = note?.content ?? text
        page = .editor
        focusEditor = UUID()
    }
    @discardableResult func save() -> Bool {
        guard valid else { toast(name.cleaned.isEmpty ? "请填写文本名称" : "请输入文本内容", error: true); return false }
        do {
            let saved = try db.saveNote(id: current?.id, title: name.cleaned, content: body)
            notes.removeAll { $0.id == saved.id }
            notes.insert(saved, at: 0)
            name = saved.title
            current = saved
            toast("已保存到我的文本")
            return true
        } catch { toast(error.localizedDescription, error: true); return false }
    }
    func delete(_ note: Note) {
        guard confirm("删除“\(note.title)”？", "这段文本将从本机移除，已导出的文件会保留。", "删除") else { return }
        do {
            try db.deleteNote(note.id)
            notes.removeAll { $0.id == note.id }
            if current?.id == note.id { current = nil; name = ""; body = ""; if page == .editor { page = .library } }
            toast("已删除文本")
        } catch { toast(error.localizedDescription, error: true) }
    }
    func export(title: String, content: String) {
        guard !content.isEmpty else { toast("请输入文本内容", error: true); return }
        do {
            let file = try TextExporter.save(title: title, content: content, directory: desktop)
            toast("已存到桌面  ·  " + file.lastPathComponent)
        } catch {
            toast("导出失败  ·  " + error.localizedDescription, error: true)
        }
    }
    func toast(_ text: String, error: Bool = false) {
        dismissNotice?.cancel()
        noticeError = error
        notice = text
        let hide = DispatchWorkItem { [weak self] in self?.notice = "" }
        dismissNotice = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + (error ? 5 : 2.4), execute: hide)
    }
    private func confirm(_ title: String, _ message: String, _ action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: action).hasDestructiveAction = true
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }
    func requestAccessibilityOnLaunch() {
        guard !didCheckLaunchAccess else { return }
        didCheckLaunchAccess = true
        refreshAccessibility()
        guard !hasAccess else { return }
        // The return value reflects the state before the async system prompt completes.
        hasAccess = accessibility.request()
        showPermissionHint = !hasAccess
        if !hasAccess { beginAccessibilityPolling() }
    }

    func refreshAccessibility() {
        let granted = accessibility.check()
        if hasAccess != granted { hasAccess = granted }
        if granted {
            stopAccessibilityPolling()
            if showPermissionHint { showPermissionHint = false }
        }
    }

    func recheckAccessibility() {
        refreshAccessibility()
        if !hasAccess && !resettingAccess { beginAccessibilityPolling() }
    }

    private func stopAccessibilityPolling() {
        accessibilityTimer?.invalidate()
        accessibilityTimer = nil
        if checkingAccess { checkingAccess = false }
    }

    private func beginAccessibilityPolling() {
        accessibilityTimer?.invalidate()
        checkingAccess = true
        let started = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 0.7, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.refreshAccessibility()
            let elapsed = ProcessInfo.processInfo.systemUptime - started
            if elapsed >= 3 && self.checkingAccess { self.checkingAccess = false }
            if elapsed >= 90 { self.stopAccessibilityPolling() }
        }
        timer.tolerance = 0.15
        accessibilityTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func dismissPermissionHint() {
        showPermissionHint = false
        stopAccessibilityPolling()
    }

    func openPermissionSettings() {
        refreshAccessibility()
        guard !hasAccess else { return }
        if !accessibility.openSettings() {
            toast("请打开“系统设置 → 隐私与安全性 → 辅助功能”，允许快捷粘贴。", error: true)
        } else { beginAccessibilityPolling() }
    }

    // Called only by the confirmation action in Settings.
    func requestAgainAfterConfirmation() {
        refreshAccessibility()
        guard !hasAccess, !resettingAccess else { return }
        stopAccessibilityPolling()
        resettingAccess = true
        accessibility.resetOwnEntry { [weak self] cleared in
            guard let self else { return }
            self.resettingAccess = false
            self.refreshAccessibility()
            guard !self.hasAccess else { return }
            guard cleared else {
                self.toast("请在系统的辅助功能列表中移除旧的“快捷粘贴”，再添加当前应用。", error: true)
                return
            }
            self.hasAccess = self.accessibility.request()
            self.showPermissionHint = !self.hasAccess
            if !self.hasAccess { self.beginAccessibilityPolling() }
        }
    }
}
