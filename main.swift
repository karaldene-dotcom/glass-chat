// Glass Chat: a see-through ChatGPT launcher. Our own window, so we control its opacity (no SIP changes).
import Cocoa
import WebKit
import Carbon.HIToolbox

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    // Let the window sit tucked into a corner or partly off screen; macOS would otherwise nudge it back on show.
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
}

// A global shortcut as Carbon wants it, plus how to show it in the menu.
struct Shortcut: Equatable { var code: UInt32; var mods: UInt32; var label: String }

final class App: NSObject, NSApplicationDelegate, WKUIDelegate, WKNavigationDelegate, NSWindowDelegate, WKScriptMessageHandler, NSMenuDelegate {
    var panel: Panel!
    var web: WKWebView!
    var hotKeys: [UInt32: EventHotKeyRef] = [:] // 1 = show/hide, 2 = auto-send on/off, 3 = opacity 0% / back, 4 = answer box, 5 = clear the answer
    var statusItem: NSStatusItem!
    var autoPaste = UserDefaults.standard.object(forKey: "autoPaste") as? Bool ?? true
    var popups: [NSWindow] = []
    var savedFrame: NSRect?
    var urlWatch: NSKeyValueObservation?
    let home = URL(string: "https://chatgpt.com/")!
    let forgetAfter: TimeInterval = 3 * 3600 // a chat left alone this long is replaced by a fresh one

