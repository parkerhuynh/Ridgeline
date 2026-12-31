defaults write $id sky Day; defaults write $id snow Never; defaults write $id rain Never
defaults write $id ridgeStart -int 0; hour=$(date +%-H); defaults write $id ridgeEnd -int 24; start; screencapture -x "$out/run-ridge.png"
(sleep 2; defaults write $id ridgeEnd -float $(python3 -c "import time; t=time.localtime(); h=t.tm_hour+t.tm_min/60; print(int(max(h*24/(h+1.6),h+1)))")) & screencapture -x -v -V 22 /tmp/ridge.mov; swiftc .ci/frames.swift -o /tmp/frames 2>&1 | grep error:; /tmp/frames /tmp/ridge.mov "$out/run-walk.jpg" 1 1 20 0,0.25,1,0.6 >> "$log"; stop ridge
"$app" --test --show zoom >> "$log" 2>&1 & pid=$!; sleep 24; screencapture -x "$out/run-zoom.png"; stop zoom
defaults delete $id ridgeStart; defaults delete $id ridgeEnd; true
