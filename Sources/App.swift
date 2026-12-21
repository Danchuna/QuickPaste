import SwiftUI
import AppKit

@main
struct QuickPaste {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.setActivationPolicy(.regular)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var model: Model!
    private var window: NSWindow!
    private var quick: QuickController!
    private let shortcuts = HotKeys()
    private var statusItem: NSStatusItem?
    private var recordingItem: NSMenuItem?
    private var previewDirectory: URL?
    private let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "快捷粘贴"

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let files = FileManager.default
            #if PREVIEW
            let directory = files.temporaryDirectory.appendingPathComponent("QuickPasteTest-" + UUID().uuidString)
            previewDirectory = directory
            let desktop = directory
            let board = NSPasteboard.withUniqueName()
            #else
            // Keep the original data directory so existing libraries open after the rename.
            let directory = try files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("QingTie", isDirectory: true)
            let desktop = try files.url(for: .desktopDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            let board = NSPasteboard.general
            #endif
            model = try Model(db: Database(directory: directory), clipboard: Clipboard(board: board), desktop: desktop)
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "无法打开快捷粘贴的本地资料库"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        model.applyAppearance()
        quick = QuickController(model: model)
        model.openMain = { [weak self] in self?.showMain() }
        model.showPanel = { [weak self] in self?.toggleQuick() }
        model.refreshMenu = { [weak self] in self?.updateMenu() }
        configureMenus()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 970, height: 640),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = appName
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = false
        window.minSize = NSSize(width: 810, height: 535)
        window.contentView = NSHostingView(rootView: MainView().environmentObject(model))
        window.setContentSize(NSSize(width: 970, height: 640))
        window.center()
        window.setFrameAutosaveName("QingTie.Main")
        window.delegate = self
        shortcuts.handle = { [weak self] id in
            if id == 1 { self?.toggleQuick() } else if id == 2 { self?.showMain() }
        }
        model.hotkeyErrors = shortcuts.install()
        model.observe()
        showMain()
        #if !PREVIEW
        DispatchQueue.main.async { [weak self] in
            self?.model?.requestAccessibilityOnLaunch()
        }
        #endif
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let model else { return }
        if model.page == .settings || model.showPermissionHint {
            model.recheckAccessibility()
        } else {
            model.refreshAccessibility()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showMain(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        quick.hide()
        if model.dirty { showMain() }
        return model.canLeave() ? .terminateNow : .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) {
        shortcuts.release()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        #if PREVIEW
        model?.clipboard.board.releaseGlobally()
        if let previewDirectory { try? FileManager.default.removeItem(at: previewDirectory) }
        #endif
    }
    @objc func showMain() {
        guard let window else { return }
        quick.hide()
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    @objc func toggleQuick() { quick.toggle() }
    @objc func openSettings() { showMain(); model.navigate(.settings) }
    @objc func newNote() { showMain(); model.edit() }
    @objc func history() { showMain(); model.navigate(.history) }
    @objc func save() { if model.page == .editor { model.save() } }
    @objc func export() { if model.page == .editor { model.export(title: model.name, content: model.body) } }
    @objc func toggleRecording() { model.update { $0.paused.toggle() } }
    @objc func search() {
        showMain()
        if model.page != .history { model.navigate(.library) }
        DispatchQueue.main.async { self.model.searchTrigger = UUID() }
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func about() { NSApp.orderFrontStandardAboutPanel(nil) }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(save), #selector(export): return model?.page == .editor && model.valid
        default: return true
        }
    }
    private func updateMenu() {
        recordingItem?.title = model.prefs.paused ? "继续记录" : "暂停记录"
        let icon = model.prefs.paused ? "pause.circle" : "clipboard"
        let img = NSImage(systemSymbolName: icon, accessibilityDescription: appName)
        img?.isTemplate = true
        statusItem?.button?.image = img
        statusItem?.button?.toolTip = model.prefs.paused ? "快捷粘贴 · 已暂停" : "快捷粘贴 · 正在记录"
    }
    private func configureMenus() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            main.addItem(item)
            item.submenu = menu
            return menu
        }
        @discardableResult func command(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "",
                                        _ mods: NSEvent.ModifierFlags = .command, owner: Bool = true) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = mods
            if owner { item.target = self }
            menu.addItem(item)
            return item
        }
        let app = submenu(appName)
        command(app, "关于" + appName, #selector(about))
        app.addItem(.separator())
        command(app, "设置…", #selector(openSettings), ",")
        app.addItem(.separator())
        command(app, "隐藏" + appName, #selector(NSApplication.hide(_:)), "h", owner: false)
        command(app, "退出" + appName, #selector(quit), "q")
        let file = submenu("文件")
        command(file, "新建文本", #selector(newNote), "n")
        command(file, "保存文本", #selector(save), "s")
        command(file, "另存为 .txt 到桌面", #selector(export), "s", [.command, .shift])
        file.addItem(.separator())
        command(file, "关闭窗口", #selector(NSWindow.performClose(_:)), "w", owner: false)
        let edit = submenu("编辑")
        command(edit, "撤销", Selector(("undo:")), "z", owner: false)
        command(edit, "重做", Selector(("redo:")), "z", [.command, .shift], owner: false)
        edit.addItem(.separator())
        command(edit, "剪切", #selector(NSText.cut(_:)), "x", owner: false)
        command(edit, "复制", #selector(NSText.copy(_:)), "c", owner: false)
        command(edit, "粘贴", #selector(NSText.paste(_:)), "v", owner: false)
        command(edit, "全选", #selector(NSText.selectAll(_:)), "a", owner: false)
        command(edit, "搜索", #selector(search), "f")
        let windows = submenu("窗口")
        command(windows, "快捷粘贴", #selector(toggleQuick), "v", .option)
        command(windows, "主窗口", #selector(showMain), "w", .option)
        command(windows, "剪贴历史", #selector(history))
        command(windows, "最小化", #selector(NSWindow.performMiniaturize(_:)), "m", owner: false)
        NSApp.windowsMenu = windows
        #if PREVIEW
        command(windows, "载入测试记录", #selector(fixtures))
        #endif
        NSApp.mainMenu = main
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = status
        let menu = NSMenu()
        command(menu, "快捷粘贴", #selector(toggleQuick), "v", .option)
        command(menu, "打开主窗口", #selector(showMain), "w", .option)
        command(menu, "新建文本", #selector(newNote))
        menu.addItem(.separator())
        recordingItem = command(menu, "暂停记录", #selector(toggleRecording))
        command(menu, "设置…", #selector(openSettings), ",")
        menu.addItem(.separator())
        command(menu, "退出" + appName, #selector(quit), "q")
        status.menu = menu
        updateMenu()
    }
    #if PREVIEW
    @objc private func fixtures() {
        let board = model.clipboard.board
        for value in ["明天下午两点，在一楼咖啡厅见。", "周四之前完成用户访谈记录和改版清单。", "https://developer.apple.com/swift/", "你好，资料已收到，整理后我会尽快回复。", "项目更新｜补充快捷键说明，检查深色模式下的对比度。", "发送前请核对附件和收件人。"] {
            board.clearContents(); board.setString(value, forType: .string); model.capture()
        }
    }
    #endif
}
