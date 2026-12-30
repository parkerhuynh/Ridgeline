#!/bin/bash
# Downloaded disk images, and the new peaks.
. .ci/setup.sh
defaults write $id sky Day; defaults write $id snow Never; defaults write $id rain Never
# one image with an app macOS trusts, and one with an app it can't check
start; mkdir -p /tmp/bad; curl -sL "$(curl -s -H "Authorization: Bearer $GH_TOKEN" https://api.github.com/repos/rxhanson/Rectangle/releases/latest | grep -o "https[^\"]*\.dmg" | head -1)" -o /tmp/Good.dmg; ditto build/Ridgeline.app /tmp/bad/Unknown.app
hdiutil create -quiet -volname Bad -srcfolder /tmp/bad /tmp/Bad.dmg
file /tmp/Good.dmg >> "$log"; mv /tmp/Good.dmg ~/Downloads/; sleep 14; shot installed; ls -d /Applications/Rectangle.app >> "$log" 2>&1; mv /tmp/Bad.dmg ~/Downloads/; sleep 14; shot byhand
[ -e /Applications/Unknown.app ] && echo "installed an app IT SHOULD NOT TRUST" >> "$log"; echo "images still open: $(ls /Volumes)" >> "$log"; for v in /Volumes/Bad /Volumes/Rect*; do hdiutil detach -quiet "$v"; done; osascript -e 'tell application "Finder" to close windows'; osascript -e "tell application id \"$id\" to quit" 2>> "$log"; sleep 3; echo "clock face after quitting: $(defaults read com.apple.menuextra.clock IsAnalog 2>&1 | tail -1)" >> "$log"; kill $pid 2>/dev/null
sed -i '' 's/"weeklyGoal": 10/"weeklyGoal": 5/' "$support/Podium/app/data/state.json"
for p in Matterhorn "Half Dome"; do defaults write $id peak "$p"; start --show eagle; shot "peak-${p%% *}"; stop "$p"; done; defaults delete $id peak; start --show settings --page Sky; shot settings-Sky; stop settings
for f in "$out"/run-*.png; do sips -Z 1100 "$f" >/dev/null; done; true
