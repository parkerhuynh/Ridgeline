#!/bin/bash
# Runs the built app on GitHub's Mac with made-up data and takes pictures.
out=$1; support="$HOME/Library/Application Support"
mkdir -p "$support/Podium/app/data" "$support/Closet/closet/photos"
python3 - "$support" <<'P'
import json,sys,time,datetime,struct,zlib
s=sys.argv[1]; now=time.time()*1000; d=datetime.date.today()
state=dict(settings=dict(weeklyGoal=10),tasks=[dict(title=t,date=str(d),time=h) for t,h in [("Update uniqueness cards",""),("Write 2AC blocks","15:30"),("Practice the 1AC","20:00")]],
 sessions=[dict(cat="debate",start=now-6*3600e3,end=now)],tourns=[dict(name="Sample Invitational",date=str(d+datetime.timedelta(days=12)))])
json.dump(state,open(s+"/Podium/app/data/state.json","w"))
state["timer"]=dict(start=now-36*60e3,label="Cutting uniqueness cards",cat="debate",taskId=None); json.dump(state,open("/tmp/focus.json","w"))
def png(p,w,h,c):
    raw=b"".join(b"\0"+bytes(c)*w for _ in range(h)); k=lambda t,b:struct.pack(">I",len(b))+t+b+struct.pack(">I",zlib.crc32(t+b))
    open(p,"wb").write(b"\x89PNG\r\n\x1a\n"+k(b"IHDR",struct.pack(">IIBBBBB",w,h,8,6,0,0,0))+k(b"IDAT",zlib.compress(raw))+k(b"IEND",b""))
