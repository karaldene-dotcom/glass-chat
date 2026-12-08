// Glass Chat: a see-through ChatGPT launcher. Our own window, so we control its opacity (no SIP changes).
import Cocoa
import WebKit
import Carbon.HIToolbox

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    // Let the window sit tucked into a corner or partly off screen; macOS would otherwise nudge it back on show.
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
}

final class App: NSObject, NSApplicationDelegate, WKUIDelegate, NSWindowDelegate, WKScriptMessageHandler {
    var panel: Panel!
    var web: WKWebView!
    var hotKey: EventHotKeyRef?
    var autoPasteKey: EventHotKeyRef?
    var autoPaste = UserDefaults.standard.object(forKey: "autoPaste") as? Bool ?? true
    var popups: [NSWindow] = []
    var savedFrame: NSRect?
    var urlWatch: NSKeyValueObservation?
    let home = URL(string: "https://chatgpt.com/")!
    let forgetAfter: TimeInterval = 3 * 3600 // a chat left alone this long is replaced by a fresh one

    func touch() { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUsed") }
    var chatIsStale: Bool { Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: "lastUsed") > forgetAfter }
    var lastCopy = NSPasteboard.general.changeCount

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        NSApp.appearance = NSAppearance(named: .aqua) // light mode for the window and the page

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default() // keeps you logged in between launches
        cfg.userContentController.add(self, name: "glass") // the page reports finished answers here
        web = WKWebView(frame: .zero, configuration: cfg)
        web.uiDelegate = self
        // Google sign-in refuses embedded browsers, so present as plain Safari.
        web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.6 Safari/605.1.15"
        // Reopen the chat you were in (unless it's stale); remember every chat you move to (ChatGPT changes the URL per chat).
        let last = UserDefaults.standard.string(forKey: "lastChat").flatMap(URL.init(string:))
        urlWatch = web.observe(\.url) { [weak self] w, _ in // set up before loading, so a fresh start is saved too
            guard let u = w.url, u.host == "chatgpt.com" else { return }
            UserDefaults.standard.set(u.absoluteString, forKey: "lastChat")
            self?.touch()
        }
        web.load(URLRequest(url: chatIsStale ? home : last ?? home))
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
        panel.alphaValue = UserDefaults.standard.object(forKey: "opacity") as? CGFloat ?? 0.2
        // Own save/restore: macOS's autosave pushes the window above the Dock on relaunch.
        if let f = UserDefaults.standard.string(forKey: "frame") { panel.setFrame(NSRectFromString(f), display: false) }
        else { panel.center() }
        panel.delegate = self
        windowDidResize(Notification(name: NSWindow.didResizeNotification))

