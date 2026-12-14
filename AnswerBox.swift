// Answer Box: a small window that always shows ChatGPT's latest answer to an auto-sent copy.
// Like the dot it stays on screen when Glass Chat is hidden, until you close it (⌥B or the menu). Off until switched on.
import AppKit
import Carbon.HIToolbox

// The whole box is a handle for moving it, also the text. (The answer is on the clipboard, so selecting it here isn't needed.)
final class AnswerText: NSTextView { override var mouseDownCanMoveWindow: Bool { true } }

let answerText: AnswerText = {
    let t = AnswerText()
    t.isEditable = false
    t.isSelectable = false
    t.drawsBackground = false // the box's own color shows through
    t.autoresizingMask = [.width]
    t.setAccessibilityLabel("Latest answer")
    return t
}()

let answerPanel: Panel = {
    // borderless: no title bar, no light line at the top, and it can be dragged much shorter than a window with a title bar
    // nonactivating: clicking or scrolling it doesn't take you out of the app you are in
    let p = Panel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 140),
                  styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
    p.title = "Answer"
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.isMovableByWindowBackground = true
    p.minSize = NSSize(width: 30, height: 8)
    p.level = .floating
    p.hidesOnDeactivate = false
    p.canHide = false
    p.becomesKeyOnlyIfNeeded = true
    p.isReleasedWhenClosed = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let box = NSView(frame: NSRect(origin: .zero, size: p.frame.size)) // carries the color and round corners; a scroll view loses them on redraw
    box.wantsLayer = true
    box.layer?.masksToBounds = true
    let scroll = NSScrollView(frame: box.bounds)
    scroll.autoresizingMask = [.width, .height]
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    scroll.drawsBackground = false
    answerText.frame = NSRect(origin: .zero, size: scroll.contentSize)
    scroll.documentView = answerText
    box.addSubview(scroll)
    p.contentView = box
    if !p.setFrameUsingName("answer"), let s = NSScreen.screens.first?.visibleFrame { // first time: bottom right, above the dot
        p.setFrameOrigin(NSPoint(x: s.maxX - p.frame.width - 14, y: s.minY + 14))
    }
    p.setFrameAutosaveName("answer")
    NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: p, queue: .main) { _ in fitAnswerText(p) }
    fitAnswerText(p)
    return p
}()

// A box too short for one normal line gets smaller text, so one line always fits.
func fitAnswerText(_ p: NSWindow) {
    let h = p.frame.height, inset = min(3, h * 0.08)
    answerText.textContainerInset = NSSize(width: 6, height: inset)
    answerText.font = .systemFont(ofSize: min(13, (h - 2 * inset) / 1.25))
    p.contentView?.layer?.cornerRadius = min(10, h / 3)
}

extension App {
    var answerBox: Bool { UserDefaults.standard.bool(forKey: "answerBox") }

    @objc func toggleAnswerBox() {
        UserDefaults.standard.set(!answerBox, forKey: "answerBox")
        if answerBox { showAnswerBox() } else { answerPanel.orderOut(nil); answerTimer?.invalidate(); updateClearKey() }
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
        updateAnswerLook()
        startAnswerTimer()
    }

    var answerSeconds: Int { UserDefaults.standard.object(forKey: "answerSeconds") as? Int ?? 5 } // up to 5 words; 0 = never clear
    var answerLongSeconds: Int { UserDefaults.standard.object(forKey: "answerLongSeconds") as? Int ?? 30 }

