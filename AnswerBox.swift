// Answer Box: a small green window that always shows ChatGPT's latest answer to an auto-sent copy.
// Like the dot it stays on screen when Glass Chat is hidden, until you close it. Off until switched on in the menu.
import AppKit

let answerColor = NSColor(srgbRed: 0, green: 144 / 255, blue: 0, alpha: 1)

let answerText: NSTextView = {
    let t = NSTextView()
    t.isEditable = false
    t.font = .systemFont(ofSize: 13)
    t.textColor = .black
    t.backgroundColor = answerColor
    t.textContainerInset = NSSize(width: 6, height: 6)
    t.autoresizingMask = [.width]
    t.setAccessibilityLabel("Latest answer")
    return t
}()

let answerPanel: Panel = {
    // nonactivating: clicking or scrolling it doesn't take you out of the app you are in
    let p = Panel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 140),
                  styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: false)
    p.title = "Answer"
    p.backgroundColor = answerColor
    p.titlebarAppearsTransparent = true
    p.minSize = NSSize(width: 120, height: 60)
    p.level = .floating
    p.hidesOnDeactivate = false
    p.canHide = false
    p.becomesKeyOnlyIfNeeded = true
    p.isReleasedWhenClosed = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    answerText.frame = NSRect(origin: .zero, size: scroll.contentSize)
    scroll.documentView = answerText
    p.contentView = scroll
    if !p.setFrameUsingName("answer"), let s = NSScreen.screens.first?.visibleFrame { // first time: bottom right, above the dot
        p.setFrameOrigin(NSPoint(x: s.maxX - p.frame.width - 14, y: s.minY + 14))
    }
    p.setFrameAutosaveName("answer")
    NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: p, queue: .main) { _ in
        UserDefaults.standard.set(false, forKey: "answerBox") // its red button: stays closed until switched on again
    }
    return p
}()

extension App {
    var answerBox: Bool { UserDefaults.standard.bool(forKey: "answerBox") }

    @objc func toggleAnswerBox() {
        if answerBox { answerPanel.close(); return }
        UserDefaults.standard.set(true, forKey: "answerBox")
        showAnswerBox()
    }

    func showAnswerBox() {
        guard answerBox else { return }
        applyAnswerOpacity(UserDefaults.standard.object(forKey: "answerOpacity") as? CGFloat ?? 1)
        answerPanel.orderFrontRegardless()
    }

    func showAnswer(_ text: String) {
        answerText.string = text
        answerText.scroll(.zero)
    }

    @objc func answerOpacitySlid(_ sender: NSSlider) {
        applyAnswerOpacity(CGFloat(sender.doubleValue))
        UserDefaults.standard.set(sender.doubleValue, forKey: "answerOpacity")
    }

    func applyAnswerOpacity(_ a: CGFloat) {
        answerPanel.alphaValue = a
        answerPanel.ignoresMouseEvents = a == 0 // an invisible box shouldn't block clicks on what's underneath
        answerOpacityLabel?.stringValue = "Answer Box opacity: \(Int((a * 100).rounded()))%"
    }
}
weak var answerOpacityLabel: NSTextField?
