defaults write $id sky Day; defaults write $id snow Never; defaults write $id rain Never
defaults write $id ridgeStart -int 0; hour=$(date +%-H); defaults write $id ridgeEnd -int 24; start; screencapture -x "$out/run-ridge.png"
(sleep 2; defaults write $id ridgeEnd -float $(python3 -c "import time; t=time.localtime(); h=t.tm_hour+t.tm_min/60; print(int(max(h*24/(h+1.6),h+1)))")) & screencapture -x -v -V 22 /tmp/ridge.mov; swiftc .ci/frames.swift -o /tmp/frames 2>&1 | grep error:; /tmp/frames /tmp/ridge.mov "$out/run-walk.jpg" 1 1 20 0,0.25,1,0.6 >> "$log"; stop ridge
"$app" --test --show zoom >> "$log" 2>&1 & pid=$!; sleep 24; screencapture -x "$out/run-zoom.png"; stop zoom
defaults delete $id ridgeStart; defaults delete $id ridgeEnd; defaults delete $id sky
for p in Claude Files Day; do start --show "$p"; shot "top-$p"; stop "top $p"; done
cat > /tmp/song.swift <<'C'
import Foundation
DistributedNotificationCenter.default().postNotificationName(.init("com.apple.Music.playerInfo"), object: "com.apple.Music.playerInfo", userInfo: ["Name": "Test Song", "Artist": "Someone", "Player State": "Playing", "Total Time": 200000], deliverImmediately: true)
C
start; swift /tmp/song.swift; sleep 6; osascript -e 'tell application "System Events" to key code 45 using {control down, option down}' 2>> "$log"; sleep 2; shot top-song; stop song
defaults write $id notchPanels "Now,Day,To do,Due,Timer,Notes,Files,Claude,Mirror,Apps,Updates,Translate,Scores,Wi-Fi,Phone"; start --show Apps; shot top-all; stop all
start --show settings; shot top-settings; stop settings; defaults delete $id notchPanels
. .ci/todo.sh out
true