    @objc func setAnswerSeconds(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag, forKey: "answerSeconds")
        startAnswerTimer()
    }
    @objc func setAnswerLongSeconds(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag, forKey: "answerLongSeconds")
        startAnswerTimer()
    }

    // Counts only while the box is open, so an answer that came while it was closed can still be read.
    func startAnswerTimer() {
        answerTimer?.invalidate()
        let words = answerText.string.split(whereSeparator: \.isWhitespace).count
        let seconds = words <= 5 ? answerSeconds : answerLongSeconds
        guard answerBox, seconds > 0, words > 0 else { return }
        answerTimer = .scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { [self] _ in clearAnswer() }
    }

    func clearAnswer() {
        answerTimer?.invalidate()
        answerText.string = ""
        updateAnswerLook()
    }

    // The clear key is taken only while there is an answer to clear, so a single key like § still types the rest of the time.
    func updateClearKey() {
        if answerBox && !answerText.string.isEmpty { register(5) }
        else if let key = hotKeys.removeValue(forKey: 5) { UnregisterEventHotKey(key) }
    }

    @objc func answerOpacitySlid(_ sender: NSSlider) {
        applyAnswerOpacity(CGFloat(sender.doubleValue))
        UserDefaults.standard.set(sender.doubleValue, forKey: "answerOpacity")
    }

    var answerTextOpacity: CGFloat { UserDefaults.standard.object(forKey: "answerTextOpacity") as? CGFloat ?? 1 }

    @objc func answerTextOpacitySlid(_ sender: NSSlider) {
        UserDefaults.standard.set(sender.doubleValue, forKey: "answerTextOpacity")
        if answerText.string.isEmpty { showAnswer("Answers look like this.") }
        updateAnswerLook()
        updateTextOpacityLabel()
    }
    func updateTextOpacityLabel() { answerTextOpacityLabel?.stringValue = "Answer text opacity: \(Int((answerTextOpacity * 100).rounded()))%" }

    var answerBackground: Bool { UserDefaults.standard.object(forKey: "answerBackground") as? Bool ?? true }

    // Saved as [red, green, blue], 0 to 1.
    func savedColor(_ key: String, _ standard: NSColor) -> NSColor {
        guard let c = UserDefaults.standard.array(forKey: key) as? [Double], c.count == 3 else { return standard }
        return NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)
    }
    var answerColor: NSColor { savedColor("answerColor", NSColor(srgbRed: 1 / 255, green: 160 / 255, blue: 31 / 255, alpha: 1)) }
    var answerTextColor: NSColor { savedColor("answerTextColor", NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)) }

    @objc func pickAnswerColor() {
        if !answerBackground { toggleAnswerBackground() } // otherwise there is nothing to see the color on
        openColorPicker(answerColor, #selector(answerColorPicked(_:)))
    }
    @objc func pickAnswerTextColor() { openColorPicker(answerTextColor, #selector(answerTextColorPicked(_:))) }

    func openColorPicker(_ now: NSColor, _ action: Selector) {
        if answerText.string.isEmpty { showAnswer("Answers look like this.") }
        let p = NSColorPanel.shared
        p.setTarget(nil) // setting the starting color must not count as picking one
        p.showsAlpha = false
        p.color = now
        p.setTarget(self)
        p.setAction(action)
        p.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }
    @objc func answerColorPicked(_ p: NSColorPanel) { saveColor(p.color, "answerColor") }
    @objc func answerTextColorPicked(_ p: NSColorPanel) { saveColor(p.color, "answerTextColor") }

    func saveColor(_ c: NSColor, _ key: String) {
        guard let c = c.usingColorSpace(.sRGB) else { return }
        UserDefaults.standard.set([c.redComponent, c.greenComponent, c.blueComponent].map { Double($0) }, forKey: key)
        if answerText.string.isEmpty { showAnswer("Answers look like this.") } else { updateAnswerLook(); startAnswerTimer() }
    }

    // What everyone starts with; changing, adding and removing only happens on their own Mac.
    static let startLooks: [[Double]] = [[1 / 255, 160 / 255, 31 / 255, 1, 1, 1]]
    // Saved looks to switch between: background and text together, as [r, g, b, r, g, b].
    var savedLooks: [[Double]] {
        get { (UserDefaults.standard.array(forKey: "answerSavedColors") as? [[Double]] ?? App.startLooks).filter { $0.count == 6 } }
        set { UserDefaults.standard.set(newValue, forKey: "answerSavedColors") }
    }
    var currentLook: [Double] { [answerColor, answerTextColor].flatMap { [$0.redComponent, $0.greenComponent, $0.blueComponent].map { Double($0) } } }

    @objc func saveLook() { if !savedLooks.contains(currentLook) { savedLooks.append(currentLook) } }
    @objc func useLook(_ sender: NSMenuItem) {
        let look = savedLooks[sender.tag]
        UserDefaults.standard.set(Array(look[..<3]), forKey: "answerColor")
        UserDefaults.standard.set(Array(look[3...]), forKey: "answerTextColor")
        updateAnswerLook()
    }
    @objc func removeLook(_ sender: NSMenuItem) { savedLooks.remove(at: sender.tag) }

    func lookName(_ look: [Double]) -> String { look[..<3].map { "\(Int(($0 * 255).rounded()))" }.joined(separator: ", ") }
    func lookImage(_ look: [Double]) -> NSImage {
        func color(_ i: Int) -> NSColor { NSColor(srgbRed: look[i], green: look[i + 1], blue: look[i + 2], alpha: 1) }
        return NSImage(size: NSSize(width: 26, height: 16), flipped: false) { r in
            color(0).setFill()
            NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
            ("Aa" as NSString).draw(at: NSPoint(x: 5, y: 1), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: color(3)])
            return true
        }
    }

    @objc func resetAnswerColors() {
        ["answerColor", "answerTextColor"].forEach { UserDefaults.standard.removeObject(forKey: $0) }
        updateAnswerLook()
    }

    @objc func toggleAnswerBackground() {
        UserDefaults.standard.set(!answerBackground, forKey: "answerBackground")
        updateAnswerLook()
    }

    func updateAnswerLook() {
        updateClearKey()
        answerText.textColor = answerTextColor.withAlphaComponent(answerTextOpacity)
        // Without a background a trace of color stays: macOS sends clicks straight through fully clear windows, so no moving or scrolling.
        answerPanel.contentView?.layer?.backgroundColor = answerColor.withAlphaComponent(answerBackground ? 1 : 0.01).cgColor
        // A box you can't see shouldn't block clicks on what's underneath.
        answerPanel.ignoresMouseEvents = answerPanel.alphaValue == 0 || (!answerBackground && (answerText.string.isEmpty || answerTextOpacity == 0))
    }

    func applyAnswerOpacity(_ a: CGFloat) {
        answerPanel.alphaValue = a
        updateAnswerLook()
        answerOpacityLabel?.stringValue = "Answer Box opacity: \(Int((a * 100).rounded()))%"
    }
}
weak var answerOpacityLabel: NSTextField?
weak var answerTextOpacityLabel: NSTextField?
var answerTimer: Timer?
