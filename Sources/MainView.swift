import SwiftUI

struct MainView: View {
    @EnvironmentObject var model: Model
    var body: some View {
        HStack(spacing: 0) {
            SideBar().frame(width: 216)
            Rectangle().fill(Color.rule).frame(width: 1).background(Color(nsColor: .windowBackgroundColor))
            VStack(spacing: 0) {
                if model.showPermissionHint && model.page != .settings {
                    PermissionHint()
                }
                if !model.hotkeyErrors.isEmpty {
                    Text("\(model.hotkeyErrors.joined(separator: "、")) 已被占用，可从菜单栏打开快捷粘贴。")
                        .font(.callout).foregroundStyle(.orange).padding(.top, 12)
                }
                if !model.storageProblem.isEmpty { Text(model.storageProblem).foregroundStyle(.red).padding(10) }
                switch model.page {
                case .library: CollectionView(history: false)
                case .history: CollectionView(history: true)
                case .settings: SettingsView()
                case .editor: EditorView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.canvas)
            .overlay(alignment: .bottom) {
                if !model.notice.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: model.noticeError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(model.noticeError ? Color.orange : Color.green)
                        Text(model.notice).font(.callout).lineLimit(3).truncationMode(.middle)
                    }.padding(.horizontal, 15).padding(.vertical, 10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.rule))
                        .shadow(color: .black.opacity(0.08), radius: 10, y: 2).padding(22)
                        .allowsHitTesting(false).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }.animation(.easeOut(duration: 0.17), value: model.notice)
        }
        .ignoresSafeArea()
        .frame(minWidth: 806, minHeight: 530)
        .tint(.tintBlue)
    }
}

private struct PermissionHint: View {
    @EnvironmentObject var model: Model
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "accessibility").font(.system(size: 21)).foregroundStyle(Color.tintBlue)
            VStack(alignment: .leading, spacing: 4) {
                Text("允许“快捷粘贴”使用辅助功能").font(.system(size: 13, weight: .semibold))
                Text("开启后，按 ⌥V 选中内容就能直接粘贴到原输入框。")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("稍后") { model.dismissPermissionHint() }.buttonStyle(.plain).foregroundStyle(.secondary)
            Button("打开系统设置…") { model.openPermissionSettings() }.buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .background(Color.tintBlue.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 22).padding(.top, 22)
    }
}

private struct SideBar: View {
    @EnvironmentObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: model.appIcon).resizable().frame(width: 47, height: 47)
                VStack(alignment: .leading, spacing: 2) {
                    Text("快捷粘贴").font(.system(size: 18, weight: .semibold))
                    Text("QuickPaste").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(.top, 39).padding(.bottom, 20).padding(.leading, 16).background(WindowDragArea())
            VStack(spacing: 4) {
                SideButton(symbol: "doc.text", text: "我的文本", count: model.notes.count,
                           active: model.page == .library || model.page == .editor) { model.navigate(.library) }
                SideButton(symbol: "clock.arrow.circlepath", text: "剪贴历史", count: model.clips.count,
                           active: model.page == .history) { model.navigate(.history) }
            }.padding(.horizontal, 12)
            Divider().padding(.horizontal, 20).padding(.vertical, 16)
            HStack {
                Text("最近编辑").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                ToolbarButton(symbol: "plus", text: "新建文本  ⌘N", showTitle: false) { model.edit() }
            }.padding(.leading, 23).padding(.trailing, 14)
            ScrollView {
                LazyVStack(spacing: 3) {
                    if model.notes.isEmpty {
                        Text("保存后会显示在这里").font(.system(size: 12)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 11).padding(.top, 7)
                    }
                    ForEach(model.notes.prefix(12)) { note in
                        SideButton(symbol: "doc", text: note.title, count: nil,
                                   active: model.page == .editor && model.current?.id == note.id, small: true) { model.edit(note) }
                            .contextMenu { NoteMenu(note: note) }
                    }
                }.padding(.horizontal, 12).padding(.bottom, 8)
            }
            VStack(spacing: 11) {
                SideButton(symbol: "gearshape", text: "设置", count: nil, active: model.page == .settings) { model.navigate(.settings) }
                Divider().padding(.horizontal, 7)
                Button { model.update { $0.paused.toggle() } } label: {
                    HStack(spacing: 8) {
                        Circle().fill(model.prefs.paused ? .orange : .green).frame(width: 7, height: 7)
                        Text(model.prefs.paused ? "记录已暂停" : "正在记录").font(.system(size: 12))
                        Spacer()
                        Image(systemName: model.prefs.paused ? "play.circle" : "pause.circle").font(.system(size: 14))
                    }.foregroundStyle(.secondary).contentShape(Rectangle()).padding(.horizontal, 12).frame(height: 24)
                }.buttonStyle(.plain).help(model.prefs.paused ? "继续记录剪贴板" : "暂停记录剪贴板")
            }.padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 15)
        }.background(MaterialView())
    }
}

