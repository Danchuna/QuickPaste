import SwiftUI
import Carbon.HIToolbox

final class PanelSession: ObservableObject {
    let model: Model
    let canPaste: Bool
    let showPermission: Bool
    @Published var notes = false
    @Published var query = ""
    @Published var selected: String?
    var choose: (Choice) -> Void = { _ in }
    var close: () -> Void = {}
    var main: () -> Void = {}
    var permission: () -> Void = {}

    init(_ model: Model, canPaste: Bool, showPermission: Bool) {
        self.model = model
        self.canPaste = canPaste
        self.showPermission = showPermission
        notes = model.clips.isEmpty && !model.notes.isEmpty
    }
    var rows: [Choice] {
        let q = query.cleaned
        let items = notes ? model.notes.map(Choice.note) : model.clips.map(Choice.clip)
        return q.isEmpty ? items : items.filter { $0.matches(q) }
    }
    func current(_ rows: [Choice]) -> Choice? {
        if let selected, let match = rows.first(where: { $0.id == selected }) { return match }
        return rows.first
    }
    func move(_ delta: Int) {
        let results = rows
        guard !results.isEmpty else { return }
        let index = results.firstIndex { $0.id == selected } ?? 0
        selected = results[(index + delta + results.count) % results.count].id
    }
    func switchTab(_ toNotes: Bool) {
        notes = toNotes
        selected = nil
    }
    func handle(_ code: Int) -> Bool {
        switch code {
        case kVK_DownArrow: move(1)
        case kVK_UpArrow: move(-1)
        case kVK_Return, kVK_ANSI_KeypadEnter: if let item = current(rows) { choose(item) }
        case kVK_Tab: switchTab(!notes)
        case kVK_Escape: if query.isEmpty { close() } else { query = "" }
        default: return false
        }
        return true
    }
}

// A result must respond to the first click even if the target app is still active.
private final class PanelContent<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// Keep the live backdrop on the window itself. Only the clear foreground hosts SwiftUI.
final class FrostedPanelSurface: NSVisualEffectView {
    static let radius: CGFloat = 20

    init<Content: View>(frame: NSRect, content: Content) {
        super.init(frame: frame)
        material = .menu
        blendingMode = .behindWindow
        state = .active
        maskImage = Self.roundedMask

        let host = PanelContent(rootView: content)
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }

    required init?(coder: NSCoder) { fatalError("FrostedPanelSurface is constructed in code") }

    private static let roundedMask: NSImage = {
        let r = FrostedPanelSurface.radius
        let size = NSSize(width: 2 * r + 1, height: 2 * r + 1)
        let mask = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        mask.resizingMode = .stretch
        return mask
    }()
}

private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var session: PanelSession?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true,
           session?.handle(Int(event.keyCode)) == true { return }
        super.sendEvent(event)
    }
    override func resignKey() {
        super.resignKey()
        if isVisible { session?.close() }
    }
}


