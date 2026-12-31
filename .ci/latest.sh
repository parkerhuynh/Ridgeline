#!/bin/bash
# What came with 0.5.1: settings in the notch, the top right corner, moving menu bar icons, file windows, and the dock while Podium is focusing.
. .ci/setup.sh
keys() { osascript -e "tell application \"System Events\" to $1" 2>> "$log"; sleep "${2:-1}"; }
eval $(osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{print "w="$3" h="$4}')
at() { /tmp/click "$1" $(($2 - w / 2)) $(($3 - h)); } # measured from the top left
defaults write $id sky Night; defaults write $id snow Never; defaults write $id rain Never; pkill -x TextEdit; pkill -x Calculator
# three apps with menu bar icons, one of them pretending to be Rectangle
cat > /tmp/icon.swift <<'C'
import AppKit
let one = NSStatusBar.system.statusItem(withLength: 26); one.button?.title = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "R"
NSApplication.shared.setActivationPolicy(.accessory); NSApplication.shared.run()
C
swiftc /tmp/icon.swift -o /tmp/icon; for n in Red Green Blue; do cp /tmp/icon /tmp/$n; /tmp/$n ${n:0:1} & sleep 1; done
start --show movebar; sleep 6; stop movebar
start --show settings --page "Menu Bar"; shot latest-bar; stop latest-bar; pkill -x Red; pkill -x Green; pkill -x Blue
rm -rf /tmp/Fake.app; mkdir -p /tmp/Fake.app/Contents/MacOS; cp /tmp/icon /tmp/Fake.app/Contents/MacOS/Fake; echo '{"CFBundleIdentifier":"com.knollsoft.Rectangle","CFBundleName":"Rectangle","CFBundleExecutable":"Fake","LSUIElement":true}' | plutil -convert xml1 -o /tmp/Fake.app/Contents/Info.plist -
open /tmp/Fake.app; sleep 2; start; shot latest-rival; stop rival; pkill -x Fake
# the pointer opens nothing by itself, a click opens the notch, and leaving closes it
start; at left $((w / 2)) 12; sleep 1.5; at move $((w / 2)) 90; sleep 1; shot latest-open; at move $((w / 2)) 700; sleep 1.5; shot latest-left
at left $((w - 2)) 2; sleep 2; shot latest-corner; at left $((w - 2)) 2; sleep 1
switches=$(osascript -e 'tell application "System Events" to tell process "ControlCenter" to get position of (first menu bar item of menu bar 1 whose value of attribute "AXIdentifier" is "com.apple.menuextra.controlcenter")' 2>> "$log" | cut -d, -f1); echo "switches at ${switches:=$((w - 185))} of $w" >> "$log"
at left $((switches + 12)) 12; sleep 3; shot latest-controls; at left $((switches + 12)) 12; sleep 1; stop corner
cp /tmp/focus.json "$support/Podium/app/data/state.json"; start; shot latest-focus; stop focus; cp /tmp/plain.json "$support/Podium/app/data/state.json"
# file windows
rm -rf /tmp/files2; mkdir -p "/tmp/files2/Trips/Alps"; cp Resources/mountain.jpg /tmp/files2/Peak.jpg; cp "$out"/run-desktop.png /tmp/files2/Desk.png; echo hello > /tmp/files2/notes.txt; echo "a,b" > /tmp/files2/list.csv; ditto /System/Applications/Calculator.app /tmp/files2/Calc.app
start --show files /tmp/files2; shot latest-files; keys 'keystroke "2" using command down'; shot latest-list; keys 'keystroke "1" using command down'
keys 'keystroke "note"'; keys 'key code 36'; keys 'keystroke "renamed"'; shot latest-rename; keys 'key code 36' 2; echo "files after renaming: $(ls /tmp/files2 | tr '\n' ' ')" >> "$log"; [ -e /tmp/files2/renamed.txt ] || echo "a file WAS NOT renamed" >> "$log"
keys 'keystroke "d" using command down' 2; echo "after duplicating: $(ls /tmp/files2 | tr '\n' ' ')" >> "$log"; keys 'key code 51 using command down' 2; echo "after the Trash: $(ls /tmp/files2 | tr '\n' ' ')" >> "$log"; keys 'keystroke "z" using command down' 2; echo "after undoing: $(ls /tmp/files2 | tr '\n' ' ')" >> "$log"
keys 'keystroke "n" using {command down, shift down}' 2; keys 'keystroke "Fresh"'; keys 'key code 36' 2; echo "after a new folder: $(ls /tmp/files2 | tr '\n' ' ')" >> "$log"; [ -d /tmp/files2/Fresh ] || echo "a new folder WAS NOT made" >> "$log"
keys 'keystroke "peak"'; keys 'keystroke " "' 3; shot latest-look; keys 'keystroke " "'; keys 'key code 123 using {control down, option down}' 2; shot latest-half
open /tmp/files2/Trips; sleep 6; shot latest-finder; echo "Finder's own windows left: $(osascript -e 'tell application "Finder" to count Finder windows' 2>&1)" >> "$log"
open -R /tmp/files2/list.csv; sleep 5; shot latest-reveal; keys 'keystroke "w" using command down'; stop files
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i ridgeline | while read f; do head -c 9000 "$HOME/Library/Logs/DiagnosticReports/$f" >> "$out/crash.txt"; done
for f in "$out"/run-*.png; do sips -Z 1100 "$f" >/dev/null; done; true
