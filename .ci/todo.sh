#!/bin/bash
# A to-do typed in the notch, and one checked off, both reach Podium's file.
. .ci/setup.sh
keys() { osascript -e "tell application \"System Events\" to $1" 2>> "$log"; sleep "${2:-1}"; }
eval $(osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{print "w="$3" h="$4}')
at() { /tmp/click "$1" $(($2 - w / 2)) $(($3 - h)); } # measured from the top left
state="$support/Podium/app/data/state.json"
start --show "To do"; at left 420 300; sleep 1; keys 'keystroke "Buy milk friday 4pm"' 2; shot todo-typing; keys 'key code 36' 8; shot todo-added
at left 316 153; sleep 8; shot todo-checked
python3 - "$state" <<'P' >> "$log" 2>&1
import json,sys
t=json.load(open(sys.argv[1]))["tasks"]; print("todo", [(x["title"],x.get("date"),x.get("time"),x.get("done")) for x in t])
if not any(x["title"]=="Buy milk" and x["time"]=="16:00" for x in t): print("the to-do WAS NOT added:", [(x["title"],x.get("time")) for x in t])
if not any(x.get("done") for x in t): print("the to-do WAS NOT checked off")
P
stop todo; cp /tmp/plain.json "$state"
# one click is enough in Settings too, while another app is in front
start --show settings; at left 185 112; sleep 1; keys 'keystroke "aurora"' 2; shot todo-search; stop "typing in settings"