final class QuickController {
    let model: Model
    private var panel: FloatingPanel?
    private var outside: Any?
    private var localOutside: Any?
    private var hud: NSPanel?
    init(model: Model) { self.model = model }
    var visible: Bool { panel?.isVisible == true }
    func toggle() {
        if visible { hide(); return }
        guard NSApp.modalWindow == nil else { return }
        model.capture()
        let dest = PasteDestination()
        model.refreshAccessibility()
        let state = PanelSession(model, canPaste: dest.canPaste, showPermission: !model.hasAccess && !dest.isLocal)
        let wanted = QuickView.preferredSize(showPermission: state.showPermission)
        let frame = Placement.nextTo(dest.anchor, size: wanted)
        let newPanel = FloatingPanel(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                                     backing: .buffered, defer: false)
        panel = newPanel
        newPanel.session = state
        newPanel.level = .popUpMenu
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        newPanel.isFloatingPanel = true
        newPanel.hidesOnDeactivate = false
        newPanel.becomesKeyOnlyIfNeeded = false
        newPanel.isReleasedWhenClosed = false
        newPanel.backgroundColor = .clear
        newPanel.isOpaque = false
        newPanel.hasShadow = true
        newPanel.animationBehavior = .none
        newPanel.title = "快捷粘贴"
        state.close = { [weak self] in self?.hide() }
        state.main = { [weak self] in self?.hide(); self?.model.openMain?() }
        state.permission = { [weak self] in self?.hide(); self?.model.openPermissionSettings() }
        state.choose = { [weak self] item in self?.pick(item, dest) }
        newPanel.contentView = FrostedPanelSurface(
            frame: NSRect(origin: .zero, size: frame.size),
            content: QuickView(session: state).environmentObject(model)
        )
        newPanel.setFrame(frame, display: false)
        newPanel.makeKeyAndOrderFront(nil)
        newPanel.invalidateShadow()
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in self?.hide() }
        localOutside = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] event in
            if event.window !== self?.panel { self?.hide() }
            return event
        }
    }
    func hide() {
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
        if let localOutside { NSEvent.removeMonitor(localOutside); self.localOutside = nil }
        let old = panel
        panel = nil
        old?.session = nil
        old?.orderOut(nil)
        // The click may still be unwinding through SwiftUI's view hierarchy.
        if let old { DispatchQueue.main.async { old.contentView = nil } }
    }
    private func pick(_ item: Choice, _ destination: PasteDestination) {
        do { try model.put(item) }
        catch { hide(); message(error.localizedDescription); return }
        hide()
        #if PREVIEW
        if !destination.isLocal { message("已复制到测试剪贴板"); return }
        #endif
        destination.paste(clipboard: model.clipboard) { [weak self] in self?.message("已复制，按 ⌘V 粘贴") }
    }
    private func message(_ text: String) {
        hud?.orderOut(nil)
        let frame = Placement.nextTo(nil, size: CGSize(width: 290, height: 46))
        let view = NSPanel(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        view.level = .popUpMenu
        view.backgroundColor = .clear
        view.isOpaque = false
        view.hasShadow = true
        view.ignoresMouseEvents = true
        view.hidesOnDeactivate = false
        view.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        view.contentView = NSHostingView(rootView: Text(text).lineLimit(2).font(.system(size: 13, weight: .medium))
            .foregroundColor(.white).padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 12)))
        view.orderFrontRegardless()
        hud = view
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self, weak view] in
            view?.orderOut(nil)
            if self?.hud === view { self?.hud = nil }
        }
    }
}

struct QuickView: View {
    @EnvironmentObject var model: Model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject var session: PanelSession
    @FocusState private var focus: Bool
    static func preferredSize(showPermission: Bool) -> CGSize {
        CGSize(width: 452, height: showPermission ? 440 : 404)
    }
    private var dark: Bool { scheme == .dark }
    private var outline: RoundedRectangle { RoundedRectangle(cornerRadius: FrostedPanelSurface.radius, style: .circular) }

