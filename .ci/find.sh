#!/bin/bash
# Search in plain words, when to leave, and the night check, with made-up files, a made-up trip and an app that has unsaved work.
. .ci/setup.sh
eval $(osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{print "w="$3" h="$4}')
at() { /tmp/click "$1" $(($2 - w / 2)) $(($3 - h)); } # measured from the top left
docs="$HOME/Documents"; monday=$(date -v-1d -v-mon +%Y%m%d)2114
cp Resources/mountain.jpg "$docs/IMG 2291.jpg"; echo "It was a dark night." > "$docs/Short story.txt"; touch -mt $monday "$docs/Short story.txt"
printf '%%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj 2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj 3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj\ntrailer<</Root 1 0 R>>\n' > "$docs/Tide chart.pdf"; cp "$docs/Tide chart.pdf" "$docs/Other.pdf"
xattr -wx com.apple.metadata:kMDItemWhereFroms "$(python3 -c 'import plistlib; print(plistlib.dumps(["Maya Lopez <maya@example.com>", "Tides"], fmt=plistlib.FMT_BINARY).hex())')" "$docs/Tide chart.pdf"
mdimport "$docs" 2>> "$log"; sleep 12; mdls -name kMDItemWhereFroms -name kMDItemDateAdded "$docs/Tide chart.pdf" >> "$log" 2>&1
n=0; for line in "the pdf Maya sent this week" "photos of the mountain in the snow in documents" "what I was writing on Monday" "calc" "the pdf Zed sent last month"; do n=$((n+1)); start --show launcher "$line"; shot "find$n"; sleep 8; shot "find$n-later"; stop "find $n"; done
# a trip across town: beside the notch, open with minutes to go, and time to leave
n=0; for minutes in 39 26 13.5; do n=$((n+1)); osascript -e 'tell application "Finder" to activate'; start --trip "1 Infinite Loop, Cupertino, CA 95014" $minutes 37.3352 -121.8811; sleep 4; shot "leave$n"; at left $((w / 2)) 12; sleep 2; shot "leave$n-click"; at move $((w / 2)) 700; stop "leave $n"; done
for by in Walk Transit; do defaults write $id leaveBy $by; start --trip "1 Infinite Loop, Cupertino, CA 95014" 400 37.3352 -121.8811; stop "$by"; done; defaults delete $id leaveBy
[ $(grep -c "^.*trip: [1-9]" "$log") -ge 5 ] || echo "the travel time WAS NOT found" >> "$log"
# an app with unsaved work and a download that's still coming in
cat > /tmp/unsaved.swift <<'C'
import AppKit
final class One: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 400, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false), load = Progress(totalUnitCount: 100)
    func applicationDidFinishLaunching(_: Notification) {
        let bar = NSMenu(), file = NSMenu(title: "File"); bar.addItem(withTitle: "App", action: nil, keyEquivalent: "").submenu = NSMenu(title: "App"); bar.addItem(withTitle: "File", action: nil, keyEquivalent: "").submenu = file
        file.addItem(withTitle: "Save", action: #selector(save), keyEquivalent: "s").target = self; NSApp.mainMenu = bar
        window.title = "Short story, third draft"; window.isDocumentEdited = true; window.makeKeyAndOrderFront(nil)
        load.kind = .file; load.fileOperationKind = .downloading; load.fileURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/Big.zip.download"); load.completedUnitCount = 40; load.publish()
    }
    @objc func save() { window.isDocumentEdited = false; print("saved"); fflush(stdout) }
}
let one = One(); NSApplication.shared.delegate = one; NSApplication.shared.setActivationPolicy(.regular); NSApplication.shared.run()
C
swiftc /tmp/unsaved.swift -o /tmp/Unsaved && /tmp/Unsaved > /tmp/unsaved.txt & sleep 25
at left 400 $((h - 300)); at move 400 $((h - 150)); start --trip "1 Infinite Loop, Cupertino, CA 95014" 39 37.3352 -121.8811; sleep 4; shot leave-beside; stop beside # this app's menus are short, so there's room
defaults write $id bedtime -float $(($(date +%-H) * 60 + $(date +%-M))); defaults delete $id nightTold 2> /dev/null
for i in 1 2 3; do at move 300 $((300 + i)); done; start --night; for i in 1 2 3 4 5; do at move 300 $((400 + i)); sleep 1; done; sleep 3; shot night
cat > /tmp/press.swift <<'C'
import AppKit
// presses the button with this name in Ridgeline
func value(_ e: AXUIElement, _ n: String) -> Any? { var o: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &o) == .success ? o : nil }
func find(_ e: AXUIElement, _ deep: Int) -> AXUIElement? {
    if value(e, kAXRoleAttribute) as? String == kAXButtonRole, [value(e, kAXTitleAttribute), value(e, kAXDescriptionAttribute)].contains(where: { $0 as? String == CommandLine.arguments[2] }) { return e }
    return deep == 0 ? nil : (value(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).lazy.compactMap { find($0, deep - 1) }.first
}
let app = AXUIElementCreateApplication(pid_t(CommandLine.arguments[1])!)
guard let hit = find(app, 14) else { print("the button \(CommandLine.arguments[2]) WAS NOT there"); exit(1) }
print("pressed \(CommandLine.arguments[2]): \(AXUIElementPerformAction(hit, kAXPressAction as CFString) == .success)")
C
swiftc /tmp/press.swift -o /tmp/press; press() { /tmp/press $pid "$1" >> "$log" 2>&1; sleep "${2:-2}"; }
press "Save it" 5; shot night-saved; grep -q saved /tmp/unsaved.txt || echo "the work WAS NOT saved" >> "$log"
press "Stay awake until done"; shot night-awake; pmset -g assertions | grep -q "Until the downloads are done" || echo "the Mac WAS NOT kept awake" >> "$log"
press "Sleep anyway" 1; shot night-fading; sleep 2; screencapture -x "$out/run-night-black.png"; grep -q "night: displaysleepnow" "$log" || echo "sleep WAS NOT asked for" >> "$log"
pkill Unsaved; sleep 4; pmset -g assertions | grep -q "Until the downloads are done" && echo "the Mac SHOULD NOT still be kept awake" >> "$log"; stop night
defaults delete $id bedtime; defaults delete $id nightTold
for name in "Say when to leave" "Find things in plain words"; do start --show settings --find "$name"; sleep 4; shot "settings-${name%% *}"; stop "$name"; done
rm -f "$docs/IMG 2291.jpg" "$docs/Short story.txt" "$docs/Tide chart.pdf" "$docs/Other.pdf"
for f in "$out"/run-{find,leave,night}*.png; do sips -Z 1400 "$f" > /dev/null; done; true
