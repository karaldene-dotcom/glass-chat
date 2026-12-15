# Glass Chat

**A see-through ChatGPT window for your Mac.** Press **Option+A** to show or hide it. Copy any text and it is sent to ChatGPT automatically, and ChatGPT's answer lands on your clipboard.

> **Mac only.** Glass Chat needs macOS 13 (Ventura) or newer. It does not work on Windows, Linux, iPhone or iPad.
>
> Glass Chat is an independent project. It is **not** made by or affiliated with OpenAI. It shows the normal chatgpt.com website in its own window.

## What it does

- **See-through window.** It starts at 20% opacity and floats above your other windows, on every desktop.
- **Option+A** shows and hides it from any app.
- **Auto-send copies.** Copy text anywhere (⌘C) and Glass Chat puts it in ChatGPT's message box and sends it, even while the window is hidden. **Option+T** turns this on and off. A tiny faint dot always sits in the bottom-right corner of your screen: **green** when ready, **blue** while ChatGPT is answering (paste once it's green again), **gray** when auto-send is off. You hear a "tink" when it turns on and a "bottle" sound when it turns off.
- **Answer to clipboard.** When ChatGPT finishes answering text you copied, the answer is put on your clipboard, ready to paste with ⌘V. (Plain text: list numbers and bullet points are left out.)
- **Scales with the window.** Make it small and everything inside shrinks to fit instead of getting cramped.
- **Remembers your spot.** Put it in a corner and it stays there, even after a restart.
- **Remembers your chat for 3 hours.** Come back within 3 hours and you're in the same chat. After 3 hours unused, you get a fresh one.
- **Light mode**, always.

> ⚠️ **About auto-send:** it is **on** when you first install. Everything you copy goes to ChatGPT right away, so don't copy anything private while it's on. Passwords copied from password managers that mark them as secret (1Password, Bitwarden, Apple Passwords and others) are skipped. Press **Option+T** to turn auto-send off.

## Install

You'll type a few commands into **Terminal**. Copy and paste them; you don't need to understand them.

1. Open **Terminal**: press ⌘+Space, type `Terminal`, press Return.
2. Paste this and press Return. (It also works if Glass Chat was installed or uninstalled before.)

   ```bash
   cd ~ && rm -rf ~/glass-chat && git clone https://github.com/karaldene-dotcom/glass-chat.git ~/glass-chat && cd ~/glass-chat && ./install.sh
   ```

3. **If a window pops up about "command line developer tools":** click **Install** and wait until it finishes (a few minutes). Then paste this and press Return:

   ```bash
   cd ~/glass-chat && ./install.sh
   ```

4. The installer asks whether Glass Chat should open when you log in. Press Return for yes, or type `n` for no. If macOS asks whether Terminal may control "System Events", click **OK**. That's how the login item gets added.
5. Glass Chat opens. **Sign in to ChatGPT** in the window once, and it stays signed in.

**Downloaded the ZIP instead?** Unzip it, then open Terminal and run `cd ~/Downloads/glass-chat-main && ./install.sh`. Adjust the folder if you unzipped it somewhere else.

The app is built on your own Mac and saved to the Applications folder in your home folder (`~/Applications/Glass Chat.app`). It has no Dock icon: use Option+A or the speech-bubble icon in the menu bar.

## Menu bar icon

Glass Chat puts a small speech-bubble icon in the menu bar (top right of your screen). Click it to:

