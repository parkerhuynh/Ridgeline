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
app=build/Ridgeline.app/Contents/MacOS/Ridgeline; id=io.github.parkerhuynh.ridgeline
log="$out/app.txt"; : > "$log"
shot() { screencapture -x "$out/run-$1.png"; }
start() { "$app" --test "$@" >> "$log" 2>&1 & pid=$!; sleep 9; }
stop() { kill -0 $pid && echo "$1: still running" >> "$log" || echo "$1: STOPPED" >> "$log"; ps -o %cpu=,rss= -p $pid >> "$log"; kill $pid 2>/dev/null; wait $pid 2>/dev/null; sleep 1; }
picture() { osascript -e 'tell application "System Events" to get picture of current desktop' 2>&1; }
echo "picture before: $(picture)" >> "$log"
defaults write $id sky Day; defaults write $id snow Always
start; shot desktop; sleep 2; shot later
osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("com.spotify.client.PlaybackStateChanged", $(), $({"Player State":"Playing","Name":"Test Song","Artist":"Test Artist","Duration":200000,"Playback Position":84}), true)' 2>> "$log"
sleep 2; shot media
cp /tmp/focus.json "$support/Podium/app/data/state.json"; sleep 5; shot focus; stop main
defaults write $id sky Night; defaults write $id snow Never
start --show lock; shot lock; osascript -e 'tell application "System Events" to keystroke "x"' 2>> "$log"; sleep 3; shot unlocked; stop lock
start --show settings; shot settings; stop settings
start --show launcher; osascript -e 'tell application "System Events" to keystroke "cal"' 2>> "$log"; sleep 1; shot launcher; stop launcher
defaults write $id appleDockBefore -dict autohide -bool false
start; sleep 4; shot dock; echo "picture while running: $(picture)" >> "$log"; echo "dock while running: $(defaults read com.apple.dock autohide) $(defaults read com.apple.dock autohide-delay)" >> "$log"
osascript -e "tell application id \"$id\" to quit" 2>> "$log"; sleep 4
echo "dock after quitting: $(defaults read com.apple.dock autohide) $(defaults read com.apple.dock autohide-delay 2>&1 | tail -1)" >> "$log"
echo "picture after quitting: $(picture)" >> "$log"
kill $pid 2>/dev/null
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i ridgeline | while read f; do head -c 9000 "$HOME/Library/Logs/DiagnosticReports/$f" >> "$out/crash.txt"; done
for f in "$out"/run-*.png; do sips -Z 1100 "$f" >/dev/null; done; true
