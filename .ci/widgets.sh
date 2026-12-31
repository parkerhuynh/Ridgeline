#!/bin/bash
# The widgets on the desktop: the ones from before, every kind and look, moving, resizing and changing them, and a website.
. .ci/setup.sh
keys() { osascript -e "tell application \"System Events\" to $1" 2>> "$log"; sleep "${2:-1}"; }
eval $(osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{print "w="$3" h="$4}')
at() { /tmp/click "$1" $(($2 - w / 2)) $(($3 - h)); } # measured from the top left
has() { defaults read $id tiles 2>/dev/null | python3 -c "
import json,sys
t=json.load(sys.stdin); ok=bool($1)
print('tiles $2:', [(x['kind'],x['h'],x['v'],round(x['x']),round(x['y']),round(x['width']),round(x['scale'],2)) for x in t])
if not ok: print('$2 WAS NOT right')" >> "$log" 2>&1; }
osascript -e 'tell application "System Events" to set visible of (every process whose background only is false) to false' 2>> "$log"
defaults write $id sky Night; defaults write $id snow Never; defaults write $id rain Never; defaults delete $id tiles 2>/dev/null
defaults write $id closet -bool false # hidden before the update, so it stays away
start; sleep 8; shot widgets-first; has "[x['kind'] for x in t]==['Podium','Music']" "carried over"
/tmp/click drag 100 $((h - 230)) 400 300; sleep 2; shot widgets-moved; has "t[0]['kind']=='Podium' and t[0]['h']==0" "after dragging Podium"; stop "first widgets"
defaults delete $id closet
# every kind at once, in different looks
python3 - $w $h > /tmp/tiles.json <<'P'
import json,sys
w,h=int(sys.argv[1]),int(sys.argv[2])
import datetime; day=str(datetime.date.today()+datetime.timedelta(days=24))
def t(k,x,y,wide=240,s=1,**m): return dict(id=k,kind=k,screen="",h=-1,v=1,x=x,y=y,width=wide,scale=s,more=m)
one=[t("Time",30,40),t("Date",30,170,font="Serif",shape="Number first"),t("Month",30,290,back="Dark"),
 t("Weather",360,40),t("Next up",360,230,back="Glass"),t("Battery",360,400,shape="Ring"),t("Countdown",360,560,title="Summer break",date=day,font="Rounded",weight="Bold",ink="#ffb454"),
 t("Checklist",680,40,title="Before Friday",text="x Print cards\nPack the laptop\nBook a ride",back="Dark"),t("Podium",680,290,week="on"),t("This Mac",680,540,back="Color",font="Mono")]
two=[t("Your words",30,40,280,text="Slow down. Breathe.",font="Serif"),t("Buttons",30,190,280,files="/System/Applications/Calculator.app\n/System/Applications/Notes.app\n/System/Applications/Calendar.app\n/tmp",names="on"),
 t("Messages",30,320,280),t("Closet",30,460,280,align="Left"),t("Claude",360,40,back="Glass"),t("Voice",360,260),t("Notes",360,380),t("Calls",360,500),
 t("An app's news",680,40),t("Scores",680,150),t("Photo",680,250,180,photo="peak.jpg",shape="Circle"),t("Music",680,470,280)]
open("/tmp/one.json","w").write(json.dumps(one)); print(json.dumps(two))
P
mkdir -p "$support/Ridgeline/Widgets"; cp Resources/mountain.jpg "$support/Ridgeline/Widgets/peak.jpg"; cp /tmp/limits.json "$support/Ridgeline/claude.json" 2>/dev/null
defaults write $id tiles -string "$(cat /tmp/one.json)"; start; shot widgets-all; sleep 15; stop "half of the widgets"
defaults write $id tiles -string "$(cat /tmp/tiles.json)"; start; shot widgets-rest; sleep 15; stop "the other half"
# the editor: add one, pick it, resize it, change it, undo
defaults write $id tiles -string '[{"id":"a","kind":"Your words","screen":"","h":-1,"v":1,"x":200,"y":200,"width":300,"scale":1,"more":{"text":"Hello","back":"Dark"}}]'
start --show "Edit widgets"; sleep 2; shot widgets-gallery
at left 340 245; sleep 2; shot widgets-picked; has "len(t)==1 and t[0]['x']==200" "after a click"
/tmp/click drag 340 245 480 420; sleep 2; has "t[0]['h']==0" "after moving in the editor"
keys 'key code 123' 1; keys 'keystroke "d" using command down' 2; shot widgets-copied; has "len(t)==2" "after copying"
keys 'key code 51' 2; has "len(t)==1" "after removing"; keys 'keystroke "z" using command down' 2; has "len(t)==2" "after undoing"
keys 'key code 53'; keys 'key code 53' 2; shot widgets-done; stop editor
defaults write $id tiles -string '[{"id":"a","kind":"Your words","screen":"","h":-1,"v":1,"x":200,"y":200,"width":300,"scale":1,"more":{"text":"Hello","back":"Dark"}}]'
# the dot at its bottom right corner: the box is 340 wide with its padding
start --show "Edit widgets"; sleep 2
high=$(/tmp/click bottom 200); echo "words box bottom at $high" >> "$log"
/tmp/click drag 546 $((${high:-300} + 6)) 700 $((${high:-300} + 60)); sleep 2; shot widgets-larger; has "t[0]['scale']>1.3 and t[0]['h']==0 and abs($((w / 2))+t[0]['x']-170*t[0]['scale']-200)<4" "after making it larger"; stop resizing
# websites: a whole page, one part of a page, and one that's closed again after its picture
site() { echo "{\"id\":\"$1\",\"kind\":\"Website\",\"screen\":\"\",\"h\":-1,\"v\":1,\"x\":$2,\"y\":60,\"width\":310,\"scale\":1,\"more\":{\"address\":\"$3\",\"part\":\"$4\",\"every\":\"$5\"}}"; }
defaults write $id tiles -string "[$(site a 20 en.wikipedia.org/wiki/Matterhorn "" Always),$(site b 350 en.wikipedia.org/wiki/Matterhorn "table.infobox" Always),$(site c 680 en.wikipedia.org/wiki/Matterhorn "table.infobox" "Every hour")]"
start; sleep 14; shot widgets-sites; ps -Axo rss=,comm= | grep -i WebContent | sort -n | tail -5 >> "$log"; stop websites
defaults write $id tiles -string "[$(site c 680 en.wikipedia.org/wiki/Matterhorn "table.infobox" "Every hour")]"; start; sleep 20; shot widgets-site-picture; echo "pages still open: $(ps -Axo comm= | grep -c WebContent)" >> "$log"; stop "website picture"
# choosing a part of a page by pointing at it
defaults write $id tiles -string "[$(site d 20 en.wikipedia.org/wiki/Matterhorn "" Always)]"; start --show "Edit widgets"; at left 170 140; sleep 4
osascript -e 'tell application "System Events" to tell process "Ridgeline"
repeat with w in windows
repeat with e in (entire contents of w)
try
if role of e is "AXButton" and ((name of e as text) is "Choose…" or (description of e as text) is "Choose…") then
click e
return "found the button"
end if
end try
end repeat
end repeat
end tell' >> "$log" 2>&1
sleep 12; shot widgets-picker; keys 'keystroke return' 2; /tmp/click move -200 -300; sleep 1; shot widgets-pointing; /tmp/click left -200 -300; sleep 3
has "t[0]['more'].get('part')" "after choosing a part"; sleep 6; shot widgets-chosen; stop "choosing a part"
start --show settings --page Widgets; sleep 2; shot widgets-settings; stop "widget settings"; defaults delete $id tiles
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i ridgeline | while read f; do head -c 9000 "$HOME/Library/Logs/DiagnosticReports/$f" >> "$out/crash.txt"; done
for f in "$out"/run-widgets-*.png; do sips -Z 1500 "$f" >/dev/null; done; true