- Show or hide Glass Chat
- Turn **Auto-Send Copies** on or off (a checkmark shows it's on)
- Start a **New Chat** (a really empty one: text left over in ChatGPT's message box from before is cleared, also when you use ChatGPT's own New chat button)
- Turn the **Answer Box** on or off (off at first): a small window that always shows ChatGPT's latest answer to something you copied. Option+B opens and closes it. It stays on screen when Glass Chat is hidden. Drag it anywhere to move it, resize it at the edges. In a very short box the text gets smaller, so one line always fits; scroll to read more. While it's open, the menu has a second slider for its own opacity, and **Clear Short Answers After** (up to 5 words, 5 seconds at first) and **Clear Longer Answers After** (30 seconds at first) set when an answer disappears. The answer stays on the clipboard. **Answer Box Colors** opens a color picker for the background or the text. **Save These Colors** there keeps them in a list, so you can switch between them; hold Option to remove one. Switch off **Show Background** there to see only the text; switch it on again to find and move the box.
- Turn **Unlock Copying in Safari** on or off (on by default). While Safari is in front, Glass Chat lets you select, copy and right-click on pages that block it, also under invisible layers over text and inside embedded frames from the same site. It needs one Safari setting, see [Troubleshooting](#troubleshooting).
- Turn **Find Box in Safari** on or off (off at first). Safari's own ⌘F darkens the whole page. This small box doesn't: it marks the matches, and the mouse pointer jumps to the current one. Enter goes to the next match, Shift+Enter back, Esc closes. It skips site headers, footers, menus and sidebars, and only scrolls when no match is on screen. It also replaces a site's own ⌘F box; press ⌘F a second time to get that one (or Safari's). Google Docs keeps its own. It needs the same Safari setting as Unlock Copying.
- Drag the **Opacity** slider, from 0% (invisible) to 100% (fully solid). The window changes as you drag. At 0% clicks go straight through the window.
- Change the **Shortcuts**: click one, then press the keys you want. That can be a combination like ⌥A, or **one key on its own** like F5. If you pick a typing key on its own (a letter, Space…) Glass Chat asks first, because that key would stop typing in other apps. If another app already uses the keys, Glass Chat tells you and keeps the old shortcut. **Reset to ⌥A, ⌥T, ⌥Z, ⌥B and ⌥X** puts the originals back.

  On a MacBook, the F keys control brightness, volume and so on by default. Hold **fn** while pressing one, or turn on System Settings → Keyboard → Keyboard Shortcuts → Function Keys → "Use F1, F2, etc. keys as standard function keys".
- **Check for Updates…** (see [Update](#update))
- **Restart** Glass Chat (quits and reopens it, if something seems stuck)
- **Quit** Glass Chat

## Shortcuts

These are the defaults; you can change the first five from the menu bar icon.

| Keys | What it does |
|---|---|
| **Option+A** | Show / hide Glass Chat (anywhere) |
| **Option+Z** | Opacity to 0% (invisible) and, on the next press, back to what it was (anywhere) |
| **Option+T** | Turn auto-send (and answer-to-clipboard) on / off (anywhere). The faint dot in the bottom-right corner shows it: green = ready, blue = ChatGPT is answering, gray = off. |
| **Option+B** | Open / close the Answer Box (anywhere) |
| **Option+X** | Clear the answer in the Answer Box right away (anywhere, only while an answer is showing) |
| **⌘[** / **⌘]** | More see-through / more solid (0% to 100%) |
| **⌘W** | Hide (keeps the chat) |
| Red close button | Ends the chat. Next time starts fresh. |
| **⌘R** | Reload |
| **⌘Q** | Quit |

The ⌘ shortcuts work while the Glass Chat window is selected.

## Signing in

- **Apple** and **email** sign-in work.
- **Google** sign-in usually works. If Google says *"This browser or app may not be secure"*, use email or Apple instead. Glass Chat can't get around that block.
- Tip: press ⌘] a few times to make the window solid while you sign in, then ⌘[ to fade it again.

## Troubleshooting

**"Option+A is taken."** The ChatGPT desktop app may already use Option+A for its own small window. Either pick a different shortcut from the Glass Chat menu bar icon → Shortcuts, or open the ChatGPT app → Settings and clear its launcher shortcut, then quit Glass Chat (menu bar icon → Quit) and open it again from your Applications folder.

**Copied text doesn't get sent.**
1. Make sure you have the latest version: `cd ~/glass-chat && git pull && ./install.sh`. Versions before December 8, 2026 only worked when ChatGPT was in English. Versions before December 9, 2026 kept the dot blue forever after ChatGPT changed its page.
2. Check auto-send is on: the faint dot in the bottom-right corner is green or blue, not gray of the screen, and the menu bar icon shows a checkmark next to **Auto-Send Copies**. Option+T switches it (listen for the "tink").
3. Copy from another app. Text copied inside Glass Chat itself is ignored on purpose.
4. **Most common cause on a new Mac:** macOS (15.4 and newer) asks before an app reads what you copy, and keeps asking on every copy. Open System Settings → Privacy & Security → **Paste from Other Apps** and set Glass Chat to **Allow**. Glass Chat shows a message with an **Open Settings** button when this is needed.
5. Restart Glass Chat: menu bar icon → **Restart Glass Chat**.

**Copying is still blocked in Safari, or ⌘F still darkens the page.** Unlock Copying and Find Box need, once: Safari → Settings → Advanced → tick **Show features for web developers**, then the **Develop** menu → tick **Allow JavaScript from Apple Events**. The first time, macOS asks if Glass Chat may control Safari: click **Allow** (or later in System Settings → Privacy & Security → Automation). It can't reach frames embedded from another site, and text that is really a picture is copied with macOS Live Text instead.

**I can't see the window.** At 20% it's faint, and at 0% it's invisible. Drag the Opacity slider in the menu bar icon up, or press Option+A and then ⌘] a few times.

## Update

Click the menu bar icon → **Check for Updates…**. If there's a new version, click **Update**: Glass Chat downloads it, builds it and opens again by itself, usually in under a minute. A small window with a loading bar shows each step, and says **Updated ✓** when it's done. Your settings and ChatGPT sign-in are kept. If the update fails, the old version keeps working, and the details are in `update.log` in the glass-chat folder.

Versions from before December 9, 2026 don't have that menu item yet. Update those once in Terminal:

```bash
cd ~/glass-chat && git pull && ./install.sh
```

## Uninstall

```bash
cd ~/glass-chat && ./uninstall.sh && cd ~
```

This removes the app, the login item, its settings, its saved ChatGPT sign-in and the `glass-chat` folder. You can install it again later with the Install command above.

## Privacy

Glass Chat talks only to chatgpt.com and the sign-in pages it uses, just like a browser would. It has no tracking, no analytics and no servers of its own. Your sign-in is stored on your Mac in Glass Chat's own browser storage, separate from Safari and Chrome. Unlock Copying and Find Box run a small script only in Safari's current tab and send nothing anywhere. The whole app is four files, [`main.swift`](main.swift), [`CopyUnlock.swift`](CopyUnlock.swift), [`FindBox.swift`](FindBox.swift) and [`AnswerBox.swift`](AnswerBox.swift), if you want to check.

## License

MIT. See [LICENSE](LICENSE).
