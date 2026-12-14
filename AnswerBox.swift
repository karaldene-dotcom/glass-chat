// Answer Box: a small green window that always shows ChatGPT's latest answer to an auto-sent copy.
// Like the dot it stays on screen when Glass Chat is hidden, until you close it (⌥B or the menu). Off until switched on.
import AppKit

let answerColor = NSColor(srgbRed: 0, green: 165 / 255, blue: 0, alpha: 1)

let answerText: NSTextView = {
    let t = NSTextView()
    t.isEditable = false
    t.font = .systemFont(ofSize: 13)
    t.textColor = .white
    t.backgroundColor = answerColor
    t.textContainerInset = NSSize(width: 6, height: 6)
    t.autoresizingMask = [.width]
    t.setAccessibilityLabel("Latest answer")
    return t
}()

let answerPanel: Panel = {
    // nonactivating: clicking or scrolling it doesn't take you out of the app you are in
    let p = Panel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 140),
                  styleMask: [.titled, .resizable, .utilityWindow, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
    // Just the green box: the title bar draws a light line at the top, so hide all of it, buttons included.
    p.title = "Answer"
    p.standardWindowButton(.closeButton)?.superview?.superview?.isHidden = true
    p.hasShadow = false
    p.isMovableByWindowBackground = true // the empty strip above the text is the handle
    p.backgroundColor = answerColor
    p.minSize = NSSize(width: 120, height: 60)
    p.level = .floating
    p.hidesOnDeactivate = false
    p.canHide = false
    p.becomesKeyOnlyIfNeeded = true
    p.isReleasedWhenClosed = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let box = NSView(frame: NSRect(origin: .zero, size: p.frame.size))
    let strip: CGFloat = 18
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: box.frame.width, height: box.frame.height - strip))
    scroll.autoresizingMask = [.width, .height]
    scroll.automaticallyAdjustsContentInsets = false
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    answerText.frame = NSRect(origin: .zero, size: scroll.contentSize)
    scroll.documentView = answerText
    box.addSubview(scroll)
    p.contentView = box
    if !p.setFrameUsingName("answer"), let s = NSScreen.screens.first?.visibleFrame { // first time: bottom right, above the dot
        p.setFrameOrigin(NSPoint(x: s.maxX - p.frame.width - 14, y: s.minY + 14))
    }
    p.setFrameAutosaveName("answer")
    return p
}()

extension App {
    var answerBox: Bool { UserDefaults.standard.bool(forKey: "answerBox") }

    @objc func toggleAnswerBox() {
        UserDefaults.standard.set(!answerBox, forKey: "answerBox")
        if answerBox { showAnswerBox() } else { answerPanel.orderOut(nil); answerTimer?.invalidate() }
    }

    func showAnswerBox() {
        guard answerBox else { return }
        applyAnswerOpacity(UserDefaults.standard.object(forKey: "answerOpacity") as? CGFloat ?? 1)
        answerPanel.orderFrontRegardless()
        startAnswerTimer()
    }

    func showAnswer(_ text: String) {
        answerText.string = text
        answerText.scroll(.zero)
        startAnswerTimer()
    }

    var answerSeconds: Int { UserDefaults.standard.object(forKey: "answerSeconds") as? Int ?? 5 } // 0 = never clear

    @objc func setAnswerSeconds(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag, forKey: "answerSeconds")
        startAnswerTimer()
    }

    // Counts only while the box is open, so an answer that came while it was closed can still be read.
    func startAnswerTimer() {
        answerTimer?.invalidate()
        guard answerBox, answerSeconds > 0, !answerText.string.isEmpty else { return }
        answerTimer = .scheduledTimer(withTimeInterval: TimeInterval(answerSeconds), repeats: false) { _ in answerText.string = "" }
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
var answerTimer: Timer?
