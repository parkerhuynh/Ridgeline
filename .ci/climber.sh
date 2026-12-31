#!/bin/bash
# The climber in every kind of weather, walking to a rock and sitting down, and Ridgeline without its menu bar icon.
. .ci/setup.sh
[ -x /tmp/frames ] || swiftc .ci/frames.swift -o /tmp/frames 2>&1 | grep error:
eval $(osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{print "w="$3" h="$4}')
defaults write $id sky Day; defaults write $id snow Never; defaults write $id rain Never
film() { screencapture -x -v -V "$2" "/tmp/$1.mov" 2>> "$log"; }
near() { name=$1; shift; "$app" --test --show zoom "$@" >> "$log" 2>&1 & pid=$!; sleep 10.4; film $name 26; /tmp/frames /tmp/$name.mov "$out/run-near-$name.jpg" 0.2 1.25 20 0.08,0.4,0.55,0.55 >> "$log"; stop "near $name"; }
near calm; near wind --wind 0.8; near cold --cold
defaults write $id rain Always; near rain; defaults write $id rain Never; defaults write $id snow Always; near snow --wind 0.3; defaults write $id snow Never
# a later hour is further along: a walk to the next rock, sitting down, then getting up and walking on
defaults write $id ridgeStart -int 0; hour=$(date +%-H); defaults write $id ridgeEnd -int 24; start; screencapture -x "$out/run-ridge.png"
(sleep 2; defaults write $id ridgeEnd -float $(python3 -c "import time; t=time.localtime(); h=t.tm_hour+t.tm_min/60; print(int(max(h*24/(h+1.6),h+1)))")) & film ridge 22; /tmp/frames /tmp/ridge.mov "$out/run-walk.jpg" 1 1 20 0,0.25,1,0.6 >> "$log"; stop ridge; defaults delete $id ridgeStart; defaults delete $id ridgeEnd
defaults write $id menuIcon -bool false; start; shot nomountain; /tmp/click right 0 $((12 - h)); sleep 1.5; shot notchmenu; osascript -e 'tell application "System Events" to key code 53'; sleep 1; defaults write $id notch -bool false; sleep 3; shot mountainback; defaults delete $id notch; stop icon; defaults delete $id menuIcon
cat "$out/crash.txt" 2>/dev/null; for f in "$out"/run-*.png; do sips -Z 1100 "$f" >/dev/null; done; true
