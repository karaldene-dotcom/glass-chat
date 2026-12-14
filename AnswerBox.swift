// Answer Box: a small window that always shows ChatGPT's latest answer to an auto-sent copy.
// Like the dot it stays on screen when Glass Chat is hidden, until you close it (⌥B or the menu). Off until switched on.
import AppKit
import Carbon.HIToolbox

let answerText: NSTextView = {
    let t = NSTextView()
    t.isEditable = false
    t.font = .systemFont(ofSize: 13)
    t.drawsBackground = false // the window's own color shows through
    t.textContainerInset = NSSize(width: 6, height: 3)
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
    p.isOpaque = false
    p.minSize = NSSize(width: 60, height: 32) // one line of text
    p.level = .floating
    p.hidesOnDeactivate = false
    p.canHide = false
    p.becomesKeyOnlyIfNeeded = true
    p.isReleasedWhenClosed = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let box = NSView(frame: NSRect(origin: .zero, size: p.frame.size))
    let strip: CGFloat = 10
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: box.frame.width, height: box.frame.height - strip))
    scroll.autoresizingMask = [.width, .height]
    scroll.automaticallyAdjustsContentInsets = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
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

    var answerBackground: Bool { UserDefaults.standard.object(forKey: "answerBackground") as? Bool ?? true }

    // Saved as [red, green, blue], 0 to 1.
    func savedColor(_ key: String, _ standard: NSColor) -> NSColor {
        guard let c = UserDefaults.standard.array(forKey: key) as? [Double], c.count == 3 else { return standard }
        return NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)
    }
    var answerColor: NSColor { savedColor("answerColor", NSColor(srgbRed: 0, green: 165 / 255, blue: 0, alpha: 1)) }
    var answerTextColor: NSColor { savedColor("answerTextColor", .white) }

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
        answerText.textColor = answerTextColor
        // Without a background a trace of color stays: macOS sends clicks straight through fully clear windows, so no moving or scrolling.
        answerPanel.backgroundColor = answerBackground ? answerColor : answerColor.withAlphaComponent(0.01)
        // A box you can't see shouldn't block clicks on what's underneath.
        answerPanel.ignoresMouseEvents = answerPanel.alphaValue == 0 || (!answerBackground && answerText.string.isEmpty)
    }

    func applyAnswerOpacity(_ a: CGFloat) {
        answerPanel.alphaValue = a
        updateAnswerLook()
        answerOpacityLabel?.stringValue = "Answer Box opacity: \(Int((a * 100).rounded()))%"
    }
}
weak var answerOpacityLabel: NSTextField?
var answerTimer: Timer?
