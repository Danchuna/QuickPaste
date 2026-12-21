import AppKit

// Check registration only. Never synthesize keystrokes or activate another application.
@main struct ShortcutTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        let hotKeys = HotKeys()
        let failed = hotKeys.install()
        hotKeys.release()
        if !failed.isEmpty {
            print("当前无法注册 " + failed.joined(separator: "、") + "。如果快捷粘贴已经在运行，请先退出再测试。")
            exit(1)
        }
        print("⌥V 和 ⌥W 已在本机成功注册并释放。")
    }
}
