import AppKit
import Carbon.HIToolbox
import ApplicationServices

private let hotKeySignature: OSType = 0x51545042
private func dispatchHotKey(_: EventHandlerCallRef?, _ event: EventRef?, _ context: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var key = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID), nil,
                                   MemoryLayout<EventHotKeyID>.size, nil, &key)
    guard status == noErr, key.signature == hotKeySignature else { return OSStatus(eventNotHandledErr) }
    let manager = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
    let number = key.id
    DispatchQueue.main.async { manager.handle(number) }
    return noErr
}

final class HotKeys {
    private var registered: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    var handle: (UInt32) -> Void = { _ in }
    func install() -> [String] {
        release()
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), dispatchHotKey, 1, &event,
                                         Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else { return ["⌥V", "⌥W"] }
        var failed: [String] = []
        for (key, id, label) in [(kVK_ANSI_V, UInt32(1), "⌥V"), (kVK_ANSI_W, UInt32(2), "⌥W")] {
            var ref: EventHotKeyRef?
            let code = RegisterEventHotKey(UInt32(key), UInt32(optionKey), EventHotKeyID(signature: hotKeySignature, id: id),
                                           GetApplicationEventTarget(), 0, &ref)
            if code == noErr, let ref { registered.append(ref) } else { failed.append(label) }
        }
        return failed
    }
    func release() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered.removeAll()
        if let handler { RemoveEventHandler(handler); self.handler = nil }
    }
    deinit { release() }
}

enum Placement {
    static func frame(size: NSSize, target: CGRect, visible: CGRect) -> CGRect {
        let limits = visible.insetBy(dx: 8, dy: 8)
        let w = min(size.width, limits.width)
        let belowSpace = target.minY - limits.minY - 8
        let aboveSpace = limits.maxY - target.maxY - 8
        let available = max(belowSpace, aboveSpace)
        // On a small screen, sacrifice a row of results before covering the caret.
        let h = min(size.height, limits.height, max(260, floor(available)))
        let x = min(max(target.minX - 22, limits.minX), limits.maxX - w)
        let below = target.minY - h - 8
        let above = target.maxY + 8
        let proposedY = below >= limits.minY || (above + h > limits.maxY && target.midY > limits.midY) ? below : above
        let y = min(max(proposedY, limits.minY), limits.maxY - h)
        return NSRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
    }

    static func nextTo(_ target: CGRect?, size: NSSize) -> CGRect {
        let mouse = NSEvent.mouseLocation
        let anchor = target ?? CGRect(origin: mouse, size: .zero)
        let point = CGPoint(x: anchor.minX, y: anchor.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ??
                     NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        return frame(size: size, target: anchor, visible: screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 900, height: 640))
    }
}

enum AccessibilityTarget {
    static func get(_ element: AXUIElement, _ attr: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &value) == .success else { return nil }
        return value
    }
    static func focused(_ pid: pid_t) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.15)
        guard let elem = get(application, kAXFocusedUIElementAttribute),
              CFGetTypeID(elem) == AXUIElementGetTypeID() else { return nil }
        let result = elem as! AXUIElement
        AXUIElementSetMessagingTimeout(result, 0.15)
        return result
    }
    private static func appKitRect(_ r: CGRect) -> CGRect? {
        guard let top = NSScreen.screens.first?.frame.maxY,
              r.minX.isFinite, r.maxY.isFinite, r.height > 0, r.height < 200 else { return nil }
        let converted = CGRect(x: r.minX, y: top - r.maxY, width: max(r.width, 1), height: r.height)
        return NSScreen.screens.contains { $0.frame.intersects(converted) } ? converted : nil
    }
    static func anchor(for element: AXUIElement) -> CGRect? {
        if let selection = get(element, kAXSelectedTextRangeAttribute), CFGetTypeID(selection) == AXValueGetTypeID() {
            var range = CFRange()
            if AXValueGetValue(selection as! AXValue, .cfRange, &range), range.location >= 0, range.location < Int.max {
                // Some editors only expose bounds for a character, not a zero-length caret.
                let location = range.location
                let options = [CFRange(location: location, length: 0), CFRange(location: location, length: 1),
                               CFRange(location: max(0, location - 1), length: 1)]
                for (index, candidate) in options.enumerated() {
                    var candidate = candidate
                    var bounds: CFTypeRef?
                    var rect = CGRect.zero
                    if let value = AXValueCreate(.cfRange, &candidate),
                       AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, value, &bounds) == .success,
                       let bounds, CFGetTypeID(bounds) == AXValueGetTypeID(),
                       AXValueGetValue(bounds as! AXValue, .cgRect, &rect) {
                        if index == 2 { rect.origin.x = rect.maxX }
                        if let result = appKitRect(rect) { return result }
                    }
                }
            }
        }
        var p = CGPoint.zero, s = CGSize.zero
        if let pos = get(element, kAXPositionAttribute), let sz = get(element, kAXSizeAttribute),
           CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(sz) == AXValueGetTypeID(),
           AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(sz as! AXValue, .cgSize, &s),
           s.height <= 110, s.width > 0 {
            return appKitRect(CGRect(origin: p, size: s))
        }
        return nil
    }
}

