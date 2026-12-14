// Find Without Dimming: Safari darkens the whole page while its own ⌘F is open, and has no setting for it.
// This gives ⌘F on web pages a small find box that only marks the matches. Runs in the page, next to Unlock Copying.
// The mouse pointer jumps to the current match. It also replaces a site's own ⌘F; pressing ⌘F again while typing in the box
// opens that one (or Safari's). Everything the page script can't reach (address bar, PDFs, frames) still gets Safari's.
import AppKit

let findJS = #"""
(() => {
window.__glassFind = true;
if (location.hostname === 'docs.google.com') return; // draws its text as a picture, only its own find can read it
if (window.__glassFindBox || !document.documentElement || !window.Highlight || !CSS.highlights || !document.adoptedStyleSheets) return;
window.__glassFindBox = 1;

// Style sheets built this way also work on sites whose security rules forbid added <style> tags.
const sheet = css => { const s = new CSSStyleSheet(); s.replaceSync(css); return s; };
document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet('::highlight(glass-find){background-color:#ffe45c;color:#000}::highlight(glass-find-now){background-color:#ff9632;color:#000}')];
const host = document.createElement('div');
const root = host.attachShadow({ mode: 'open' });
root.adoptedStyleSheets = [sheet(`
:host{all:initial!important;position:fixed!important;top:10px!important;right:14px!important;z-index:2147483647!important}
div{display:flex;align-items:center;gap:2px;padding:5px 6px 5px 10px;border-radius:10px;background:#fff;color:#1d1d1f;border:1px solid #0003;box-shadow:0 2px 10px #0003;font:13px -apple-system,sans-serif}
input{all:unset;width:170px;font:inherit;cursor:text}
span{min-width:62px;text-align:right;color:#6e6e73;font-variant-numeric:tabular-nums;white-space:nowrap;margin-right:4px}
button{all:unset;width:26px;height:24px;border-radius:6px;text-align:center;cursor:default}
button:hover{background:#0001}
button:focus-visible{box-shadow:0 0 0 2px #0a84ff}
@media (prefers-color-scheme:dark){div{background:#2c2c2e;color:#f5f5f7;border-color:#fff3}span{color:#aeaeb2}button:hover{background:#fff2}}`)];
// Built piece by piece: sites like YouTube forbid setting innerHTML.
const make = (tag, attrs, text = '') => { const e = document.createElement(tag); for (const k in attrs) e.setAttribute(k, attrs[k]); e.textContent = text; return e; };
const input = make('input', { type: 'text', 'aria-label': 'Find on page', placeholder: 'Find on page', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false' });
const count = make('span', { role: 'status' });
const prevB = make('button', { 'aria-label': 'Previous match' }, '‹'), nextB = make('button', { 'aria-label': 'Next match' }, '›'), closeB = make('button', { 'aria-label': 'Close' }, '✕');
const bar = make('div', { role: 'search' });
bar.append(input, count, prevB, nextB, closeB);
root.append(bar);
let matches = [], now = -1, timer = 0, before = null, mouseAt = 0;

// Same length in and out, so positions still fit: lower case, and accents don't matter (like Safari's own find).
const fold = s => s.replace(/[^\x00-\x7f]/g, c => c.normalize('NFD')[0].toLowerCase()[0]).toLowerCase();

// Only the main part of the page counts: no site header, footer, menus or sidebars. An article's own header does count.
const aside = p => p.closest('nav,aside,[role=navigation],[role=banner],[role=contentinfo],[role=complementary]')
  || (p.closest('header,footer') && !p.closest('main,article,[role=main]'));
const seen = r => { const b = r.getBoundingClientRect(); return b.top >= 0 && b.bottom <= innerHeight; };

const search = () => {
  matches = []; now = -1;
  const q = fold(input.value.trim());
  if (q && document.body) {
    // All visible text in one string, so a match may run across bold or linked words, but not across paragraphs.
    const nodes = [], starts = [], blocks = new Map();
    const blockOf = el => {
      if (!el || el === document.body) return el;
      if (!blocks.has(el)) blocks.set(el, getComputedStyle(el).display.startsWith('inline') ? blockOf(el.parentElement) : el);
      return blocks.get(el);
    };
    const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    let text = '', block = null, n;
    while ((n = walk.nextNode())) {
      const p = n.parentElement;
      if (!p || /^(SCRIPT|STYLE|NOSCRIPT|TEXTAREA|TEMPLATE)$/.test(p.tagName)) continue;
      if (/\S/.test(n.data) && (aside(p) || !p.checkVisibility({ visibilityProperty: true, checkVisibilityCSS: true }))) continue;
      const b = blockOf(p);
      if (b !== block) { text += '\0'; block = b; }
      nodes.push(n); starts.push(text.length); text += fold(n.data);
    }
    const at = pos => { // the text node that holds this position
      let lo = 0, hi = starts.length - 1;
      while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (starts[mid] <= pos) lo = mid; else hi = mid - 1; }
      return [nodes[lo], pos - starts[lo]];
    };
    const re = new RegExp(q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/\s+/g, '\\s+'), 'g');
    let m;
    while (matches.length < 5000 && (m = re.exec(text))) { // shortcut: stops at 5000 matches, raise it if a page ever needs more
      const r = document.createRange(), [en, eo] = at(m.index + m[0].length - 1);
      r.setStart(...at(m.index)); r.setEnd(en, eo + 1);
      matches.push(r);
    }
  }
  CSS.highlights.set('glass-find', new Highlight(...matches));
  // Start with a match that is on screen already, then the next one further down, then the first on the page.
  let first = matches.findIndex(seen);
  if (first < 0) first = matches.findIndex(r => r.getBoundingClientRect().top >= 0);
  go(Math.max(0, first), 500); // the mouse waits until typing pauses
};

const go = (i, wait = 0) => {
  mouseAt = 0;
  CSS.highlights.delete('glass-find-now');
  count.textContent = !input.value.trim() ? '' : matches.length ? '' : 'Not found';
  if (!matches.length) return;
  now = (i + matches.length) % matches.length;
  const r = matches[now], mark = new Highlight(r);
  mark.priority = 1;
  CSS.highlights.set('glass-find-now', mark);
  count.textContent = (now + 1) + ' of ' + matches.length;
  // A match that is on screen never moves the page.
  if (!seen(r)) r.startContainer.parentElement.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
  if (!seen(r)) scrollBy({ top: r.getBoundingClientRect().top - innerHeight / 2, behavior: 'instant' }); // very tall paragraph
  mouseAt = Date.now() + wait;
};
// Glass Chat asks this after every run: is the box open, and should the mouse go somewhere?
window.__glassAsk = () => {
  if (!host.isConnected) return '';
  if (!mouseAt || Date.now() < mouseAt || !matches[now]) return 'open';
  mouseAt = 0;
  const b = matches[now].getClientRects()[0];
  if (!b || b.top < 0 || b.bottom > innerHeight || b.left < 0 || b.right > innerWidth) return 'open';
  return [b.left + b.width / 2, b.top + b.height / 2, innerWidth, innerHeight].join(',');
};

const open = () => {
  if (!host.isConnected) { before = document.activeElement; (document.querySelector('dialog:modal') || document.documentElement).append(host); if (input.value) search(); }
  input.focus(); input.select();
};
const close = () => {
  clearTimeout(timer);
  host.remove();
  CSS.highlights.delete('glass-find'); CSS.highlights.delete('glass-find-now');
  if (before && before.isConnected) before.focus({ preventScroll: true });
  if (matches[now]) { const s = getSelection(); s.removeAllRanges(); s.addRange(matches[now]); } // like Safari: the found text stays selected
  matches = []; now = -1; mouseAt = 0;
};
const step = d => { if (timer) { clearTimeout(timer); timer = 0; search(); } else go(now + d); };

input.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(() => { timer = 0; search(); }, 120); });
prevB.addEventListener('click', () => step(-1));
nextB.addEventListener('click', () => step(1));
closeB.addEventListener('click', close);

