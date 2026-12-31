#!/bin/bash
# Made-up data and the helpers that run.sh and more.sh share.
out=$1; support="$HOME/Library/Application Support"
mkdir -p "$support/Podium/app/data" "$support/Closet/closet/photos"
python3 - "$support" <<'P'
import json,sys,time,datetime,struct,zlib
s=sys.argv[1]; now=time.time()*1000; d=datetime.date.today()
state=dict(_rev=1,settings=dict(weeklyGoal=10),tasks=[dict(id="t"+str(n),title=t,date=str(d),time=h) for n,(t,h) in enumerate([("Update uniqueness cards",""),("Write 2AC blocks","15:30"),("Practice the 1AC","20:00")])],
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
log="$out/app.txt"; touch "$log"
# GitHub's Macs may have Reduce Motion on, which would hide what moves
still() { osascript -l JavaScript -e 'ObjC.import("AppKit"); "Reduce Motion: " + $.NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion' >> "$log" 2>&1; }
still; sudo defaults write com.apple.universalaccess reduceMotion -bool false; defaults write com.apple.universalaccess reduceMotion -bool false 2>> "$log"; still
# the same for Reduce Transparency, which turns every blur into a flat gray
echo "Reduce Transparency: $(defaults read com.apple.universalaccess reduceTransparency 2>&1 | tail -1)" >> "$log"; defaults write com.apple.universalaccess reduceTransparency -bool false 2>> "$log"
shot() { screencapture -x "$out/run-$1.png"; }
export MallocLargeCache=0 # what LSEnvironment in Info.plist gives it when macOS opens it
start() { "$app" --test "$@" >> "$log" 2>&1 & pid=$!; sleep 9; }
stop() { kill -0 $pid && echo "$1: still running" >> "$log" || echo "$1: STOPPED" >> "$log"; ps -o %cpu=,rss= -p $pid >> "$log"; kill $pid 2>/dev/null; wait $pid 2>/dev/null; sleep 1; }
cat > /tmp/click.swift <<'C'
import CoreGraphics
import Foundation
let a = CommandLine.arguments, screen = CGDisplayBounds(CGMainDisplayID()), right = a[1] == "right"
if a[1] == "wallpaper" { // the number of Ridgeline's lowest window, to picture what is behind the menu bar
    let mine = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]).filter { $0["kCGWindowOwnerName"] as? String == "Ridgeline" }
    print(mine.min { ($0["kCGWindowLayer"] as! Int) < ($1["kCGWindowLayer"] as! Int) }!["kCGWindowNumber"]!)
    exit(0)
}
if a[1] == "bottom" { // how far down the widget at this distance from the left reaches, without the 16 points of room around it
    let mine = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]).filter { $0["kCGWindowOwnerName"] as? String == "Ridgeline" }.compactMap { CGRect(dictionaryRepresentation: $0["kCGWindowBounds"] as! CFDictionary) }
    print(mine.first { abs($0.minX + 16 - Double(a[2])!) < 1 }.map { Int($0.maxY - 16) } ?? 0); exit(0)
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
[ -x /tmp/click ] || swiftc /tmp/click.swift -o /tmp/click
