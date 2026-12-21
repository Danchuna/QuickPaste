import SwiftUI

struct CollectionView: View {
    @EnvironmentObject var model: Model
    let history: Bool
    @State private var search = ""
    @State private var filter: ClipKind?
    private var empty: Bool { history ? model.clips.isEmpty : model.notes.isEmpty }
    private var rows: [Choice] {
        let query = search.cleaned
        if history {
            return model.clips.filter { filter == nil || filter == $0.kind }.map(Choice.clip).filter { $0.matches(query) }
        }
        return model.notes.map(Choice.note).filter { $0.matches(query) }
    }
    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: history ? "剪贴历史" : "我的文本") {
                if history {
                    Text("\(model.clips.count) / \(model.prefs.limit)").foregroundStyle(.secondary).monospacedDigit()
                    Divider().frame(height: 16)
                    ToolbarButton(symbol: "trash", text: "清空历史") { model.clear() }.disabled(empty)
                } else if empty {
                    Button { model.showPanel?() } label: {
                        HStack(spacing: 7) { Image(systemName: "rectangle.on.rectangle"); Text("快捷面板"); KeyCap("⌥ V") }
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                } else {
                    Button { model.edit() } label: { HStack(spacing: 6) { Image(systemName: "plus"); Text("新建文本") } }
                        .buttonStyle(MainButton())
                }
            }
            if empty {
                Divider()
                WelcomeView(history: history)
            } else {
                HStack(spacing: 12) {
                    SearchField(term: $search, placeholder: history ? "搜索剪贴历史" : "搜索名称或正文", focusTrigger: model.searchTrigger)
                    if history {
                        Picker("类型", selection: $filter) {
                            Text("全部类型").tag(ClipKind?.none)
                            ForEach(ClipKind.allCases, id: \.self) { kind in Text(kind.label).tag(Optional(kind)) }
                        }.labelsHidden().frame(width: 105).controlSize(.large)
                    }
                }.padding(.horizontal, 26).padding(.bottom, 16)
                let entries = rows
                if entries.isEmpty {
                    Spacer()
                    Image(systemName: "magnifyingglass").font(.system(size: 32)).foregroundStyle(.tertiary)
                    Text("没有匹配的内容").font(.headline).foregroundStyle(.secondary).padding(.top, 10)
                    Button("清除筛选") { search = ""; filter = nil }.buttonStyle(.link).padding(.top, 8)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(entries) { entry in
                                CollectionRow(entry: entry)
                            }
                        }.padding(.horizontal, 17).padding(.bottom, 20)
                    }
                }
                Divider()
                HStack(spacing: 7) {
                    Text(history ? "点击记录复制" : "点击文本编辑")
                    Spacer()
                    KeyCap("⌥ V")
                    Text("打开快捷面板")
                }.foregroundStyle(.secondary).font(.system(size: 12)).padding(.horizontal, 26).frame(height: 42)
            }
        }
    }
}

private struct WelcomeView: View {
    @EnvironmentObject var model: Model
    let history: Bool
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            WelcomeArt(history: history)
            Text(history ? (model.prefs.paused ? "已暂停记录" : "还没有剪贴记录") : "新建第一段文本")
                .font(.system(size: 22, weight: .semibold)).padding(.top, 13)
            Text(history ? (model.prefs.paused ? "继续记录后，新复制的内容会出现在这里。" : "试着复制一段文字、链接、图片或文件。")
                        : "保存常用回复、地址或代码，随时在输入框中调用。")
                .font(.system(size: 13.5)).foregroundStyle(.secondary).padding(.top, 9)
            if !history {
                Button { model.edit() } label: {
                    HStack(spacing: 9) { Image(systemName: "plus").fontWeight(.semibold); Text("新建文本"); KeyCap("⌘ N", inverse: true) }
                }.buttonStyle(MainButton()).padding(.top, 23)
            } else if model.prefs.paused {
                Button("继续记录") { model.update { $0.paused = false } }.buttonStyle(MainButton()).padding(.top, 23)
            }
            Spacer()
            HStack(spacing: 8) {
                KeyCap("⌥ V"); Text("快捷粘贴")
                Divider().frame(height: 12).padding(.horizontal, 9)
                KeyCap("⌥ W"); Text("主窗口")
            }.font(.system(size: 12)).foregroundStyle(.secondary).padding(.bottom, 29)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct CollectionRow: View {
    @EnvironmentObject var model: Model
    let entry: Choice
    @State private var hover = false
    private var detail: String {
        switch entry {
        case .note(let n): return n.content.preview
        case .clip(let c):
            if c.kind.isText { return "\(c.kind.label)  ·  \(c.text.count) 字" }
            return c.kind == .files ? "文件引用" : "图片"
        }
    }
    var body: some View {
        HStack(spacing: 13) {
            Button {
                switch entry { case .note(let note): model.edit(note); case .clip: model.copy(entry) }
            } label: {
                HStack(spacing: 13) {
                    TypeIcon(choice: entry, size: 39)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(entry.date.shortTime).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            HStack(spacing: 2) {
                ToolbarButton(symbol: "doc.on.doc", text: "复制", showTitle: false, tint: .secondary) { model.copy(entry) }
                Menu {
                    switch entry {
                    case .note(let note): NoteMenu(note: note)
                    case .clip(let clip): ClipMenu(clip: clip)
                    }
                } label: { Image(systemName: "ellipsis.circle").font(.system(size: 15)).frame(width: 26, height: 27) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
            }.opacity(hover ? 1 : 0.65)
        }.padding(.horizontal, 10).frame(height: 68)
            .background(hover ? Color.subtle : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .bottom) { Rectangle().fill(Color.rule).frame(height: 0.5).padding(.leading, 62).padding(.trailing, 10) }
            .onHover { hover = $0 }
            .contextMenu {
                switch entry {
                case .note(let note): NoteMenu(note: note)
                case .clip(let clip): ClipMenu(clip: clip)
                }
            }
    }
}
struct NoteMenu: View {
    @EnvironmentObject var model: Model
    let note: Note
    var body: some View {
        Button("编辑") { model.edit(note) }
        Button("复制内容") { model.copy(.note(note)) }
        Button("另存为 .txt 到桌面") { model.export(title: note.title, content: note.content) }
        Divider()
        Button("删除文本", role: .destructive) { model.delete(note) }
    }
}
struct ClipMenu: View {
    @EnvironmentObject var model: Model
    let clip: Clip
    var body: some View {
        Button("复制") { model.copy(.clip(clip)) }
        if clip.kind.isText { Button("保存为常用文本…") { model.edit(from: clip.text) } }
        Divider()
        Button("删除记录", role: .destructive) { model.remove(clip) }
    }
}