        registerHotKey()
        updateDot()
        // macOS has no "clipboard changed" event, so check twice a second (cheap: just compares a counter).
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in (NSApp.delegate as? App)?.checkClipboard() }
        show()
    }

    // Option+A, same as ChatGPT's own launcher.
    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let app = NSApp.delegate as? App
            if id.id == 2 { app?.toggleAutoPaste() } else { app?.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
        // Option+T turns auto-paste (and answer-to-clipboard) on/off.
        RegisterEventHotKey(UInt32(kVK_ANSI_T), UInt32(optionKey),
                            EventHotKeyID(signature: 0x474C4153, id: 2),
                            GetApplicationEventTarget(), 0, &autoPasteKey)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_A), UInt32(optionKey),
                                         EventHotKeyID(signature: 0x474C4153, id: 1),
                                         GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr {
            let a = NSAlert()
            a.messageText = "Option+A is taken"
            a.informativeText = "Another app (probably ChatGPT) already uses Option+A. Turn off its launcher shortcut in ChatGPT > Settings, then reopen Glass Chat."
            a.runModal()
        }
    }

    func show() {
        if chatIsStale { web.load(URLRequest(url: home)) }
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
        web.load(URLRequest(url: home))
        hide()
        return false
    }

    // tag -1 = more see-through, +1 = more solid
    @objc func fade(_ sender: NSMenuItem) {
        let a = min(1.0, max(0.2, panel.alphaValue + CGFloat(sender.tag) * 0.05))
        panel.alphaValue = a
        UserDefaults.standard.set(Double(a), forKey: "opacity")
    }

    @objc func reload() { web.reload() }

    // Faint green dot in the screen's bottom-right corner while auto-paste is on. Clicks pass through it.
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
        guard autoPaste else { dot.orderOut(nil); return }
        dot.contentView?.layer?.backgroundColor = (answering ? NSColor.systemBlue : NSColor.systemGreen).withAlphaComponent(0.6).cgColor
        dot.orderFrontRegardless()
    }

    func toggleAutoPaste() {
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
        if NSApp.isActive || (pb.types ?? []).contains(where: { secret.contains($0.rawValue) }) { return }
        guard let text = pb.string(forType: .string), !text.isEmpty,
              let data = try? JSONEncoder().encode(text), let literal = String(data: data, encoding: .utf8) else { return }
        // Signed in: a rich editor (ProseMirror, sometimes #prompt-textarea). Signed out/narrow: a plain <textarea>.
        let js = """
        (() => {
          // After "New chat" the page keeps a hidden 0x0 copy of the old box/button, so only use ones that are actually on the page.
          const shown = sel => [...document.querySelectorAll(sel)].find(e => e.getBoundingClientRect().width > 0);
          const r = (() => { const el = shown('#prompt-textarea, .ProseMirror[contenteditable=true], textarea[name=prompt]');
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
          // Answers: [data-chatgpt-assistant-response] (text in [data-response-body]); older page versions: [data-message-author-role].
          const answers = () => [...document.querySelectorAll('[data-chatgpt-assistant-response], [data-message-author-role="assistant"]')]
            .filter(e => e.getBoundingClientRect().width > 0); // skip the hidden old chat left behind by "New chat"
          // Once a new answer exists, ChatGPT has stopped (no Stop button, turn marked complete) and the text held still for one tick: hand it to the app.
          const watchAnswer = (before) => {
            clearInterval(window.__glassWatch); let last = null, t = 0;
            window.__glassWatch = setInterval(() => {
              const turns = document.querySelectorAll('[data-talvt-turn-state]');
              const lastTurn = turns[turns.length - 1];
              const busy = document.querySelector('[data-testid="stop-button"], button[aria-label^="Stop"]')
                || (lastTurn && lastTurn.getAttribute('data-talvt-turn-state') !== 'complete');
              const msgs = answers();
              const a = msgs[msgs.length - 1];
              const text = a ? (a.querySelector('[data-response-body]') || a).innerText.trim() : '';
              if (!busy && msgs.length > before && text && text === last) {
                clearInterval(window.__glassWatch); window.webkit.messageHandlers.glass.postMessage(text);
              }
              last = text;
              if (++t > 3600) { clearInterval(window.__glassWatch); window.webkit.messageHandlers.glass.postMessage(''); } // give up after 30 minutes
            }, 500);
          };
          clearInterval(window.__glassSend); let n = 0;
          window.__glassSend = setInterval(() => {
            const b = shown('[data-testid="send-button"], #composer-submit-button, button[aria-label^="Send"]');
            if (b && !b.disabled) {
              const before = answers().length;
              b.click(); clearInterval(window.__glassSend); watchAnswer(before);
            }
            else if (++n > 120) { clearInterval(window.__glassSend); window.webkit.messageHandlers.glass.postMessage(''); } // couldn't send
          }, 500);
          return r + ' + sending'; })()
        """
        touch()
        answering = true
        updateDot()
        web.evaluateJavaScript(js) { [weak self] r, e in
            NSLog("GlassChat auto-paste: %@", String(describing: r ?? e))
            if (r as? String) == "no box" || e != nil { self?.answering = false; self?.updateDot() } // nothing was sent
        }
    }

    // ChatGPT finished answering an auto-sent copy: put the answer on the clipboard.
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        answering = false
        updateDot()
        // An empty message means the page gave up (couldn't send, or no answer in 30 minutes).
        guard autoPaste, let text = m.body as? String, !text.isEmpty else { return }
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
