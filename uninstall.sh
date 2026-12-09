#!/bin/zsh
# Removes Glass Chat, its login item, its settings, its saved ChatGPT login and this glass-chat folder.
pkill -x GlassChat 2>/dev/null
rm -rf "$HOME/Applications/Glass Chat.app"
osascript -e 'tell application "System Events" to delete (every login item whose name is "Glass Chat")' >/dev/null 2>&1
defaults delete local.glasschat >/dev/null 2>&1
rm -rf "$HOME/Library/WebKit/local.glasschat" "$HOME/Library/Caches/local.glasschat" "$HOME/Library/HTTPStorages/local.glasschat"*(N)
# Delete this folder too: if it stays, the install command's "git clone" fails because the folder already exists.
dir="$(cd "$(dirname "$0")" && pwd)"
[[ -f "$dir/main.swift" && -f "$dir/install.sh" ]] && rm -rf "$dir"
echo "Glass Chat has been removed."
