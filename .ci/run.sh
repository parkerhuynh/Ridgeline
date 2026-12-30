#!/bin/bash
# Runs the built app on GitHub's Mac with made-up data and takes pictures.
. .ci/setup.sh
shot before
picture() { osascript -e 'tell application "System Events" to get picture of current desktop' 2>&1; }
echo "picture before: $(picture)" >> "$log"
defaults write $id sky Day; defaults write $id snow Always
start; shot desktop; sleep 2; shot later
osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("com.spotify.client.PlaybackStateChanged", $(), $({"Player State":"Playing","Name":"Test Song","Artist":"Test Artist","Duration":200000,"Playback Position":84}), true)' 2>> "$log"
sleep 2; shot media
cp /tmp/focus.json "$support/Podium/app/data/state.json"; sleep 5; shot focus; stop main
defaults write $id sky Night; defaults write $id snow Never
start --show lock; shot lock; osascript -e 'tell application "System Events" to keystroke "x"' 2>> "$log"; sleep 3; shot unlocked; stop lock
for page in Ridge Dock "Menu Bar" Windows "Panels and Search" "Light and Power" "Lock Screen" Focus; do start --show settings --page "$page"; shot "settings-${page%% *}"; stop settings; done
defaults write $id rain "Always, with lightning"; defaults write $id sky Day; cp /tmp/plain.json "$support/Podium/app/data/state.json"
start; shot rain; sleep 0.4; shot rain2; stop rain; defaults write $id rain Never; defaults write $id sky Night
# a made-up newer version, to see the updater swap itself in
cp /tmp/plain.json "$support/Podium/app/data/state.json"
printf '{"rate_limits":{"five_hour":{"used_percentage":38,"resets_at":%s},"seven_day":{"used_percentage":61,"resets_at":%s}}}' $(($(date +%s) + 7200)) $(($(date +%s) + 200000)) > /tmp/limits.json; mkdir -p "$support/Ridgeline"; cp /tmp/limits.json "$support/Ridgeline/claude.json"
for panel in Now Notes Apps Files Timer Day; do start --show $panel; [ $panel = Notes ] && osascript -e 'tell application "System Events" to keystroke "Print two copies"' 2>> "$log" && sleep 1; shot "notch-$panel"; stop "notch $panel"; done
grep -o "Print two copies" "$support/Ridgeline/notes.json" >> "$log" || echo "the note WAS NOT SAVED" >> "$log"
start --show clean; osascript -e 'tell application "System Events" to keystroke "asdf"' 2>> "$log"; shot clean; stop clean
start --show settings --page Notch; shot settings-Notch; stop settings; start --show settings --page Voice; shot settings-Voice; stop settings; start --show settings --page Tools; shot settings-Tools; stop settings
# a file of each kind, turned into others
mkdir -p /tmp/files; f=/tmp/files; cp Resources/mountain.jpg $f/photo.jpg; say -o $f/voice.aiff "Hello from Ridgeline"; printf 'name,score\nSam,2\n"Lee, Jo",3\n' > $f/scores.csv; echo "<h1>Round one</h1><p>Some <b>words</b>.</p>" | textutil -stdin -format html -convert docx -output $f/notes.docx
screencapture -x -V 2 $f/clip.mov 2>> "$log"
turn() { "$app" --test --show convert "$1" "$2" >> "$log" 2>&1 & pid=$!; sleep ${3:-6}; kill $pid; wait $pid 2>/dev/null; }
for t in webp heic pdf; do turn $t $f/photo.jpg; done; for t in mp3 m4a ogg; do turn $t $f/voice.aiff; done; for t in gif webm mp4; do turn $t $f/clip.mov 9; done; turn pdf $f/notes.docx; turn txt $f/notes.docx; turn json $f/scores.csv; turn zip $f/scores.csv; turn docx $f/notes.pdf; turn png $f/notes.pdf
file $f/* >> "$log"
start; osascript -e 'tell application "System Events" to key code 46 using {control down, option down}' 2>> "$log"; sleep 2; shot muted; stop muted
# one image with an app macOS trusts, and one with an app it can't check
start; mkdir -p /tmp/bad; curl -sL "$(curl -s https://api.github.com/repos/rxhanson/Rectangle/releases/latest | grep -o "https[^\"]*\.dmg" | head -1)" -o /tmp/Good.dmg; ditto build/Ridgeline.app /tmp/bad/Unknown.app
hdiutil create -quiet -volname Bad -srcfolder /tmp/bad /tmp/Bad.dmg
mv /tmp/Good.dmg ~/Downloads/; sleep 14; shot installed; ls -d /Applications/Rectangle.app >> "$log" 2>&1; mv /tmp/Bad.dmg ~/Downloads/; sleep 14; shot byhand
[ -e /Applications/Unknown.app ] && echo "installed an app IT SHOULD NOT TRUST" >> "$log"; echo "images still open: $(ls /Volumes)" >> "$log"; for v in /Volumes/Bad /Volumes/Rect*; do hdiutil detach -quiet "$v"; done; osascript -e 'tell application "Finder" to close windows'; stop installer
rm -rf /tmp/new /tmp/old; mkdir /tmp/new /tmp/old; ditto build/Ridgeline.app /tmp/new/Ridgeline.app; ditto build/Ridgeline.app /tmp/old/Ridgeline.app
plutil -replace CFBundleShortVersionString -string 9.9.9 /tmp/new/Ridgeline.app/Contents/Info.plist; codesign --force --sign - /tmp/new/Ridgeline.app
ditto -c -k --keepParent /tmp/new/Ridgeline.app /tmp/new/Ridgeline.zip
feed() { echo "{\"tag_name\":\"v9.9.9\",\"assets\":[{\"name\":\"Ridgeline.zip\",\"url\":\"file:///tmp/new/Ridgeline.zip\",\"digest\":\"sha256:$1\"}]}" > /tmp/feed.json; }
update() { /tmp/old/Ridgeline.app/Contents/MacOS/Ridgeline --test --updates file:///tmp/feed.json --show settings --page Updates >> "$log" 2>&1 & pid=$!; sleep 9; shot "$1"; osascript -e "tell application id \"$id\" to quit" 2>> "$log"; sleep 3; kill $pid 2>/dev/null; echo "$1: now $(plutil -extract CFBundleShortVersionString raw /tmp/old/Ridgeline.app/Contents/Info.plist)" >> "$log"; }
feed 0000; update update-damaged
feed $(shasum -a 256 /tmp/new/Ridgeline.zip | cut -d' ' -f1); update update-good
start --show launcher; osascript -e 'tell application "System Events" to keystroke "cal"' 2>> "$log"; sleep 1; shot launcher; stop launcher
cp /tmp/plain.json "$support/Podium/app/data/state.json"
# moving another app's window, with the shortcuts and by dragging
echo "Snapping test" > /tmp/note.txt; start; open -e /tmp/note.txt; sleep 5
where() { osascript -e 'tell application "System Events" to tell process "TextEdit" to get {position, size} of window 1' 2>&1 | tr -d ' '; }
press() { osascript -e "tell application \"System Events\" to key code $1 using {control down, option down}" 2>> "$log"; sleep 1.5; echo "window $2: $(where)" >> "$log"; }
echo "screen: $(osascript -e 'tell application "Finder" to get bounds of window of desktop')" >> "$log"; echo "window at first: $(where)" >> "$log"
press 123 "left half"; shot snap; press 123 "left two thirds"; press 123 "left third"; press 32 "top left"; press 5 "last third"; press 36 maximized; press 51 restored; press 24 larger
IFS=, read -r x y w h <<< "$(where)"
/tmp/click drag $((x + w / 2)) $((y + 12)) 0 400 hold 2>> "$log" & sleep 2.2; shot drag; wait $!; sleep 1.5; echo "window dragged to the left edge: $(where)" >> "$log"
IFS=, read -r x y w h <<< "$(where)"; /tmp/click drag $((x + w / 2)) $((y + 12)) 600 300 2>> "$log"; sleep 1.5; echo "window dragged away: $(where)" >> "$log"
pkill -x TextEdit; stop snapping
defaults write $id appleDockBefore -dict autohide -bool false
defaults write com.apple.dock tilesize -int 50; start; sleep 4; shot dock; /tmp/click move 60 -44; sleep 0.3; /tmp/click move 62 -40; sleep 1; shot peak; open -a "Mission Control"; sleep 3; shot mission; osascript -e 'tell application "System Events" to key code 53'; sleep 2; open -a Calculator; sleep 4; /tmp/click right 364 -40 2>> "$log"; sleep 1; shot menu
osascript -e 'tell application "System Events" to keystroke "Quit"' -e 'delay 0.5' -e 'tell application "System Events" to key code 36' 2>> "$log"; sleep 4
pgrep -x Calculator > /dev/null && echo "Calculator: DID NOT QUIT" >> "$log" || echo "Calculator quit from the dock menu" >> "$log"; open -a Calculator; sleep 3; /tmp/click left 0 -400 2>> "$log"; sleep 3; shot reveal; /tmp/click left 0 -400; sleep 2; defaults write $id keepWindows -bool true; sleep 3; /tmp/click left 0 -400 2>> "$log"; sleep 3; shot kept; screencapture -x -o -l$(/tmp/click wallpaper) "$out/run-bar.png"; echo "click switch while running: $(defaults read com.apple.WindowManager EnableStandardClickToShowDesktop)" >> "$log"; echo "widgets hidden while running: $(defaults read com.apple.WindowManager StandardHideWidgets)" >> "$log"; echo "picture while running: $(picture)" >> "$log"; echo "dock while running: $(defaults read com.apple.dock autohide) $(defaults read com.apple.dock autohide-delay)" >> "$log"
defaults write $id dockAway -bool true; /tmp/click move 0 -400; sleep 3; shot away; /tmp/click move 0 -1; sleep 2; shot back; /tmp/click move 0 -40; sleep 1; shot stays; /tmp/click move 0 -400; sleep 2; shot gone; defaults delete $id dockAway
osascript -e "tell application id \"$id\" to quit" 2>> "$log"; sleep 4
echo "dock size after quitting: $(defaults read com.apple.dock tilesize)" >> "$log"; echo "dock after quitting: $(defaults read com.apple.dock autohide) $(defaults read com.apple.dock autohide-delay 2>&1 | tail -1)" >> "$log"
echo "click switch after quitting: $(defaults read com.apple.WindowManager EnableStandardClickToShowDesktop 2>&1 | tail -1)" >> "$log"
echo "widgets hidden after quitting: $(defaults read com.apple.WindowManager StandardHideWidgets)" >> "$log"
echo "picture after quitting: $(picture)" >> "$log"
kill $pid 2>/dev/null
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i ridgeline | while read f; do head -c 9000 "$HOME/Library/Logs/DiagnosticReports/$f" >> "$out/crash.txt"; done
for f in "$out"/run-*.png; do sips -Z 1100 "$f" >/dev/null; done; true
