swiftc .ci/frames.swift -o /tmp/frames 2>&1 | grep error:
defaults write $id sky Day; defaults write $id rain Never; defaults write $id snow Never
start; open -a TextEdit README.md; sleep 3
press() { osascript -e "tell application \"System Events\" to key code $1 using {control down, option down}"; }
press 11; sleep 3; press 11; sleep 2 # once so pictures are in memory
for one in "11 notices" "35 controls"; do set -- $one; rm -f /tmp/m.mov; (sleep 3; press $1; sleep 2.5; press $1) & screencapture -x -v -V 8 /tmp/m.mov; wait %%; /tmp/frames /tmp/m.mov out/run-mist-$2.jpg 0 0.05 160 0.3,0,0.7,0.7 >> $log; done
stop mist
