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
start; shot widgets-first; has "[x['kind'] for x in t]==['Podium','Music']" "carried over"
at drag 100 $((h - 230)) 500 300; sleep 2; shot widgets-moved; has "t[0]['kind']=='Podium' and abs(t[0]['y']-28)>40" "after dragging Podium"; stop "first widgets"
defaults delete $id closet
# every kind at once, in different looks
python3 - $w $h > /tmp/tiles.json <<'P'
import json,sys
w,h=int(sys.argv[1]),int(sys.argv[2])
import datetime; day=str(datetime.date.today()+datetime.timedelta(days=24))
def t(k,x,y,wide=240,s=1,**m): return dict(id=k,kind=k,screen="",h=-1,v=1,x=x,y=y,width=wide,scale=s,more=m)
print(json.dumps([t("Time",40,30),t("Date",40,180,font="Serif",shape="Number first"),t("Month",40,300,back="Dark"),t("Countdown",40,620,title="Summer break",date=day,font="Rounded",weight="Bold",ink="#ffb454"),
 t("Weather",330,30),t("Next up",330,220,back="Glass"),t("Battery",330,470,shape="Ring"),t("This Mac",330,620,back="Color",font="Mono"),
 t("Podium",640,30,week="on"),t("Closet",640,400,320,align="Left"),t("Checklist",640,620,title="Before Friday",text="x Print cards\nPack the laptop\nBook a ride",back="Dark"),
 t("Your words",980,30,320,text="Slow down. Breathe.",font="Serif"),t("Buttons",980,200,320,files="/System/Applications/Calculator.app\n/System/Applications/Notes.app\n/System/Applications/Calendar.app\n/tmp",names="on"),
 t("Messages",980,330,320),t("Claude",980,470,300,back="Glass"),t("Voice",980,640,320),
 t("Notes",1330,30),t("Calls",1330,150),t("An app's news",1330,270),t("Scores",1330,390),t("Photo",1330,480,200,photo="peak.jpg",shape="Circle"),t("Music",1330,700,320)]))
P
mkdir -p "$support/Ridgeline/Widgets"; cp Resources/mountain.jpg "$support/Ridgeline/Widgets/peak.jpg"; cp /tmp/limits.json "$support/Ridgeline/claude.json" 2>/dev/null
defaults write $id tiles "$(cat /tmp/tiles.json)"; start; shot widgets-all; sleep 25; stop "every widget"
# the editor: add one, pick it, resize it, change it, undo
defaults write $id tiles '[{"id":"a","kind":"Your words","screen":"","h":-1,"v":1,"x":200,"y":200,"width":300,"scale":1,"more":{"text":"Hello","back":"Dark"}}]'
start --show "Edit widgets"; sleep 2; shot widgets-gallery
at left 340 280; sleep 2; shot widgets-picked; has "len(t)==1 and t[0]['x']==200" "after a click"
at drag 340 280 700 500; sleep 2; has "t[0]['x']>300" "after moving in the editor"
keys 'key code 123' 1; keys 'keystroke "d" using command down' 2; shot widgets-copied; has "len(t)==2" "after copying"
keys 'key code 51' 2; has "len(t)==1" "after removing"; keys 'keystroke "z" using command down' 2; has "len(t)==2" "after undoing"
keys 'key code 53'; keys 'key code 53' 2; shot widgets-done; stop editor
defaults write $id tiles '[{"id":"a","kind":"Your words","screen":"","h":-1,"v":1,"x":200,"y":200,"width":300,"scale":1,"more":{"text":"Hello","back":"Dark"}}]'
# the dot at its bottom right corner: the box is 340 wide with its padding
start --show "Edit widgets"; sleep 2
high=$(/tmp/click bottom 200); echo "words box bottom at $high" >> "$log"
at drag 540 "${high:-300}" 740 $((${high:-300} + 60)); sleep 2; shot widgets-larger; has "t[0]['scale']>1.3 and abs(t[0]['x']-200)<4 and abs(t[0]['y']-200)<4" "after making it larger"; stop resizing
# websites: a whole page, one part of a page, and one that's closed again after its picture
site() { echo "{\"id\":\"$1\",\"kind\":\"Website\",\"screen\":\"\",\"h\":-1,\"v\":1,\"x\":$2,\"y\":60,\"width\":420,\"scale\":1,\"more\":{\"address\":\"$3\",\"part\":\"$4\",\"every\":\"$5\"}}"; }
defaults write $id tiles "[$(site a 40 en.wikipedia.org/wiki/Matterhorn "" Always),$(site b 500 en.wikipedia.org/wiki/Matterhorn "table.infobox" Always),$(site c 960 en.wikipedia.org/wiki/Matterhorn "table.infobox" "Every hour")]"
start; sleep 14; shot widgets-sites; ps -Axo rss=,comm= | grep -i WebContent | sort -n | tail -5 >> "$log"; stop websites
defaults write $id tiles "[$(site c 960 en.wikipedia.org/wiki/Matterhorn "table.infobox" "Every hour")]"; start; sleep 20; shot widgets-site-picture; echo "pages still open: $(ps -Axo comm= | grep -c WebContent)" >> "$log"; stop "website picture"
start --show settings --page Widgets; shot widgets-settings; stop "widget settings"; defaults delete $id tiles
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i ridgeline | while read f; do head -c 9000 "$HOME/Library/Logs/DiagnosticReports/$f" >> "$out/crash.txt"; done
for f in "$out"/run-widgets-*.png; do sips -Z 1500 "$f" >/dev/null; done; true