// Pop-ups that keep the focus to themselves must not notice that the box has it, or they take it back.
['focusin', 'focusout', 'focus', 'blur'].forEach(t => window.addEventListener(t, e => {
  if (e.target === host || e.relatedTarget === host) e.stopImmediatePropagation(); }, true));
// Typing in the box must not trigger the site's own one-key shortcuts.
['keydown', 'keypress', 'keyup'].forEach(t => window.addEventListener(t, e => {
  const cmd = e.metaKey && !e.ctrlKey && !e.altKey, key = (e.key || '').toLowerCase();
  const find = t === 'keydown' && cmd && key === 'f' && !e.shiftKey;
  if (e.target !== host) {
    if (find && window.__glassFind) { e.preventDefault(); e.stopImmediatePropagation(); open(); }
    return;
  }
  if (find) { close(); return; } // second ⌘F: let the site or Safari have it
  e.stopImmediatePropagation();
  if (t !== 'keydown' || e.isComposing) return;
  if (key === 'escape') { e.preventDefault(); close(); }
  else if (key === 'enter' && root.activeElement === input) { e.preventDefault(); step(e.shiftKey ? -1 : 1); }
  else if (cmd && key === 'g') { e.preventDefault(); step(e.shiftKey ? -1 : 1); }
}, true));
window.addEventListener('keydown', e => {
  if (e.defaultPrevented || !host.isConnected) return;
  if (e.key === 'Escape') close();
  else if (e.metaKey && !e.ctrlKey && !e.altKey && e.key.toLowerCase() === 'g') { e.preventDefault(); step(e.shiftKey ? -1 : 1); }
});
})();
"""#

// Where a point in the page is on the screen. The page fills the window's right and bottom edge; a sidebar (left) and the
// toolbar (top) take the rest. `zoom` is Safari's ⌘+ / ⌘- zoom, worked out from how much height is left for the toolbar.
func screenPoint(x: Double, y: Double, pageW: Double, pageH: Double, window r: CGRect) -> CGPoint? {
    func toolbar(_ zoom: Double) -> Double { r.height - pageH * zoom }
    let full = r.width / pageW // right when no sidebar is open
    let steps = [0.5, 0.75, 0.85, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3].filter { $0 <= full + 0.01 }
    let zoom = (-2...140).contains(toolbar(full)) ? full : steps.min { abs(toolbar($0) - 80) < abs(toolbar($1) - 80) } ?? full
    guard (-2...140).contains(toolbar(zoom)) else { return nil }
    return CGPoint(x: r.maxX - (pageW - x) * zoom, y: r.maxY - (pageH - y) * zoom)
}

let safariBounds = NSAppleScript(source: "tell application id \"com.apple.Safari\" to get bounds of front window")!

extension App {
    var findBox: Bool {
        get { UserDefaults.standard.bool(forKey: "findBox") } // off until switched on: it replaces Safari's ⌘F
        set { UserDefaults.standard.set(newValue, forKey: "findBox") }
    }

    @objc func toggleFindBox() { findBox.toggle(); safariScript = nil }

    // What the page answered: "" = box closed, "open", or "x,y,page width,page height" = put the mouse there.
    func findAnswer(_ answer: String) {
        guard !answer.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.safariTick() } // quicker than once a second while the box is open
        let n = answer.split(separator: ",").compactMap { Double($0) }
        guard n.count == 4, NSEvent.pressedMouseButtons == 0 else { return }
        let b = safariBounds.executeAndReturnError(nil)
        guard b.numberOfItems == 4 else { return }
        let e = (1...4).map { Double(b.atIndex($0)!.int32Value) }
        guard let p = screenPoint(x: n[0], y: n[1], pageW: n[2], pageH: n[3],
                                  window: CGRect(x: e[0], y: e[1], width: e[2] - e[0], height: e[3] - e[1])) else {
            log("find: can't place the mouse, window \(e), page \(n)"); return
        }
        CGWarpMouseCursorPosition(p)
        CGAssociateMouseAndMouseCursorPosition(1) // without this the mouse is stuck for a moment after the jump
    }
}