    func touch() { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUsed") }
    var chatIsStale: Bool { Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: "lastUsed") > forgetAfter }
    var lastCopy = NSPasteboard.general.changeCount
    var pasteHintShown = false

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        NSApp.appearance = NSAppearance(named: .aqua) // light mode for the window and the page

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default() // keeps you logged in between launches
        cfg.userContentController.add(self, name: "glass") // the page reports finished answers here
        cfg.userContentController.add(self, name: "glassLog") // auto-send steps, numbers only, for ~/Library/Logs/GlassChat.log
        // Hide ChatGPT's "Writing" blocks: their own text box sat before the message box and caught auto-sent text.
        cfg.userContentController.addUserScript(WKUserScript(source: """
            const s = document.createElement('style');
            s.textContent = '[data-testid="chatgpt-writing-block"], [data-oai-writing-block-surface] { display: none !important; }';
            document.head.appendChild(s);
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: cfg)
        web.uiDelegate = self
        web.navigationDelegate = self
        // Google sign-in refuses embedded browsers, so present as plain Safari.
        web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.6 Safari/605.1.15"
        // Reopen the chat you were in (unless it's stale); remember every chat you move to (ChatGPT changes the URL per chat).
        let last = UserDefaults.standard.string(forKey: "lastChat").flatMap(URL.init(string:))
        urlWatch = web.observe(\.url) { [weak self] w, _ in // set up before loading, so a fresh start is saved too
            guard let u = w.url, u.host == "chatgpt.com" else { return }
            // ChatGPT's own "New chat" (e.g. when a chat is too long) switches in the page without loading it: empty the box there too.
            if u.path == "/", !w.isLoading, self?.lastPath != "/" { self?.clearBox() }
            self?.lastPath = u.path
            UserDefaults.standard.set(u.absoluteString, forKey: "lastChat")
            self?.touch()
        }
        if chatIsStale || last == nil || last?.path == "/" { freshChat() } else { web.load(URLRequest(url: last!)) }
        touch()

        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 640),
                      styleMask: [.titled, .closable, .resizable, .utilityWindow],
                      backing: .buffered, defer: false)
        panel.title = autoPaste ? "ChatGPT" : "ChatGPT (auto-paste off)"
        panel.contentView = web
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        applyOpacity(UserDefaults.standard.object(forKey: "opacity") as? CGFloat ?? 0.2)
        // Own save/restore: macOS's autosave pushes the window above the Dock on relaunch.
        if let f = UserDefaults.standard.string(forKey: "frame") { panel.setFrame(NSRectFromString(f), display: false) }
        else { panel.center() }
        panel.delegate = self
        windowDidResize(Notification(name: NSWindow.didResizeNotification))

        registerHotKey()
        updateDot()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: "Glass Chat")
        statusItem.menu = NSMenu()
        statusItem.menu?.delegate = self // filled in menuNeedsUpdate, so checkmarks and labels are always current
        // macOS has no "clipboard changed" event, so check twice a second (cheap: just compares a counter).
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in (NSApp.delegate as? App)?.checkClipboard() }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in (NSApp.delegate as? App)?.safariTick() }
        show()
        showAnswerBox()
        finishUpdate()
    }

    let defaultShortcuts: [UInt32: Shortcut] = [
        1: Shortcut(code: UInt32(kVK_ANSI_A), mods: UInt32(optionKey), label: "⌥A"), // same as ChatGPT's own launcher
        2: Shortcut(code: UInt32(kVK_ANSI_T), mods: UInt32(optionKey), label: "⌥T"),
        3: Shortcut(code: UInt32(kVK_ANSI_Z), mods: UInt32(optionKey), label: "⌥Z"),
        4: Shortcut(code: UInt32(kVK_ANSI_B), mods: UInt32(optionKey), label: "⌥B"),
        5: Shortcut(code: UInt32(kVK_ANSI_X), mods: UInt32(optionKey), label: "⌥X"),
    ]

    func shortcut(_ id: UInt32) -> Shortcut {
        if let d = UserDefaults.standard.dictionary(forKey: "shortcut\(id)"),
           let c = d["code"] as? Int, let m = d["mods"] as? Int, let l = d["label"] as? String {
            return Shortcut(code: UInt32(c), mods: UInt32(m), label: l)
        }
        return defaultShortcuts[id]!
    }

    func save(_ s: Shortcut?, for id: UInt32) {
        guard let s else { UserDefaults.standard.removeObject(forKey: "shortcut\(id)"); return }
        UserDefaults.standard.set(["code": Int(s.code), "mods": Int(s.mods), "label": s.label], forKey: "shortcut\(id)")
    }

    // (Re)register one global shortcut. False if another app already owns that key combination.
    @discardableResult func register(_ id: UInt32) -> Bool {
        if let old = hotKeys.removeValue(forKey: id) { UnregisterEventHotKey(old) }
        let s = shortcut(id)
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(s.code, s.mods, EventHotKeyID(signature: 0x474C4153, id: id),
                                  GetApplicationEventTarget(), 0, &ref) == noErr, let ref else { return false }
        hotKeys[id] = ref
        return true
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let app = NSApp.delegate as? App
            switch id.id { case 2: app?.toggleAutoPaste(); case 3: app?.toggleInvisible(); case 4: app?.toggleAnswerBox(); case 5: app?.clearAnswer(); default: app?.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
        register(2); register(3); register(4)
        if !register(1) {
            let a = NSAlert()
            a.messageText = "\(shortcut(1).label) is taken"
            a.informativeText = "Another app (probably ChatGPT) already uses \(shortcut(1).label). Pick a different shortcut from the Glass Chat icon in the menu bar → Shortcuts, or turn off ChatGPT's launcher shortcut in ChatGPT → Settings."
            a.runModal()
        }
    }

    // Menu bar menu: rebuilt each time it opens.
    func menuNeedsUpdate(_ m: NSMenu) {
        guard m === statusItem.menu else { return }
        m.removeAllItems()
        @discardableResult func add(_ title: String, _ action: Selector?, tag: Int = 0, on: Bool = false, to menu: NSMenu) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self; i.tag = tag; i.state = on ? .on : .off
            menu.addItem(i); return i
        }
        func submenu(_ title: String, _ sub: NSMenu) { let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""); i.submenu = sub; m.addItem(i) }

        add("\(panel.isVisible ? "Hide" : "Show") Glass Chat (\(shortcut(1).label))", #selector(menuShowHide), to: m)
        add("Auto-Send Copies (\(shortcut(2).label))", #selector(toggleAutoPaste), on: autoPaste, to: m)
        add("New Chat", #selector(newChat), to: m)
        add("Answer Box (\(shortcut(4).label))", #selector(toggleAnswerBox), on: answerBox, to: m)
        add("Unlock Copying in Safari", #selector(toggleUnlockCopy), on: unlockCopy, to: m)
        add("Find Box in Safari (⌘F without darkening)", #selector(toggleFindBox), on: findBox, to: m)
        m.addItem(.separator())

        // Opacity sliders right in the menu; the window changes live while you drag.
        func slider(_ value: CGFloat, _ name: String, _ action: Selector) -> NSTextField {
            let box = NSView(frame: NSRect(x: 0, y: 0, width: 230, height: 46))
            let label = NSTextField(labelWithString: "")
            label.frame = NSRect(x: 20, y: 25, width: 200, height: 16)
            label.font = .menuFont(ofSize: 0)
            let slider = NSSlider(value: Double(value), minValue: 0.0, maxValue: 1.0, target: self, action: action)
            slider.frame = NSRect(x: 18, y: 4, width: 194, height: 20)
            slider.isContinuous = true
            slider.setAccessibilityLabel(name)
            box.addSubview(label)
            box.addSubview(slider)
            let item = NSMenuItem()
            item.view = box
            m.addItem(item)
            return label
        }
        opacityLabel = slider(panel.alphaValue, "Opacity", #selector(opacitySlid(_:)))
        updateOpacityLabel()
        if answerBox {
            answerOpacityLabel = slider(answerPanel.alphaValue, "Answer Box opacity", #selector(answerOpacitySlid(_:)))
            applyAnswerOpacity(answerPanel.alphaValue)
            let colors = NSMenu()
            add("Show Background", #selector(toggleAnswerBackground), on: answerBackground, to: colors)
            add("Background Color…", #selector(pickAnswerColor), to: colors)
            add("Text Color…", #selector(pickAnswerTextColor), to: colors)
            colors.addItem(.separator())
            let now = currentLook, looks = savedLooks
            if !looks.contains(now) { add("Save These Colors", #selector(saveLook), to: colors) }
            for (i, look) in looks.enumerated() {
                add(lookName(look), #selector(useLook(_:)), tag: i, on: look == now, to: colors).image = lookImage(look)
                let remove = add("Remove \(lookName(look))", #selector(removeLook(_:)), tag: i, to: colors) // shown instead while Option is held
                remove.image = lookImage(look)
                remove.isAlternate = true
                remove.keyEquivalentModifierMask = .option
            }
            colors.addItem(.separator())
            add("Reset Colors", #selector(resetAnswerColors), to: colors)
            submenu("Answer Box Colors", colors)
            func clearAfter(_ title: String, _ now: Int, _ action: Selector) {
                let times = NSMenu()
                for s in [3, 5, 10, 20, 30, 60, 120, 0] { add(s == 0 ? "Never" : "\(s) seconds", action, tag: s, on: s == now, to: times) }
                submenu("\(title): \(now == 0 ? "Never" : "\(now) s")", times)
            }
            clearAfter("Clear Short Answers After", answerSeconds, #selector(setAnswerSeconds(_:)))
            clearAfter("Clear Longer Answers After", answerLongSeconds, #selector(setAnswerLongSeconds(_:)))
        }

        let keys = NSMenu()
        add("Show / Hide: \(shortcut(1).label)  — Change…", #selector(changeShortcut(_:)), tag: 1, to: keys)
        add("Auto-Send On / Off: \(shortcut(2).label)  — Change…", #selector(changeShortcut(_:)), tag: 2, to: keys)
        add("Opacity 0% / Back: \(shortcut(3).label)  — Change…", #selector(changeShortcut(_:)), tag: 3, to: keys)
        add("Answer Box: \(shortcut(4).label)  — Change…", #selector(changeShortcut(_:)), tag: 4, to: keys)
        add("Clear the Answer: \(shortcut(5).label)  — Change…", #selector(changeShortcut(_:)), tag: 5, to: keys)
        keys.addItem(.separator())
        add("Reset to ⌥A, ⌥T, ⌥Z, ⌥B and ⌥X", #selector(resetShortcuts), to: keys)
        submenu("Shortcuts", keys)

        m.addItem(.separator())
        add("Check for Updates…", #selector(checkForUpdates), to: m)
        add("Restart Glass Chat", #selector(restart), to: m)
        add("Quit Glass Chat", #selector(NSApplication.terminate(_:)), to: m).target = NSApp
    }

    // Updates come from the glass-chat folder it was installed from (install.sh writes its path into Info.plist).
    @objc func checkForUpdates() {
        let src = Bundle.main.object(forInfoDictionaryKey: "GlassChatSource") as? String ?? NSHomeDirectory() + "/glass-chat"
        guard FileManager.default.fileExists(atPath: src + "/.git") else {
            return warn("Glass Chat can't update itself", "It wasn't installed with git clone. Install it again with the command from github.com/karaldene-dotcom/glass-chat, then updates work from this menu.")
        }
        updateStep("Checking for updates…", nil)
        sh("git fetch -q && git rev-list --count 'HEAD..@{u}'", in: src) { [self] status, out in
            updateWindow.orderOut(nil)
            guard status == 0, let n = Int(out.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                return warn("Couldn't check for updates", "Check your internet connection and try again.")
            }
            guard n > 0 else { return warn("Glass Chat is up to date.") }
            let a = NSAlert()
            a.messageText = "A new version of Glass Chat is available"
            a.informativeText = "Update now? It takes about \(Int(buildSeconds + 5)) seconds. Glass Chat closes and opens again by itself. Your settings and ChatGPT sign-in are kept."
            a.addButton(withTitle: "Update")
            a.addButton(withTitle: "Later")
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertFirstButtonReturn else { return }
            let failed = { [self] in
                updateTimer?.invalidate(); updateWindow.orderOut(nil)
                UserDefaults.standard.removeObject(forKey: "buildStarted")
                warn("The update didn't work", "Glass Chat wasn't changed. Details are in \(src)/update.log")
            }
            updateStep("Downloading…", 0.05)
            sh("git pull --ff-only > update.log 2>&1", in: src) { [self] status, _ in
                guard status == 0 else { return failed() }
                // Building is most of the wait; the bar fills over the time the last build took on this Mac.
                let start = Date()
                UserDefaults.standard.set(start.timeIntervalSince1970, forKey: "buildStarted")
                updateStep("Building the new version…", 0.15)
                updateTimer = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { [self] _ in
                    updateBar.doubleValue = 0.15 + 0.8 * min(1, Date().timeIntervalSince(start) / buildSeconds)
                }
                // install.sh quits this copy and opens the new one; if we're still here afterwards, something failed and the old version stays.
                sh("GLASSCHAT_UPDATE=1 ./install.sh >> update.log 2>&1", in: src) { [self] status, _ in
                    if status != 0 { return failed() }
                    updateStep("Restarting…", 1)
                    restart() // install.sh normally quits this copy itself; if it didn't, the new version is installed anyway
                }
            }
        }
    }

    // How long an update's build took last time on this Mac (the new copy measures it when it starts).
    var buildSeconds: Double { max(3, UserDefaults.standard.object(forKey: "buildSeconds") as? Double ?? 20) }

    // Small window showing what an update is doing. progress nil = bar that just moves (we can't tell how long).
    lazy var updateText = NSTextField(labelWithString: "")
    lazy var updateBar: NSProgressIndicator = {
        let b = NSProgressIndicator(frame: NSRect(x: 20, y: 18, width: 260, height: 16))
        b.minValue = 0; b.maxValue = 1
        return b
    }()
    lazy var updateWindow: NSPanel = {
        let w = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 80), styleMask: [.titled, .utilityWindow, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        w.title = "Glass Chat Update"
        w.level = .floating
        w.hidesOnDeactivate = false
        w.canHide = false
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        updateText.frame = NSRect(x: 20, y: 44, width: 260, height: 18)
        w.contentView?.addSubview(updateText)
        w.contentView?.addSubview(updateBar)
        w.center()
        return w
    }()
    var updateTimer: Timer?

    func updateStep(_ text: String, _ progress: Double?) {
        updateText.stringValue = text
        updateBar.isIndeterminate = progress == nil
        if let progress { updateBar.stopAnimation(nil); updateBar.doubleValue = progress } else { updateBar.startAnimation(nil) }
        updateWindow.orderFrontRegardless()
    }

    // Started by an update: say it worked, and remember how long it took for the next one's bar.
    func finishUpdate() {
        let d = UserDefaults.standard
        guard let started = d.object(forKey: "buildStarted") as? Double else { return }
        d.removeObject(forKey: "buildStarted")
        let took = Date().timeIntervalSince1970 - started
        guard took < 600 else { return } // an old leftover, not this update
        d.set(took, forKey: "buildSeconds")
        updateStep("Updated ✓", 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in updateWindow.orderOut(nil) }
    }

    // Run a shell command in a folder without blocking the app; hand back its exit status and output.
    func sh(_ cmd: String, in dir: String, then: @escaping (Int32, String) -> Void) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", cmd]
        p.currentDirectoryURL = URL(fileURLWithPath: dir)
        p.environment = ProcessInfo.processInfo.environment.merging(["GIT_TERMINAL_PROMPT": "0"]) { $1 } // never wait for a password
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { p in
            let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            DispatchQueue.main.async { then(p.terminationStatus, text) }
        }
        do { try p.run() } catch { then(1, "") }
    }

    // Quit, and have a tiny shell reopen the app a second later (after this copy is gone, so macOS starts a fresh one).
    @objc func restart() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    @objc func menuShowHide() { if panel.isVisible { hide() } else { show() } }

    @objc func newChat() {
        freshChat()
        show()
    }

    weak var opacityLabel: NSTextField?
    func updateOpacityLabel() { opacityLabel?.stringValue = "Opacity: \(Int((panel.alphaValue * 100).rounded()))%" }

    @objc func opacitySlid(_ sender: NSSlider) {
        applyOpacity(CGFloat(sender.doubleValue))
        updateOpacityLabel()
    }

    func applyOpacity(_ a: CGFloat) {
        panel.alphaValue = min(1.0, max(0.0, a))
        panel.ignoresMouseEvents = panel.alphaValue == 0 // an invisible window shouldn't block clicks on what's underneath
        UserDefaults.standard.set(Double(panel.alphaValue), forKey: "opacity")
    }

    // Ask for a new key combination. Our own shortcuts are switched off while asking, so pressing the current ones records them.
    @objc func changeShortcut(_ sender: NSMenuItem) {
        let id = UInt32(sender.tag)
        hotKeys.values.forEach { UnregisterEventHotKey($0) }
        hotKeys = [:]
        let alert = NSAlert()
        alert.messageText = ["", "New shortcut to show / hide Glass Chat", "New shortcut to turn auto-send on / off", "New shortcut to switch opacity to 0% and back", "New shortcut to open / close the Answer Box", "New shortcut to clear the answer"][Int(id)]
        alert.informativeText = "Press the keys now: one key on its own (like F5) or a combination (like ⌥A). Esc cancels."
        alert.addButton(withTitle: "Cancel")
        var picked: Shortcut?
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == UInt16(kVK_Escape) { NSApp.stopModal(); return nil }
            let f = e.modifierFlags.intersection([.command, .option, .control, .shift])
            guard let name = App.keyNames[Int(e.keyCode)] ?? e.charactersIgnoringModifiers.map({ $0.uppercased() }),
                  !name.isEmpty else { NSSound.beep(); return nil }
            var mods = 0, label = ""
            if f.contains(.control) { mods |= controlKey; label += "⌃" }
            if f.contains(.option) { mods |= optionKey; label += "⌥" }
            if f.contains(.shift) { mods |= shiftKey; label += "⇧" }
            if f.contains(.command) { mods |= cmdKey; label += "⌘" }
            picked = Shortcut(code: UInt32(e.keyCode), mods: UInt32(mods), label: label + name)
            NSApp.stopModal()
            return nil
        }
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        if let monitor { NSEvent.removeMonitor(monitor) }

        // A typing key on its own (a letter, Space...) would stop that key from typing anywhere else, so ask first.
        if let p = picked, p.mods == 0, !App.safeAlone.contains(Int(p.code)) {
            let a = NSAlert()
            a.messageText = "Use \(p.label) on its own?"
            a.informativeText = "While Glass Chat is running, pressing \(p.label) in any app will do this Glass Chat action instead of typing it. Keys like F5 or F6 don't have this problem."
            a.addButton(withTitle: "Use \(p.label)")
            a.addButton(withTitle: "Cancel")
            if a.runModal() != .alertFirstButtonReturn { picked = nil }
        }

        if let p = picked {
            let previous = shortcut(id)
            if [UInt32(1), 2, 3, 4, 5].filter({ $0 != id }).map(shortcut).contains(where: { $0.code == p.code && $0.mods == p.mods }) {
                warn("\(p.label) is already Glass Chat's other shortcut.")
            } else {
                save(p, for: id)
                if !register(id) { // taken by another app: keep the old one
                    save(previous == defaultShortcuts[id]! ? nil : previous, for: id)
                    warn("\(p.label) is already used by another app. Kept \(previous.label).")
                }
            }
        }
        register(1); register(2); register(3); register(4); updateClearKey()
    }

    // Names for keys whose characters aren't printable, so the menu can show them.
    static let keyNames: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
        kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_Help: "Help",
        kVK_ForwardDelete: "⌦", kVK_Delete: "⌫", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    ]
    // Keys that don't type anything, so they're fine as a shortcut on their own.
    static let safeAlone: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
        kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_Help]

    @objc func resetShortcuts() {
        save(nil, for: 1); save(nil, for: 2); save(nil, for: 3); save(nil, for: 4); save(nil, for: 5)
        if !register(1) { warn("⌥A is already used by another app (probably ChatGPT).") }
        register(2); register(3); register(4); updateClearKey()
    }

    func warn(_ text: String, _ info: String = "") {
        let a = NSAlert()
        a.messageText = text
        a.informativeText = info
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    func show() {
        if chatIsStale { freshChat() }
        touch()
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Only restore when coming back from hidden; if it's already visible, it's where the user left it.
        let restore = panel.isVisible ? nil : savedFrame
        if let f = restore { panel.setFrame(f, display: false) }
        panel.makeKeyAndOrderFront(nil)
        scrollToBottom()
        if let f = restore { panel.setFrame(f, display: true) } // re-apply in case showing moved it
        panel.makeFirstResponder(web)
    }

    @objc func toggle() {
        if panel.isVisible && panel.isKeyWindow { hide() } else { show() }
    }

    // Option+A / ⌘W hide and keep the chat.
    func hide() {
        touch()
        savedFrame = panel.frame
        panel.orderOut(nil)
        NSApp.hide(nil) // hands focus back to the previous app
    }

    // The red close button ends the chat: hide, and start a fresh one for next time.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        freshChat()
        hide()
        return false
    }

    // Opacity shortcut: to 0% (invisible, clicks pass through), and on the next press back to what it was.
    @objc func toggleInvisible() {
        if panel.alphaValue > 0 {
            UserDefaults.standard.set(Double(panel.alphaValue), forKey: "opacityBeforeZero")
            applyOpacity(0)
        } else {
            applyOpacity(UserDefaults.standard.object(forKey: "opacityBeforeZero") as? CGFloat ?? 0.2)
        }
        updateOpacityLabel()
    }

    // tag -1 = more see-through, +1 = more solid
    @objc func fade(_ sender: NSMenuItem) { applyOpacity(panel.alphaValue + CGFloat(sender.tag) * 0.05) }

    @objc func reload() { web.reload() }

    // ChatGPT's message box: never an editor inside an answer (ChatGPT's "Writing" blocks have their own ProseMirror box).
    static let findBox = """
        [...document.querySelectorAll('#prompt-textarea, .ProseMirror[contenteditable=true], textarea[name=prompt]')]
          .find(e => e.getBoundingClientRect().width > 0 && !e.closest('[data-testid="chatgpt-writing-block"], [data-oai-writing-block-surface], [data-chatgpt-assistant-response], [data-message-role="assistant"], [data-message-author-role="assistant"]'))
        """

    // Start a fresh chat. ChatGPT puts unsent text from earlier back into the new chat's box, so empty it once the page is up.
    var clearDraft = false
    var lastPath = ""
    func freshChat() {
        clearDraft = true
        web.load(URLRequest(url: home))
    }
    // A new page replaces the script that was waiting for an answer, so nothing will report it: don't stay blue.
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) {
        log("page loaded" + (answering ? " while answering: dot reset" : ""))
        if answering { answering = false; updateDot() }
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        guard clearDraft else { return }
        clearDraft = false
        clearBox()
    }
    func clearBox() {
        web.evaluateJavaScript("""
        (() => { window.__glassTyped = false; let n = 0;
          const t = setInterval(() => {
            const box = \(App.findBox);
            const text = box && (box.tagName === 'TEXTAREA' ? box.value : box.innerText).trim();
            if (window.__glassTyped || ++n > 25) clearInterval(t); // auto-send typed something, or 5 s passed
            else if (text) {
              box.focus();
              if (box.tagName === 'TEXTAREA') box.select();
              else { const r = document.createRange(); r.selectNodeContents(box); const s = getSelection(); s.removeAllRanges(); s.addRange(r); }
              // Like the user deleting it, so ChatGPT forgets the draft too; a plain textarea can be emptied directly if that's refused.
              if (!document.execCommand('delete') && box.tagName === 'TEXTAREA') {
                Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(box, '');
                box.dispatchEvent(new Event('input', {bubbles: true}));
              }
              clearInterval(t);
            }
          }, 200); })()
        """)
    }

    // Faint dot in the screen's bottom-right corner, always shown: green = auto-paste ready, blue = answering, gray = auto-paste off. Clicks pass through it.
    // shortcut: placed once on the main screen at launch; doesn't follow display changes until relaunch.
    lazy var dot: NSWindow = {
        let size: CGFloat = 6
        let screen = (NSScreen.screens.first ?? NSScreen.main!).frame
        let w = NSWindow(contentRect: NSRect(x: screen.maxX - size - 4, y: screen.minY + 4, width: size, height: size),
                         styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.canHide = false // stays on screen when Glass Chat hides itself (Option+A, Hide)
        w.level = .statusBar
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let v = NSView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        v.wantsLayer = true
        v.layer?.cornerRadius = size / 2
        v.layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.6).cgColor
        w.contentView = v
        return w
    }()

    var answering = false // blue dot from sending a copy until its answer is on the clipboard

    func updateDot() {
        let color: NSColor = !autoPaste ? .systemGray : answering ? .systemBlue : .systemGreen
        dot.contentView?.layer?.backgroundColor = color.withAlphaComponent(0.6).cgColor
        dot.orderFrontRegardless()
    }

    @objc func toggleAutoPaste() {
        autoPaste.toggle()
        updateDot()
        UserDefaults.standard.set(autoPaste, forKey: "autoPaste")
        lastCopy = NSPasteboard.general.changeCount // don't send what was copied while it was off
        NSSound(named: autoPaste ? "Tink" : "Bottle")?.play() // audible, since the window may be hidden
        panel.title = autoPaste ? "ChatGPT" : "ChatGPT (auto-paste off)"
    }

    // Copy anywhere -> text lands in ChatGPT's message box and is sent.
    func checkClipboard() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastCopy else { return }
        lastCopy = pb.changeCount
        guard autoPaste else { return }
        // Skip copies made inside Glass Chat, and anything password managers mark as secret.
        let secret: Set<String> = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"]
        if NSApp.isActive || (answerBox && answerPanel.isKeyWindow) || (pb.types ?? []).contains(where: { secret.contains($0.rawValue) }) { return }
        // macOS 15.4+ asks before an app reads the clipboard, on every copy, unless Glass Chat is set to Allow. Explain once per launch.
        if #available(macOS 15.4, *), [.ask, .alwaysDeny].contains(pb.accessBehavior), !pasteHintShown {
            pasteHintShown = true
            let a = NSAlert()
            a.messageText = "Let Glass Chat read what you copy"
            a.informativeText = "Auto-send needs to read your copied text. macOS asks every time unless you allow it once in System Settings → Privacy & Security → Paste from Other Apps: set Glass Chat to Allow."
            a.addButton(withTitle: "Open Settings")
            a.addButton(withTitle: "Not Now")
            NSApp.activate(ignoringOtherApps: true)
            if a.runModal() == .alertFirstButtonReturn,
               let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") { NSWorkspace.shared.open(u) }
        }
        guard let text = pb.string(forType: .string), !text.isEmpty,
              let data = try? JSONEncoder().encode(text), let literal = String(data: data, encoding: .utf8) else { return }
        // Signed in: a rich editor (ProseMirror, sometimes #prompt-textarea). Signed out/narrow: a plain <textarea>.
        let js = """
        (() => {
          // After "New chat" the page keeps a hidden 0x0 copy of the old box/button, so only use ones that are actually on the page.
          const shown = sel => [...document.querySelectorAll(sel)].find(e => e.getBoundingClientRect().width > 0);
          const box = \(App.findBox);
          window.__glassTyped = true; // tells the new-chat draft cleaner to leave the box alone
          const r = (() => { const el = box;
          if (!el) return 'no box';
          const isTA = el.tagName === 'TEXTAREA';
          const t = ((isTA ? el.value : el.innerText).trim() ? '\\n\\n' : '') + \(literal);
          el.focus();
          if (isTA) el.setSelectionRange(el.value.length, el.value.length);
          else { const r = document.createRange(); r.selectNodeContents(el); r.collapse(false);
                 const s = getSelection(); s.removeAllRanges(); s.addRange(r); }
          if (document.execCommand('insertText', false, t)) return 'typed';
          if (isTA) { Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(el, el.value + t);
                      el.dispatchEvent(new Event('input', {bubbles: true})); return 'set'; }
          const dt = new DataTransfer(); dt.setData('text/plain', t);
          el.dispatchEvent(new ClipboardEvent('paste', {clipboardData: dt, bubbles: true, cancelable: true}));
          return 'pasted'; })();
          if (r === 'no box') return r;
          // Then send. If ChatGPT is still answering (no Send button yet), keep trying for up to a minute.
          // One timer at a time, so later copies just join the same message instead of piling up senders.
          // Answers: li[data-message-role=assistant] (text in [data-assistant-markdown-root], marked data-message-complete when done);
          // older page versions: [data-chatgpt-assistant-response] (text in [data-response-body]) and [data-message-author-role].
          const answers = () => [...document.querySelectorAll('[data-message-role="assistant"], [data-chatgpt-assistant-response], [data-message-author-role="assistant"]')]
            .filter(e => e.getBoundingClientRect().width > 0); // skip the hidden old chat left behind by "New chat"
          // ChatGPT keeps only the last few turns on the page, so counting answers doesn't show a new one: compare message ids.
          const idOf = a => !a ? '' : (a.querySelector('[data-response-body]') || {getAttribute: () => null}).getAttribute('data-response-body')
            || a.getAttribute('data-chatgpt-search-message-ids') || a.id || a.getAttribute('data-message-id') || '';
          // Once a new answer exists, ChatGPT is done and the text held still for one tick: hand it to the app.
          // Done = the answer is marked complete, or no Stop button and the turn is complete, or (safety net) no Stop button and no change for 10 s.
          const watchAnswer = (before, beforeId) => {
            clearInterval(window.__glassWatch); let last = null, same = 0, t = 0;
            window.__glassWatch = setInterval(() => {
              const msgs = answers();
              const a = msgs[msgs.length - 1];
              const text = a ? (a.querySelector('[data-assistant-markdown-root], [data-response-body]') || a).innerText.trim() : '';
              same = text && text === last ? same + 1 : 0;
              const turns = document.querySelectorAll('[data-talvt-turn-state]');
              const lastTurn = turns[turns.length - 1];
              const stop = shown('[data-testid="stop-button"], button[aria-label^="Stop"]'); // hidden leftovers don't count
              const isNew = beforeId ? idOf(a) !== '' && idOf(a) !== beforeId : msgs.length > before;
              const state = `answers=${msgs.length}/${before} new=${isNew} len=${text.length} stop=${!!stop} turn=${lastTurn ? lastTurn.getAttribute('data-talvt-turn-state') : '-'}`;
              if (state !== window.__glassLast) { window.__glassLast = state; log('watch ' + state + ' same=' + same); }
              const done = (a && a.closest('[data-message-complete]'))
                || (!stop && (!lastTurn || lastTurn.getAttribute('data-talvt-turn-state') === 'complete'))
                || (!stop && same >= 20);
              if (done && isNew && same > 0) {
                log('answer done, length ' + text.length); clearInterval(window.__glassWatch); window.webkit.messageHandlers.glass.postMessage(text);
              }
              last = text;
              if (++t > 3600) { clearInterval(window.__glassWatch); window.webkit.messageHandlers.glass.postMessage(''); } // give up after 30 minutes
            }, 500);
          };
          const log = m => window.webkit.messageHandlers.glassLog.postMessage(m);
          log('typed: ' + r + ', box length ' + (box.tagName === 'TEXTAREA' ? box.value : box.innerText).trim().length);
          clearInterval(window.__glassSend); let n = 0, before = null, beforeId = '';
          window.__glassSend = setInterval(() => {
            // Sent once the box is empty. A click right after typing is sometimes ignored, so click again until it is.
            // (ChatGPT may also swap in a new box after sending, e.g. on a new chat's first message.)
            if (before !== null && (!box.isConnected || !(box.tagName === 'TEXTAREA' ? box.value : box.innerText).trim())) {
              log('sent (box ' + (box.isConnected ? 'empty' : 'replaced') + ') after ' + n + ' ticks'); clearInterval(window.__glassSend); watchAnswer(before, beforeId); return;
            }
            if (++n > 120) { log('gave up sending'); clearInterval(window.__glassSend); window.webkit.messageHandlers.glass.postMessage(''); return; } // couldn't send in a minute
            // The box's own form submit button works in every ChatGPT language; the labels are fallbacks for older page versions.
            const form = box && box.closest('form');
            const b = (form && [...form.querySelectorAll('button[type=submit]')].find(x => x.getBoundingClientRect().width > 0))
              || shown('[data-testid="send-button"], #composer-submit-button, button[aria-label^="Send"]');
            if (b && !b.disabled && !b.matches('[data-testid="stop-button"], [aria-label^="Stop"]')) { // never stop a running answer
              if (before === null) { const all = answers(); before = all.length; beforeId = idOf(all[all.length - 1]); }
              if (n < 4 || n % 10 === 0) log('click send (tick ' + n + ', answers ' + before + ')');
              b.click();
            }
          }, 500);
          return r + ' + sending'; })()
        """
        touch()
        answering = true
        updateDot()
        log("copy noticed, length \(text.count), page \(web.url?.path.prefix(3) ?? "?")")
        web.evaluateJavaScript(js) { [weak self] r, e in
            self?.log("script result: \(String(describing: r ?? e))")
            NSLog("GlassChat auto-paste: %@", String(describing: r ?? e))
            if (r as? String) == "no box" || e != nil { self?.answering = false; self?.updateDot() } // nothing was sent
        }
    }

    // Small log of auto-send steps (no copied or answer text) to find out where it gets stuck.
    func log(_ line: String) {
        let url = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/GlassChat.log")
        if let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int, size > 500_000 { try? FileManager.default.removeItem(at: url) }
        let entry = Data("\(Date()) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(entry); try? h.close() } else { try? entry.write(to: url) }
    }

    // ChatGPT finished answering an auto-sent copy: put the answer on the clipboard.
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        if m.name == "glassLog" { return log(m.body as? String ?? "") }
        log("app got answer, length \((m.body as? String)?.count ?? -1)")
        answering = false
        updateDot()
        // An empty message means the page gave up (couldn't send, or no answer in 30 minutes).
        guard let text = m.body as? String, !text.isEmpty else { return }
        showAnswer(text)
        guard autoPaste else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        lastCopy = pb.changeCount // our own copy: don't send it back to ChatGPT
        scrollToBottom()
    }

    // Bring the latest answer into view. In a small window the page's very bottom is only buttons and footer, so jump to where the answer starts.
    func scrollToBottom() {
        web.evaluateJavaScript("""
        (() => { const a = [...document.querySelectorAll('[data-chatgpt-assistant-response], [data-message-author-role="assistant"]')]
            .filter(e => e.getBoundingClientRect().width > 0).pop();
          if (!a) return 'nothing';
          a.style.scrollMarginTop = '56px'; // stay clear of the top bar
          a.scrollIntoView({block: 'start'}); return 'latest answer'; })()
        """)
    }

    // Below 460pt wide, shrink the page instead of letting it reflow, so everything scales with the window.
    func windowDidResize(_ n: Notification) {
        web.pageZoom = max(0.3, min(1, panel.contentLayoutRect.width / 460))
        windowDidMove(n)
    }

    func windowDidMove(_ n: Notification) {
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: "frame")
    }

    // Without this, upload buttons on the page do nothing.
    func webView(_ w: WKWebView, runOpenPanelWith p: WKOpenPanelParameters,
                 initiatedByFrame f: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let op = NSOpenPanel()
        op.allowsMultipleSelection = p.allowsMultipleSelection
        op.beginSheetModal(for: panel) { completionHandler($0 == .OK ? op.urls : nil) }
    }

    // Clicked links go to the default browser; script-opened windows (Google sign-in) stay here so they share the login.
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.navigationType == .linkActivated, let url = action.request.url {
            NSWorkspace.shared.open(url)
            return nil
        }
        let child = WKWebView(frame: NSRect(x: 0, y: 0, width: 500, height: 640), configuration: c)
        child.customUserAgent = w.customUserAgent
        child.uiDelegate = self
        let win = NSWindow(contentRect: child.frame, styleMask: [.titled, .closable, .resizable],
                           backing: .buffered, defer: false)
        win.contentView = child
        win.level = .floating
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        popups.append(win)
        return child
    }

    func webViewDidClose(_ w: WKWebView) {
        popups.removeAll { win in
            guard win.contentView === w else { return false }
            win.close()
            return true
        }
    }

    func buildMenu() {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let top = NSMenuItem(); let m = NSMenu(title: title)
            items.forEach(m.addItem); top.submenu = m; main.addItem(top)
        }
        func item(_ t: String, _ s: Selector, _ k: String, _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: k)
            i.keyEquivalentModifierMask = mods; i.tag = tag; return i
        }
        add("Glass Chat", [
            item("More See-Through", #selector(fade(_:)), "[", tag: -1),
            item("More Solid", #selector(fade(_:)), "]", tag: 1),
            item("Reload", #selector(reload), "r"),
            item("Hide", #selector(toggle), "w"),
            item("Quit Glass Chat", #selector(NSApplication.terminate(_:)), "q"),
        ])
        add("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory) // no Dock icon
app.run()
