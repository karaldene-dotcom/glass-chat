// Unlock Copying: while Safari is in front, Glass Chat runs a tiny script in its current tab every second
// that removes copy blocks (no selecting, no ⌘C, no right-click, invisible layers over text, embedded frames).
import AppKit

// No double quotes or backslashes in here: it goes inside an AppleScript string.
// The page is set up once; inline rules and embedded frames are checked every time.
let unlockJS = """
(() => {
const css = '*,*::before,*::after{-webkit-user-select:text!important;user-select:text!important;-webkit-touch-callout:default!important}';
const clickable = 'a,button,input,textarea,select,label,video,audio,canvas,iframe,img,svg,[role=button],[onclick],[contenteditable]';
const unlock = w => {
  let d; try { d = w.document; if (!d || !d.documentElement) return; } catch (e) { return; } // frame from another site: not reachable
  if (!w.__copyUnlock) {
    w.__copyUnlock = 1;
    const s = d.createElement('style'); s.textContent = css; d.documentElement.append(s);
    ['copy','cut','paste','selectstart','contextmenu','dragstart','keydown'].forEach(t => w.addEventListener(t, e => {
      if (t !== 'keydown' || e.metaKey || e.ctrlKey) e.stopImmediatePropagation(); }, true));
    // An empty, non-clickable layer lying over text lets clicks fall through to the text below it.
    let last = null;
    w.addEventListener('mousemove', e => {
      if (e.buttons || e.target === last) return;
      last = e.target;
      const stack = d.elementsFromPoint(e.clientX, e.clientY), top = stack[0];
      if (!top || top === d.body || top === d.documentElement || top.closest(clickable) || top.innerText.trim() || w.getComputedStyle(top).cursor === 'pointer') return;
      if (stack.slice(1).some(el => !el.contains(top) && el.innerText && el.innerText.trim())) top.style.setProperty('pointer-events', 'none', 'important');
    }, true);
  }
  ['oncopy','oncut','onpaste','onselectstart','oncontextmenu','ondragstart'].forEach(p => {
    d[p] = null; if (d.body) d.body[p] = null;
    d.querySelectorAll('[' + p + ']').forEach(el => el.removeAttribute(p)); });
  for (let i = 0; i < w.frames.length; i++) unlock(w.frames[i]);
};
unlock(window);
})();
"""
let unlockScript: NSAppleScript = {
    assert(!unlockJS.contains("\"") && !unlockJS.contains("\\"))
    let s = NSAppleScript(source: "tell application id \"com.apple.Safari\" to do JavaScript \"\(unlockJS)\" in current tab of front window")!
    s.compileAndReturnError(nil)
    return s
}()
var unlockWarned = false // the setup message shows once per launch, not every second

extension App {
    var unlockCopy: Bool {
        get { UserDefaults.standard.object(forKey: "unlockCopy") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "unlockCopy") }
    }

    @objc func toggleUnlockCopy() { unlockCopy.toggle() }

    func unlockTick() {
        guard unlockCopy, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Safari" else { return }
        var err: NSDictionary?
        unlockScript.executeAndReturnError(&err)
        guard let err, !unlockWarned else { return }
        let number = err[NSAppleScript.errorNumber] as? Int ?? 0
        let message = err[NSAppleScript.errorMessage] as? String ?? ""
        // Other errors (no window open, Safari's own start page) are normal: just try again next second.
        if number == -1743 {
            unlockWarned = true
            warn("Glass Chat needs permission to control Safari to unlock copying.",
                 "Open System Settings → Privacy & Security → Automation, find Glass Chat and turn on Safari. Or turn off Unlock Copying in Safari in the Glass Chat menu.")
        } else if message.contains("Allow JavaScript") {
            unlockWarned = true
            warn("To unlock copying, turn on one Safari setting.",
                 "In Safari: Settings → Advanced → tick \"Show features for web developers\". Then in the Develop menu, tick \"Allow JavaScript from Apple Events\". Or turn off Unlock Copying in Safari in the Glass Chat menu.")
        }
    }
}
