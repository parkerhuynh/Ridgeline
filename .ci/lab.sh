defaults write $id sky Dusk; defaults write $id rain Never; defaults write $id snow Never; mkdir -p "$support/Podium/app/data"
swiftc .ci/frames.swift -o /tmp/frames 2>&1 | grep error:
for page in Ridge Dock Widgets Notch "Menu Bar" "Light and Power" Updates; do start --show settings --page "$page"; shot "page-${page%% *}"; stop "$page"; done
start --show settings --find "hold"; shot find; stop find
cat > /tmp/icon.swift <<'C'
import AppKit
let one = NSStatusBar.system.statusItem(withLength: 26); one.button?.title = CommandLine.arguments[1]
NSApplication.shared.setActivationPolicy(.accessory); NSApplication.shared.run()
C
swiftc /tmp/icon.swift -o /tmp/icon; for n in Red Green Blue; do cp /tmp/icon /tmp/$n; /tmp/$n ${n:0:1} & sleep 1; done
"$app" --test --show hidebar Green >> "$log" 2>&1 & pid=$!; sleep 7; screencapture -x out/run-bar0.png; sleep 9; screencapture -x out/run-bar1.png; sleep 12; screencapture -x out/run-bar2.png; stop hidebar
pkill -x Red; pkill -x Green; pkill -x Blue
cat .ci/more.sh | grep -n focus | head -5 >> /dev/null