    var body: some View {
        let rows = session.rows
        let active = session.current(rows)?.id
        VStack(spacing: 0) {
            searchBar
            HStack(spacing: 5) {
                tab(false, "剪贴历史", "clock.arrow.circlepath")
                tab(true, "我的文本", "doc.text")
                Spacer()
                Text("\(rows.count) 条").font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).padding(.trailing, 6)
            }.padding(.horizontal, 13).frame(height: 40)
            Rectangle().fill(Color.primary.opacity(0.09)).frame(height: 1).padding(.horizontal, 15)
            if rows.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: !session.query.isEmpty ? "magnifyingglass" : session.notes ? "doc.text" : "clipboard")
                        .font(.system(size: 26)).foregroundStyle(.secondary)
                    Text(!session.query.isEmpty ? "没有匹配的内容" : session.notes ? "还没有保存的文本" :
                            model.prefs.paused ? "剪贴板记录已暂停" : "复制后，内容会出现在这里")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                    if session.notes && session.query.isEmpty {
                        Button("前往新建文本") { session.main(); model.edit() }.buttonStyle(.link)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(rows) { row in
                                QuickRow(row: row, active: active == row.id) { session.choose(row) }.id(row.id)
                            }
                        }.padding(.horizontal, 9).padding(.vertical, 6)
                    }
                    .scrollContentBackground(.hidden)
                    .onChange(of: active) { id in if let id { proxy.scrollTo(id) } }
                    .onChange(of: session.query) { _ in
                        session.selected = nil
                        if let id = rows.first?.id { proxy.scrollTo(id, anchor: .top) }
                    }
                }
            }
            if session.showPermission {
                Divider()
                HStack {
                    Label("授权后可直接粘贴到输入框", systemImage: "hand.raised")
                    Spacer()
                    Button("前往授权") { session.permission() }.buttonStyle(.link)
                }.font(.system(size: 12)).padding(.horizontal, 15).frame(height: 35)
            }
            Rectangle().fill(Color.primary.opacity(0.09)).frame(height: 1).padding(.horizontal, 15)
            HStack(spacing: 6) {
                KeyCap("↑ ↓"); Text("选择")
                KeyCap("↩"); Text(session.canPaste ? "粘贴" : "复制")
                KeyCap("⇥"); Text("切换")
                Spacer()
                Button { session.main() } label: { HStack(spacing: 5) { Text("主窗口"); KeyCap("⌥ W") } }
                    .buttonStyle(.plain)
            }.font(.system(size: 11.5)).foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 43)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
            } else {
                LinearGradient(colors: [.white.opacity(dark ? 0.065 : 0.16), .clear, .white.opacity(dark ? 0.015 : 0.04)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipShape(outline)
        .overlay {
            outline.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.34 : 0.9), .white.opacity(dark ? 0.11 : 0.4),
                .white.opacity(dark ? 0.19 : 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .overlay(outline.strokeBorder(Color.black.opacity(dark ? 0.34 : 0.11), lineWidth: 0.5))
                .allowsHitTesting(false)
        }
        .onAppear { DispatchQueue.main.async { focus = true } }
    }
    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            TextField(session.notes ? "搜索我的文本" : "搜索剪贴历史", text: $session.query)
                .font(.system(size: 14.5)).textFieldStyle(.plain).focused($focus)
            if !session.query.isEmpty {
                Button { session.query = ""; focus = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain).accessibilityLabel("清除搜索")
            }
            Button { session.close() } label: { KeyCap("esc") }.buttonStyle(.plain).accessibilityLabel("关闭")
        }
        .padding(.leading, 12).padding(.trailing, 9).frame(height: 37)
        .background(dark ? Color.black.opacity(0.21) : Color.white.opacity(0.48), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(dark ? 0.10 : 0.56), lineWidth: 0.8))
        .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 3)
    }
    private func tab(_ notes: Bool, _ label: String, _ icon: String) -> some View {
        let selected = session.notes == notes
        return Button { session.switchTab(notes); focus = true } label: {
            HStack(spacing: 5) { Image(systemName: icon); Text(label) }
                .font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 10).frame(height: 27)
                .foregroundColor(selected ? .tintBlue : .secondary)
                .background(selected ? Color.tintBlue.opacity(dark ? 0.19 : 0.115) : .clear, in: Capsule())
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

private struct QuickRow: View {
    var row: Choice
    var active: Bool
    var choose: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                TypeIcon(choice: row, size: 33, selected: active)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                    Group {
                        switch row {
                        case .note(let n): Text(n.content.preview)
                        case .clip(let c): Text("\(c.kind.label)  ·  \(c.date.shortTime)")
                        }
                    }.font(.system(size: 11.5)).lineLimit(1).foregroundColor(active ? .white.opacity(0.8) : .secondary)
                }
                Spacer(minLength: 0)
                if active { Image(systemName: "return").font(.system(size: 13, weight: .medium)).opacity(0.85) }
            }.foregroundColor(active ? .white : .primary)
                .padding(.horizontal, 11).frame(height: 49)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                    if active {
                        shape.fill(LinearGradient(colors: [Color(red: 0.08, green: 0.44, blue: 0.96).opacity(0.94),
                                                           Color(red: 0.11, green: 0.36, blue: 0.87).opacity(0.89)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(shape.strokeBorder(Color.white.opacity(0.21), lineWidth: 0.8))
                            .shadow(color: .ocean.opacity(0.16), radius: 3, y: 2)
                    } else if hover { shape.fill(Color.primary.opacity(0.07)) }
                }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}