// Keep a reference to the original destination. Never post a paste to an unrelated foreground app.
final class PasteDestination {
    let application: NSRunningApplication?
    let originalElement: AXUIElement?
    weak var localResponder: NSTextView?
    weak var localWindow: NSWindow?
    let anchor: CGRect?
    var isLocal: Bool { application?.processIdentifier == getpid() }
    var canPaste: Bool { isLocal ? localResponder?.isEditable == true : AXIsProcessTrusted() && application != nil }

    init() {
        application = NSWorkspace.shared.frontmostApplication
        if application?.processIdentifier == getpid() {
            originalElement = nil
            localWindow = NSApp.keyWindow
            if let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.isEditable {
                localResponder = text
                let rect = text.firstRect(forCharacterRange: text.selectedRange(), actualRange: nil)
                anchor = rect.height > 0 ? rect : nil
            } else { anchor = nil }
        } else if let pid = application?.processIdentifier, let element = AccessibilityTarget.focused(pid) {
            originalElement = element
            anchor = AccessibilityTarget.anchor(for: element)
        } else {
            originalElement = nil
            anchor = nil
        }
    }

    func paste(clipboard: Clipboard, fallback: @escaping () -> Void) {
        guard canPaste, let app = application, !app.isTerminated else { fallback(); return }
        let change = clipboard.board.changeCount
        if isLocal {
            guard let responder = localResponder, let window = localWindow, responder.window === window,
                  window.makeFirstResponder(responder) else { fallback(); return }
            window.makeKey()
            if let value = clipboard.board.string(forType: .string) { responder.insertText(value, replacementRange: responder.selectedRange()) }
            else if clipboard.board === NSPasteboard.general { responder.paste(nil) }
            else { fallback() }
            return
        }
        // Nonactivating panels usually keep the destination active, including in full screen.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() { app.activate(options: []) }
        func pasteWhenReady(_ tries: Int) {
            guard clipboard.board.changeCount == change else { return }
            let flags = CGEventSource.flagsState(.combinedSessionState)
            let busy = !flags.intersection([.maskAlternate, .maskControl, .maskShift, .maskCommand]).isEmpty
            let active = NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
            if (busy || !active) && tries < 36 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { pasteWhenReady(tries + 1) }
                return
            }
            guard active, !busy, !app.isTerminated, AXIsProcessTrusted() else { fallback(); return }
            if let old = self.originalElement, let new = AccessibilityTarget.focused(app.processIdentifier), !CFEqual(old, new) {
                fallback(); return
            }
            guard let source = CGEventSource(stateID: .combinedSessionState),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
                fallback(); return
            }
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.postToPid(app.processIdentifier)
            up.postToPid(app.processIdentifier)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { pasteWhenReady(0) }
    }
}