items=[("a","T-shirt","White",(228,221,207,255),160,170),("b","Jeans","Navy",(110,122,145,255),110,240),("c","Sneakers","White",(200,200,205,255),140,80)]
for i,t,c,col,w,h in items: png(f"{s}/Closet/closet/photos/{i}.webp",w,h,col)
json.dump(dict(items=[dict(id=i,type=t,name=f"{c} {t}",colors=[c],photo=i+".webp") for i,t,c,*_ in items],feedback=[],settings=dict(units="F",city=dict(name="x",lat=37.3,lon=-121.9))),open(s+"/Closet/closet/closet.json","w"))
P
cp "$support/Podium/app/data/state.json" /tmp/plain.json
app=build/Ridgeline.app/Contents/MacOS/Ridgeline; id=io.github.parkerhuynh.ridgeline
log="$out/app.txt"; : > "$log"
shot() { screencapture -x "$out/run-$1.png"; }
start() { "$app" --test "$@" >> "$log" 2>&1 & pid=$!; sleep 9; }
stop() { kill -0 $pid && echo "$1: still running" >> "$log" || echo "$1: STOPPED" >> "$log"; ps -o %cpu=,rss= -p $pid >> "$log"; kill $pid 2>/dev/null; wait $pid 2>/dev/null; sleep 1; }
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
build/Ridgeline.app/Contents/Helpers/ffmpeg -v error -f lavfi -i testsrc=d=2:s=320x240 -c:v h264_videotoolbox $f/clip.mp4 2>> "$log"
turn() { "$app" --test --show convert "$1" "$2" >> "$log" 2>&1 & pid=$!; sleep ${3:-6}; kill $pid; wait $pid 2>/dev/null; }
for t in webp heic pdf; do turn $t $f/photo.jpg; done; for t in mp3 m4a ogg; do turn $t $f/voice.aiff; done; for t in gif webm mov; do turn $t $f/clip.mp4; done; turn pdf $f/notes.docx; turn txt $f/notes.docx; turn json $f/scores.csv; turn zip $f/scores.csv; turn docx $f/notes.pdf; turn png $f/notes.pdf
file $f/* >> "$log"
start; osascript -e 'tell application "System Events" to key code 46 using {control down, option down}' 2>> "$log"; sleep 2; shot muted; stop muted
# one image with an app macOS trusts, and one with an app it can't check
start; mkdir -p /tmp/good /tmp/bad; ditto /System/Applications/Chess.app /tmp/good/Chess.app; ditto build/Ridgeline.app /tmp/bad/Unknown.app
hdiutil create -quiet -volname Good -srcfolder /tmp/good /tmp/Good.dmg; hdiutil create -quiet -volname Bad -srcfolder /tmp/bad /tmp/Bad.dmg
mv /tmp/Good.dmg ~/Downloads/; sleep 14; shot installed; ls -d /Applications/Chess.app >> "$log" 2>&1; mv /tmp/Bad.dmg ~/Downloads/; sleep 14; shot byhand
[ -e /Applications/Unknown.app ] && echo "installed an app IT SHOULD NOT TRUST" >> "$log"; echo "images still open: $(ls /Volumes)" >> "$log"; hdiutil detach -quiet /Volumes/Bad; stop installer
rm -rf /tmp/new /tmp/old; mkdir /tmp/new /tmp/old; ditto build/Ridgeline.app /tmp/new/Ridgeline.app; ditto build/Ridgeline.app /tmp/old/Ridgeline.app
plutil -replace CFBundleShortVersionString -string 9.9.9 /tmp/new/Ridgeline.app/Contents/Info.plist; codesign --force --sign - /tmp/new/Ridgeline.app
ditto -c -k --keepParent /tmp/new/Ridgeline.app /tmp/new/Ridgeline.zip
feed() { echo "{\"tag_name\":\"v9.9.9\",\"assets\":[{\"name\":\"Ridgeline.zip\",\"url\":\"file:///tmp/new/Ridgeline.zip\",\"digest\":\"sha256:$1\"}]}" > /tmp/feed.json; }
update() { /tmp/old/Ridgeline.app/Contents/MacOS/Ridgeline --test --updates file:///tmp/feed.json --show settings --page Updates >> "$log" 2>&1 & pid=$!; sleep 9; shot "$1"; osascript -e "tell application id \"$id\" to quit" 2>> "$log"; sleep 3; kill $pid 2>/dev/null; echo "$1: now $(plutil -extract CFBundleShortVersionString raw /tmp/old/Ridgeline.app/Contents/Info.plist)" >> "$log"; }
feed 0000; update update-damaged
feed $(shasum -a 256 /tmp/new/Ridgeline.zip | cut -d' ' -f1); update update-good
start --show launcher; osascript -e 'tell application "System Events" to keystroke "cal"' 2>> "$log"; sleep 1; shot launcher; stop launcher
cat > /tmp/click.swift <<'C'
import CoreGraphics
import Foundation
let a = CommandLine.arguments, screen = CGDisplayBounds(CGMainDisplayID()), right = a[1] == "right"
if a[1] == "wallpaper" { // the number of Ridgeline's lowest window, to picture what is behind the menu bar
    let mine = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]).filter { $0["kCGWindowOwnerName"] as? String == "Ridgeline" }
    print(mine.min { ($0["kCGWindowLayer"] as! Int) < ($1["kCGWindowLayer"] as! Int) }!["kCGWindowNumber"]!)
    exit(0)
}
if a[1] == "drag" { // from one place to another, measured from the top left, stopping before letting go when told to hold
    let from = CGPoint(x: Double(a[2])!, y: Double(a[3])!), to = CGPoint(x: Double(a[4])!, y: Double(a[5])!)
    func send(_ type: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap); usleep(30000) }
    send(.mouseMoved, from); send(.leftMouseDown, from); usleep(200000)
    for i in 1...30 { let t = Double(i) / 30; send(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)) }
    if a.count > 6 { usleep(1500000) }
    send(.leftMouseUp, to); exit(0)
}
let kinds: [CGEventType] = a[1] == "move" ? [.mouseMoved] : right ? [.mouseMoved, .rightMouseDown, .rightMouseUp] : [.mouseMoved, .leftMouseDown, .leftMouseUp]
let p = CGPoint(x: screen.midX + Double(a[2])!, y: screen.maxY + Double(a[3])!) // from the middle of the bottom edge
for type in kinds {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: right ? .right : .left)?.post(tap: .cghidEventTap)
    usleep(200000)
}
C
cp /tmp/plain.json "$support/Podium/app/data/state.json"
swiftc /tmp/click.swift -o /tmp/click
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
defaults write com.apple.dock tilesize -int 50; start; sleep 4; shot dock; /tmp/click move 60 -40; sleep 1; shot peak; open -a "Mission Control"; sleep 3; shot mission; osascript -e 'tell application "System Events" to key code 53'; sleep 2; open -a Calculator; sleep 4; /tmp/click right 344 -48 2>> "$log"; sleep 1; shot menu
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
