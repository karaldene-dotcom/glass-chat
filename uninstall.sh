#!/bin/zsh
# Removes Glass Chat, its login item, its settings and its saved ChatGPT login.
pkill -x GlassChat 2>/dev/null
rm -rf "$HOME/Applications/Glass Chat.app"
osascript -e 'tell application "System Events" to delete (every login item whose name is "Glass Chat")' >/dev/null 2>&1
defaults delete local.glasschat >/dev/null 2>&1
rm -rf "$HOME/Library/WebKit/local.glasschat" "$HOME/Library/Caches/local.glasschat" "$HOME/Library/HTTPStorages/local.glasschat"*
echo "Glass Chat has been removed."
