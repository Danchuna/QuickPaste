import SwiftUI
import Carbon.HIToolbox

// Render only our own in-memory views. No visible windows, shortcuts, or other apps.
@main struct ViewTests {
    @MainActor static func render<V: View>(_ view: V, _ name: String, width: CGFloat = 970, height: CGFloat = 640, dark: Bool = false, frosted: Bool = false) throws {
        let size = NSSize(width: width, height: height)
        let rect = NSRect(origin: .zero, size: size)
        let content = view.environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.locale, Locale(identifier: "zh_CN")).frame(width: width, height: height)
        let host: NSView
        if frosted {
            let surface = FrostedPanelSurface(frame: rect, content: content)
            precondition(surface.material == .menu && surface.blendingMode == .behindWindow)
            precondition(surface.state == .active && surface.maskImage != nil)
            host = surface
        } else { host = NSHostingView(rootView: content) }
        host.frame = rect
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: true)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: rect) else { throw StorageError("无法创建离屏画布") }
        host.cacheDisplay(in: rect, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw StorageError("无法导出界面") }
        try data.write(to: URL(fileURLWithPath: ".build/\(name).png"))
        print("\(name) \(bitmap.pixelsWide)×\(bitmap.pixelsHigh) / \(data.count) bytes")
        window.contentView = nil
    }

    @MainActor static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qt-ui-test-\(UUID().uuidString)")
        let db = try Database(directory: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var granted = false
        var requests = 0
        var settingsOpened = 0
        var resets = 0
        var resetSucceeded = true
        let access = AccessibilityPermission(check: { granted }, request: { requests += 1; return granted },
                                             openSettings: { settingsOpened += 1; return true },
                                             resetOwnEntry: { completion in resets += 1; completion(resetSucceeded) })
        let model = try Model(db: db, clipboard: Clipboard(board: board), desktop: root, accessibility: access)
        model.appIcon = NSImage(contentsOfFile: "Resources/AppIcon.icns")!
        let main = MainView().environmentObject(model)
        try render(main, "home")
        model.requestAccessibilityOnLaunch()
        precondition(requests == 1 && settingsOpened == 0 && model.showPermissionHint && !model.hasAccess)
        try render(main, "permission", width: 810, height: 535)
        model.dismissPermissionHint()
        precondition(!model.checkingAccess)
        model.refreshAccessibility()
        model.requestAccessibilityOnLaunch()
        precondition(requests == 1 && !model.showPermissionHint)
        model.openPermissionSettings()
        precondition(settingsOpened == 1 && requests == 1)
        precondition(model.checkingAccess && resets == 0)
        granted = true
        RunLoop.main.run(until: Date().addingTimeInterval(1.1))
        precondition(model.hasAccess && !model.showPermissionHint && !model.checkingAccess)
        model.requestAgainAfterConfirmation()
        precondition(resets == 0 && requests == 1)
        let trusted = try Model(db: db, clipboard: Clipboard(board: board), desktop: root, accessibility: access)
        trusted.requestAccessibilityOnLaunch()
        precondition(trusted.hasAccess && !trusted.showPermissionHint && requests == 1)
        granted = false
        let restarted = try Model(db: db, clipboard: Clipboard(board: board), desktop: root, accessibility: access)
        restarted.requestAccessibilityOnLaunch()
        precondition(requests == 2 && restarted.showPermissionHint)
        granted = true
        restarted.refreshAccessibility()
        precondition(restarted.hasAccess && !restarted.showPermissionHint)
        granted = false
        model.refreshAccessibility()
        precondition(!model.hasAccess && !model.showPermissionHint && requests == 2)
        precondition(resets == 0)
        model.requestAgainAfterConfirmation()
        precondition(resets == 1 && requests == 3 && model.checkingAccess && !model.hasAccess)
        granted = true
        RunLoop.main.run(until: Date().addingTimeInterval(1.1))
        precondition(model.hasAccess && !model.showPermissionHint && !model.checkingAccess)
        granted = false
        resetSucceeded = false
        model.requestAgainAfterConfirmation()
        precondition(resets == 2 && requests == 3 && !model.resettingAccess && model.noticeError)
        model.notice = ""
        print("模拟授权延迟与手动修复流程通过，未更改系统权限。")
        print("启动授权逻辑通过。已覆盖未授权、稍后、无重复请求、返回授权、已授权启动及撤销后重启。")
        for (title, text) in [
            ("会议纪要", "本周进展、待解决的问题、下周安排。"),
            ("邮件签名", "祝好！\n产品设计团队"),
            ("项目资料", "文档和源文件都已整理到项目文件夹，欢迎随时查阅。"),
            ("常用回复", "你好，资料已收到。\n我会尽快确认细节，今天下午给你回复。")
        ] {
            model.edit()
            model.name = title
            model.body = text
            precondition(model.save())
        }
        model.notice = ""
        model.navigate(.library)
        for value in ["明天下午两点，在一楼咖啡厅见。", "周四之前完成用户访谈记录和默认快捷键清单。", "https://developer.apple.com/swift/", "你好，资料已收到，整理后我会尽快回复。", "补充快捷键说明，检查深色模式下的对比度。", "发送前请核对附件和收件人。"] {
            board.clearContents(); board.setString(value, forType: .string); model.capture()
        }
        precondition(model.clips.count == 6)
        model.update { $0.paused = true }
        board.clearContents(); board.setString("暂停后不会入库", forType: .string); model.capture()
        model.update { $0.paused = false }; model.capture()
        precondition(model.clips.count == 6 && model.notes.count == 4)
        let panel = PanelSession(model, canPaste: true, showPermission: false)
        var selected: Choice?
        panel.choose = { selected = $0 }
        _ = panel.handle(kVK_DownArrow)
        _ = panel.handle(kVK_Return)
        precondition(selected == .clip(model.clips[1]))
        _ = panel.handle(kVK_Tab)
        panel.query = "签名"
        _ = panel.handle(kVK_Return)
        precondition(selected == .note(model.notes[2]))
        try model.put(selected!)
        precondition(board.string(forType: .string) == model.notes[2].content)
        _ = panel.handle(kVK_Escape)
        precondition(panel.query.isEmpty)
        panel.switchTab(false)
        try render(main, "library")
        let size = QuickView.preferredSize(showPermission: false)
        try render(QuickView(session: panel).environmentObject(model), "panel", width: size.width, height: size.height, frosted: true)
        try render(QuickView(session: panel).environmentObject(model), "panel-dark", width: size.width, height: size.height, dark: true, frosted: true)
        let fallback = PanelSession(model, canPaste: false, showPermission: true)
        fallback.switchTab(true)
        try render(QuickView(session: fallback).environmentObject(model), "panel-fallback", width: size.width, height: 305, dark: true, frosted: true)
        model.navigate(.history)
        try render(main, "history", dark: true)
        model.navigate(.settings)
        try render(main, "settings", width: 970, height: 828)
        granted = true
        model.recheckAccessibility()
        try render(main, "settings-granted", width: 810, height: 746)
        model.edit(model.notes[0])
        try render(main, "editor")
        print("业务模型、面板按键和离屏布局检查已完成")
    }
}
