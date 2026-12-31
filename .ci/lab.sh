brew install --quiet switchaudio-osx 2>&1 | tail -1; brew install --cask blackhole-2ch 2>&1 | tail -1; sudo killall coreaudiod; sleep 4; SwitchAudioSource -t output -s "BlackHole 2ch"
say -r 165 -o /tmp/talk.aiff "Good morning everyone. Today we are going to talk about how rivers shape the land. Over millions of years, moving water can cut a canyon a mile deep."
for db in "$HOME/Library/Application Support/com.apple.TCC/TCC.db" "/Library/Application Support/com.apple.TCC/TCC.db"; do sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier,flags) VALUES ('kTCCServiceAudioCapture','$id',0,2,4,1,'UNUSED',0),('kTCCServiceMicrophone','$id',0,2,4,1,'UNUSED',0);"; done; sudo killall tccd; sleep 1
go() { open -n --stderr /tmp/err --stdout /tmp/err build/Ridgeline.app --args --test --show "$@"; sleep 9; pid=$(pgrep -f 'Ridgeline --test' | head -1); }
end() { cat /tmp/err >> "$log"; rm -f /tmp/err; echo "-- $1" >> "$log"; kill $pid; sleep 2; }
printf '\n\nA class, full screen' > /tmp/class.txt; open -a TextEdit /tmp/class.txt; sleep 2; caffeinate -d & awake=$!
go "Live captions"; sleep 6; osascript -e 'tell application "TextEdit" to activate' -e 'delay 1' -e 'tell application "System Events" to keystroke "f" using {control down, command down}' >> "$log" 2>&1; sleep 4; ps -o %cpu=,rss= -p $pid | sed "s/^/idle /" >> "$log"; afplay /tmp/talk.aiff & sleep 7; ps -o %cpu=,rss= -p $pid | sed "s/^/talking /" >> "$log"; shot live1; sleep 6; shot live2; sleep 7; shot gone; kill $awake; end live
osascript -e 'tell application "System Events" to keystroke "f" using {control down, command down}'; sleep 2
go settings --find "Live captions"; shot settings; end settings
