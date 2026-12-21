import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: Model
    @State private var limit = ""
    @State private var confirmReset = false
    @FocusState private var editingLimit: Bool
    private var modified: Bool { limit != String(model.prefs.limit) }
    private func apply() {
        guard let amount = Int(limit.cleaned), (1...Preferences.maximum).contains(amount) else {
            limit = String(model.prefs.limit)
            model.toast("请输入 1 到 1000 之间的整数", error: true)
            return
        }
        model.update { $0.limit = amount }
        limit = String(model.prefs.limit)
        editingLimit = false
    }
    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "设置") { EmptyView() }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section("剪贴板", icon: "clipboard") {
                        row("记录剪贴板", "只记录快捷粘贴运行期间新复制的内容") {
                            Toggle("记录剪贴板", isOn: Binding(get: { !model.prefs.paused }, set: { on in model.update { $0.paused = !on } }))
                                .toggleStyle(.switch).labelsHidden().controlSize(.small)
                        }
                        Divider()
                        row("历史记录上限", "默认 50 条，最多 1000 条。超出后移除最早的记录。") {
                            HStack(spacing: 7) {
                                TextField("50", text: $limit).multilineTextAlignment(.trailing).frame(width: 60)
                                    .focused($editingLimit).onSubmit { apply() }.accessibilityLabel("历史记录上限")
                                Text("条").foregroundStyle(.secondary)
                                Button("应用") { apply() }.disabled(!modified)
                            }
                        }
                        Divider()
                        row("已保留 \(model.clips.count) 条记录", "清空历史不会删除手动保存的文本") {
                            Button("清空历史…") { model.clear() }.disabled(model.clips.isEmpty)
                        }
                    }
                    section("快捷粘贴", icon: "keyboard") {
                        row("辅助功能", model.hasAccess ? "已允许在原输入框粘贴" : "允许快捷粘贴定位光标，并将所选内容粘贴到原输入框。") {
                            if model.hasAccess {
                                Label("已授权", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            } else {
                                HStack(spacing: 10) {
                                    if model.checkingAccess || model.resettingAccess {
                                        ProgressView().controlSize(.small)
                                        Text(model.resettingAccess ? "正在重新申请" : "正在检测").foregroundStyle(.secondary)
                                    } else {
                                        Button("重新检测") { model.recheckAccessibility() }.buttonStyle(.link)
                                    }
                                    Button("打开系统设置…") { model.openPermissionSettings() }.disabled(model.resettingAccess)
                                }
                            }
                        }
                        if !model.hasAccess {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("系统开关已打开，仍无法粘贴？").font(.system(size: 12.5, weight: .medium))
                                Text("旧版授权可能已失效。重新申请后，请在系统设置中允许当前版本的快捷粘贴。")
                                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 12) {
                                    Button("重新申请…") { confirmReset = true }.disabled(model.resettingAccess)
                                    Button("在访达中显示当前应用") {
                                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                                    }.buttonStyle(.link)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12).background(Color.tintBlue.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
                                .padding(.bottom, 12)
                        }
                        Divider()
                        row("打开快捷面板", nil) { KeyCap("⌥ V") }
                        Divider()
                        row("打开主窗口", nil) { KeyCap("⌥ W") }
                    }
                    section("外观", icon: "circle.lefthalf.filled") {
                        row("窗口外观", nil) {
                            Picker("外观", selection: Binding(get: { model.prefs.appearance }, set: { next in model.update { $0.appearance = next } })) {
                                ForEach(Appearance.allCases, id: \.self) { option in Text(option.title).tag(option) }
                            }.labelsHidden().pickerStyle(.segmented).frame(width: 220)
                        }
                    }
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "internaldrive")
                        Text("记录只保存在本机。快捷粘贴会跳过标记为保密或临时的内容。文件记录只保存路径，原文件移动后可能无法再次粘贴。")
                            .fixedSize(horizontal: false, vertical: true)
                    }.font(.system(size: 12)).foregroundStyle(.secondary)
                }.padding(.horizontal, 29).padding(.vertical, 23).frame(maxWidth: 800)
                    .frame(maxWidth: .infinity)
            }
        }
        .onAppear { limit = String(model.prefs.limit) }
        .alert("重新申请快捷粘贴的辅助功能权限？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("重新申请") { model.requestAgainAfterConfirmation() }
        } message: {
            Text("只会移除快捷粘贴现有的辅助功能授权记录，然后由 macOS 再次请求许可。请在系统设置中手动开启。不会删除剪贴历史，也不会更改其他应用的权限。")
        }
    }
    func section<Content: View>(_ title: String, icon: String, @ViewBuilder rows: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(Color.tintBlue).font(.system(size: 15))
                Text(title).font(.system(size: 14, weight: .semibold))
            }
            VStack(spacing: 0) { rows() }.padding(.horizontal, 16)
                .background(Color.primary.opacity(0.028), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.rule, lineWidth: 0.8))
        }
    }
    func row<Content: View>(_ title: String, _ detail: String?, @ViewBuilder control: () -> Content) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13.5, weight: .medium))
                if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            control().fixedSize()
        }.padding(.vertical, 13)
    }
}
