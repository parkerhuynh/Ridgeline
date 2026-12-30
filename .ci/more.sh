#!/bin/bash
# The panels, the edges of the screen and the menu bar.
. .ci/setup.sh
defaults write $id sky Night; defaults write $id snow Never; defaults write $id rain Never
echo "Things to print" > /tmp/note.txt; open -e /tmp/note.txt; open -a Calculator; sleep 4
key() { osascript -e "tell application \"System Events\" to key code $1 using {control down, option down}" 2>> "$log"; sleep "${3:-2}"; shot "$2"; osascript -e 'tell application "System Events" to key code 53' 2>> "$log"; sleep 0.6; }
open -a TextEdit; start --show switcher; shot switcher; stop switcher; start lamps; mkdir -p ~/Desktop/Briefs ~/Desktop/Old; touch ~/Desktop/Briefs/new.txt
for words in "https://example.com/round?utm_source=x&id=4" "#FFE3B8" "Judge likes slower 1ACs"; do printf '%s' "$words" | pbcopy; sleep 1; done
key 13 board; key 35 controls 4; key 4 health 6; key 11 notices; key 9 clips
osascript -e 'tell application "System Events" to key code 9 using {control down, option down}' -e 'delay 1' -e 'tell application "System Events" to keystroke "2"' 2>> "$log"; sleep 1; shot pasted; sample $pid 1 -mayDie 2>/dev/null | sed -n '/Call graph/,/Thread_.*com.apple.NSEvent/p' | head -60 >> "$log"
osascript -e 'tell application "System Events" to key code 49 using {control down, option down}' -e 'delay 1' -e 'tell application "System Events" to keystroke "note"' 2>> "$log"; sleep 3; shot search; osascript -e 'tell application "System Events" to key code 53'
sleep 25; osascript -e 'tell application "Finder" to activate' -e 'tell application "System Events" to set visible of (every process whose name is not "Finder" and background only is false) to false' 2>> "$log"; sleep 1; shot folders
osascript -e 'tell application "System Events" to key down command' -e 'tell application "System Events" to key code 48' -e 'delay 0.8' 2>> "$log"; shot tab; osascript -e 'tell application "System Events" to key up command' 2>> "$log"; stop panels
for p in Fuji Matterhorn "Half Dome"; do defaults write $id peak "$p"; start; shot "peak-${p%% *}"; stop "$p"; done; defaults delete $id peak
for one in eagle goat Calendar charge low levels wheel star; do start --show $one; shot "show-$one"; stop "$one"; done
start fog; shot fog; python3 - "$support" <<'P'
import json,sys,datetime
p=sys.argv[1]+"/Podium/app/data/state.json"; s=json.load(open(p)); s["tasks"][0]["done"]=True; json.dump(s,open(p,"w"))
P
sleep 2; shot fog2; sleep 7; shot fog3; stop fog
defaults write $id tidy -bool true; start; shot tidy; defaults write $id tidyArranged -bool false; sleep 3; shot tidy2; stop tidy; defaults delete $id tidy
defaults write com.apple.dock tilesize -int 50; defaults write $id appleDockBefore -dict autohide -bool false; start; open -a TextEdit; sleep 2; /tmp/click move 0 -1; sleep 1; for x in -200 -150 -100 -50 0 50 100 150 200 250 300 340 364; do /tmp/click move $x -40; done; sleep 2; shot dockpeek; osascript -e "tell application id \"$id\" to quit" 2>> "$log"; sleep 3
start --show lock; shot lock; stop lock
for page in "Menu Bar" "Panels and Search" "Light and Power" "Lock Screen" Focus; do start --show settings --page "$page"; shot "settings-${page%% *}"; stop settings; done
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i ridgeline | while read f; do head -c 9000 "$HOME/Library/Logs/DiagnosticReports/$f" >> "$out/crash.txt"; done
for f in "$out"/run-*.png; do sips -Z 1100 "$f" >/dev/null; done; true
