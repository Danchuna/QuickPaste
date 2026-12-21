import SwiftUI
import AppKit

extension Color {
    static let ocean = Color(red: 0.12, green: 0.43, blue: 0.94)
    static let tintBlue = Color(nsColor: .systemBlue)
    static let canvas = Color(nsColor: .textBackgroundColor)
    static let rule = Color.primary.opacity(0.085)
    static let subtle = Color.primary.opacity(0.045)
}

struct MaterialView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) { nsView.material = material }
}

struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with e: NSEvent) {
            if e.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: e) }
        }
    }
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

struct KeyCap: View {
    let text: String
    var inverse = false
    init(_ text: String, inverse: Bool = false) { self.text = text; self.inverse = inverse }
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium, design: .rounded)).lineLimit(1)
            .padding(.horizontal, 6).frame(minWidth: 23, minHeight: 20)
            .foregroundStyle(inverse ? Color.white : Color.secondary)
            .background(inverse ? Color.white.opacity(0.2) : .subtle, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(inverse ? Color.clear : .rule, lineWidth: 0.65))
    }
}

struct MainButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Styled(configuration: configuration) }
    struct Styled: View {
        let configuration: Configuration
        @Environment(\.isEnabled) var enabled
        @State private var hover = false
        var body: some View {
            configuration.label.font(.system(size: 13, weight: .medium)).foregroundColor(.white)
                .padding(.horizontal, 14).frame(height: 34)
                .background(LinearGradient(colors: [Color(red: 0.22, green: 0.56, blue: 1), .ocean],
                                            startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.black.opacity(0.06)))
                .shadow(color: .ocean.opacity(0.20), radius: 4, y: 2)
                .brightness(configuration.isPressed ? -0.10 : (hover ? 0.04 : 0))
                .opacity(enabled ? 1 : 0.43).onHover { hover = $0 }
        }
    }
}
struct ToolbarButton: View {
    var symbol: String
    var text: String
    var showTitle = true
    var tint: Color = .primary
    var onClick: () -> Void
    @Environment(\.isEnabled) var enabled
    @State private var hover = false
    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                if showTitle { Text(text).font(.system(size: 13)) }
            }
            .foregroundStyle(tint.opacity(enabled ? 0.88 : 0.3))
            .padding(.horizontal, 9).frame(minWidth: 30, minHeight: 30)
            .background(hover && enabled ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(text).accessibilityLabel(text).onHover { hover = $0 }
    }
}

struct SearchField: View {
    @Binding var term: String
    var placeholder: String
    var focusTrigger: UUID
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(placeholder, text: $term).textFieldStyle(.plain).focused($focused)
                .onExitCommand { term = ""; focused = false }
            if term.isEmpty && !focused { KeyCap("⌘ F") }
            if !term.isEmpty {
                Button { term = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 11).frame(height: 35)
        .background(Color.subtle, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(focused ? Color.tintBlue.opacity(0.75) : Color.clear, lineWidth: 1.4))
        .onChange(of: focusTrigger) { _ in focused = true }
    }
}

struct TypeIcon: View {
    @EnvironmentObject var model: Model
    var choice: Choice
    var size: CGFloat = 37
    var selected: Bool = false
    private var tint: Color {
        switch choice {
        case .note: return .tintBlue
        case .clip(let item):
            switch item.kind { case .text: return .tintBlue; case .files: return .orange; case .link: return .purple; case .image: return .teal }
        }
    }
    private var icon: String {
        switch choice { case .note: return "doc.text"; case .clip(let c): return c.kind.icon }
    }
    var body: some View {
        if case .clip(let c) = choice, let image = model.thumbnails.thumbnail(for: c, in: model.db) {
            Image(nsImage: image).resizable().scaledToFill().frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            Image(systemName: icon).font(.system(size: size * 0.45, weight: .medium))
                .foregroundColor(selected ? .white : tint).frame(width: size, height: size)
                .background(selected ? Color.white.opacity(0.18) : tint.opacity(0.1), in: RoundedRectangle(cornerRadius: size * 0.26))
        }
    }
}

struct WelcomeArt: View {
    var history = false
    @Environment(\.colorScheme) var scheme
    var body: some View {
        ZStack {
            Circle().fill(Color.tintBlue.opacity(0.05)).frame(width: 137, height: 137)
            Circle().stroke(Color.tintBlue.opacity(0.083), lineWidth: 1).frame(width: 160, height: 160)
            RoundedRectangle(cornerRadius: 13).fill(LinearGradient(colors: [Color.cyan.opacity(0.8), Color.ocean],
                startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 76, height: 93).rotationEffect(.degrees(-14)).offset(x: -13, y: 0)
            ZStack {
                RoundedRectangle(cornerRadius: 13).fill(LinearGradient(colors: [.white, Color(red: 0.89, green: 0.93, blue: 1)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 13).stroke(Color.ocean.opacity(0.17), lineWidth: 1)
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array([28, 48, 48, 34].enumerated()), id: \.offset) { _, w in
                        Capsule().fill(w == 28 ? Color.ocean : Color.ocean.opacity(0.28)).frame(width: CGFloat(w), height: w == 28 ? 6 : 4)
                    }
                }
            }.frame(width: 77, height: 95).rotationEffect(.degrees(6)).offset(x: 10, y: 4)
                .shadow(color: .ocean.opacity(scheme == .dark ? 0.3 : 0.17), radius: 8, y: 6)
            Image(systemName: history ? "clock.fill" : "plus.circle.fill")
                .font(.system(size: 38, weight: .medium)).symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.ocean).background(Circle().fill(.white).padding(3))
                .overlay(Circle().stroke(.white, lineWidth: 2.5).padding(1))
                .shadow(color: .ocean.opacity(0.22), radius: 4, y: 2).offset(x: 43, y: 36)
            Image(systemName: "sparkle").font(.system(size: 18)).foregroundStyle(.cyan).offset(x: 59, y: -48)
            Image(systemName: "sparkle").font(.system(size: 12)).foregroundStyle(Color.tintBlue).offset(x: -66, y: 36)
        }.frame(width: 186, height: 172).accessibilityHidden(true)
    }
}