private struct SideButton: View {
    var symbol: String
    var text: String
    let count: Int?
    var active: Bool
    var small = false
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: small ? 13 : 15, weight: .medium)).frame(width: 20)
                    .foregroundColor(active ? Color.tintBlue : small ? .secondary : .primary.opacity(0.77))
                Text(text).font(.system(size: small ? 13 : 14, weight: active ? .medium : .regular)).lineLimit(1)
                Spacer(minLength: 4)
                if let count {
                    Text("\(count)").font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(active ? .tintBlue : .secondary).monospacedDigit()
                }
            }.padding(.horizontal, 11).frame(height: small ? 31 : 37)
                .foregroundColor(active ? Color.tintBlue : .primary)
                .background(active ? Color.tintBlue.opacity(0.13) : hover ? .subtle : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}

struct PageHeader<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: () -> Actions
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 20, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 6)
            actions()
        }.padding(.horizontal, 26).frame(height: 70).background(WindowDragArea())
    }
}

struct EditorView: View {
    @EnvironmentObject var model: Model
    private enum Field { case title, content }
    @FocusState private var focus: Field?
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ToolbarButton(symbol: "chevron.left", text: "我的文本", tint: .secondary) { model.navigate(.library) }
                Spacer()
                ToolbarButton(symbol: "doc.on.doc", text: "复制") { model.copyDraft() }.disabled(model.body.isEmpty)
                ToolbarButton(symbol: "square.and.arrow.down", text: "另存为 .txt") { model.export(title: model.name, content: model.body) }
                    .disabled(!model.valid).help("直接保存到桌面  ⇧⌘S")
                Divider().frame(height: 18).padding(.horizontal, 8)
                Button { model.save() } label: { HStack(spacing: 8) { Text("保存文本"); KeyCap("⌘ S", inverse: true) } }
                    .buttonStyle(MainButton()).disabled(!model.valid || !model.dirty)
            }.padding(.leading, 16).padding(.trailing, 24).frame(height: 66).background(WindowDragArea())
            Divider()
            VStack(spacing: 16) {
                TextField("文本名称", text: $model.name).textFieldStyle(.plain).font(.system(size: 24, weight: .semibold))
                    .focused($focus, equals: .title).onSubmit { focus = .content }.accessibilityLabel("文本名称")
                Divider()
                ZStack(alignment: .topLeading) {
                    if model.body.isEmpty {
                        Text("在这里输入或粘贴文本…").font(.system(size: 15)).foregroundStyle(.tertiary)
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                    TextEditor(text: $model.body).font(.system(size: 15)).lineSpacing(5)
                        .scrollContentBackground(.hidden).focused($focus, equals: .content)
                        .accessibilityLabel("文本内容")
                }.padding(.horizontal, -5)
            }.padding(.horizontal, 34).padding(.top, 30).padding(.bottom, 14)
            Divider()
            HStack(spacing: 8) {
                Image(systemName: model.dirty ? "circle.fill" : model.current == nil ? "square.and.pencil" : "checkmark.circle")
                    .font(.system(size: model.dirty ? 7 : 12)).foregroundColor(model.dirty ? .orange : .secondary)
                Text(model.dirty ? "未保存" : model.current == nil ? "新建文本" : "已保存在本机")
                Spacer()
                Text("\(model.body.count) 字").monospacedDigit()
            }.font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 26).frame(height: 42)
        }
        .onAppear { placeFocus() }
        .onChange(of: model.focusEditor) { _ in placeFocus() }
    }
    func placeFocus() { DispatchQueue.main.async { focus = model.name.isEmpty ? .title : .content } }
}
