import Foundation
import AppKit

@main struct CoreTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qt-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var checks = 0
        func check(_ condition: @autoclosure () throws -> Bool, _ msg: String) throws {
            guard try condition() else { throw StorageError("测试失败 " + msg) }
            checks += 1
        }
        let body = "第一行 🌿\n第二行\t“Test”\u{00}✦\n"
        do {
            let db = try Database(directory: root)
            var prefs = try db.settings()
            try check(prefs.limit == 50, "默认 50")
            try check(db.history().isEmpty && db.notes().isEmpty, "首次启动无示例数据")
            for index in 1...52 { try db.add(kind: .text, text: String(index), limit: prefs.limit) }
            let initial = try db.history()
            try check(initial.count == 50 && initial[0].text == "52" && initial[49].text == "3", "容量和顺序")
            let clip = try db.add(kind: .text, text: body, limit: prefs.limit)
            try db.add(kind: .text, text: body, limit: prefs.limit)
            let current = try db.history()
            try check(current[0].text == body && current[1].text == body && current[0].id != clip.id, "重复与 Unicode 文本")
            try db.deleteClip(clip.id)
            try check(db.history().count == 49, "删除单条")
            let note = try db.saveNote(id: nil, title: "测试", content: body)
            try db.saveNote(id: note.id, title: "改名", content: body)
            try check(db.notes().count == 1 && db.notes()[0].title == "改名" && db.notes()[0].content == body, "更新不重复")
            prefs.limit = 0; prefs.appearance = .dark; prefs.paused = true
            try db.saveSettings(prefs)
            try check(db.settings().limit == 1 && db.history().count == 1, "下限及清理")
            prefs.limit = 1500
            try db.saveSettings(prefs)
            try check(db.settings().limit == 1000, "上限 1000")
            for i in 0...1005 { try db.add(kind: .text, text: "item\(i)", limit: 1000) }
            try check(db.history().count == 1000 && db.history().last?.text == "item6", "1000 条实际轮换")
            let binary = Data([0, 9, 252, 0, 7])
            let image = try db.add(kind: .image, text: "图", payload: binary, limit: 1000)
            try check(db.payload(image.id) == binary, "二进制内容")
        }
        let reopened = try Database(directory: root)
        try check(reopened.settings().paused && reopened.settings().appearance == .dark && reopened.settings().limit == 1000, "重开保留设置")
        try check(reopened.history().count == 1000 && reopened.notes().first?.content == body, "持久化")
        try reopened.clearHistory()
        try check(reopened.history().isEmpty && reopened.notes().count == 1, "清空与文本隔离")
        if let note = try reopened.notes().first { try reopened.deleteNote(note.id) }
        try check(reopened.notes().isEmpty, "删除文本")
        let one = try TextExporter.save(title: " 欢迎语.TXT ", content: body, directory: root)
        let two = try TextExporter.save(title: "欢迎语.txt.txt", content: "第二份", directory: root)
        try check(one.lastPathComponent == "欢迎语.txt" && two.lastPathComponent == "欢迎语 (2).txt", "文件名与冲突")
        try check(Data(contentsOf: one) == Data(body.utf8) && String(contentsOf: two, encoding: .utf8) == "第二份", "UTF-8 和不覆盖")
        let bad = try TextExporter.save(title: "../../路径:穿越/测试", content: "safe", directory: root)
        try check(bad.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path, "文件名限制")
        let longFile = try TextExporter.save(title: String(repeating: "文", count: 150), content: "ok", directory: root)
        try check(longFile.lastPathComponent.utf8.count < 255, "长文件名")
        try check(ClipKind.classify("https://example.org/foo") == .link && ClipKind.classify("普通文字") == .text, "链接识别")
        let screens = [CGRect(x: -1200, y: -240, width: 1200, height: 900), CGRect(x: 0, y: 0, width: 1440, height: 800)]
        for screen in screens {
            for x in [screen.minX, screen.midX, screen.maxX] {
                for y in [screen.minY, screen.midY, screen.maxY] {
                    let r = Placement.frame(size: NSSize(width: 438, height: 421), target: CGRect(x: x, y: y, width: 1, height: 17), visible: screen)
                    try check(screen.contains(r), "面板越界")
                }
            }
        }
        let caret = CGRect(x: 520, y: 333, width: 1, height: 18)
        let compact = Placement.frame(size: NSSize(width: 438, height: 421), target: caret,
                                      visible: CGRect(x: 0, y: 0, width: 1280, height: 700))
        try check(!compact.intersects(caret) && compact.height >= 260, "小屏幕避开输入光标")
        print("通过 \(checks) 项本地存储、桌面导出和多屏定位检查。")
        if CommandLine.arguments.contains("--board") {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let clipboard = Clipboard(board: board)
            func copy(_ value: String) { board.clearContents(); board.setString(value, forType: .string) }
            try check(clipboard.changed() == nil, "不读启动前内容")
            copy("快捷粘贴测试")
            try check(clipboard.changed()?.text == "快捷粘贴测试" && clipboard.changed() == nil, "仅捕获变化")
            copy("快捷粘贴测试")
            try check(clipboard.changed()?.text == "快捷粘贴测试", "相同文本的新复制")
            try clipboard.writeText("已粘贴")
            try check(clipboard.changed() == nil, "内部写入不会循环")
            copy("不要保存")
            board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
            try check(clipboard.changed() == nil, "保密标记")
            board.clearContents()
            board.writeObjects([one as NSURL, two as NSURL])
            if let files = clipboard.changed(), files.kind == .files, let payload = files.payload {
                try check(JSONDecoder().decode([URL].self, from: payload).count == 2, "多文件")
                let row = try reopened.add(kind: .files, text: files.text, payload: files.payload, limit: 5)
                try clipboard.write(clip: row, database: reopened)
                try check(board.pasteboardItems?.count == 2 && clipboard.changed() == nil, "文件回写")
            } else { throw StorageError("文件测试失败") }
            let image = try Data(contentsOf: URL(fileURLWithPath: "Resources/AppIcon.icns"))
            guard let png = NSImage(data: image)?.tiffRepresentation else { throw StorageError("测试图像不可用") }
            board.clearContents(); board.setData(png, forType: .tiff)
            guard let captured = clipboard.changed() else { throw StorageError("读取图像失败") }
            try check(captured.kind == .image && captured.payload == png, "图片抓取")
            let row = try reopened.add(kind: .image, text: captured.text, payload: captured.payload, limit: 5)
            try clipboard.write(clip: row, database: reopened)
            try check(board.data(forType: .tiff) != nil && clipboard.changed() == nil, "图片回写")
            print("含独立剪贴板的全部 \(checks) 项检查通过。")
        }
    }
}
