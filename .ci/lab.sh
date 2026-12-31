echo "== webp"
osascript() { perl -e 'alarm 20; exec @ARGV' /usr/bin/osascript "$@"; }
defaults write $id sky Day; defaults write $id rain Never; defaults write $id snow Never
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
pkill -x Taken; sleep 1
osascript -e 'tell application "Finder" to close every Finder window'; sleep 1; echo "== memory"; mem() { echo "-- $1: $(footprint -p $pid 2>&1 | grep -E "Footprint|IOSurface|CoreAnimation|ImageIO|MALLOC_LARGE|MALLOC_SMALL|CG raster|CoreImage" | sed 's/  */ /g' | tr '\n' ';' | cut -c1-600)"; top -l 2 -s 3 -pid $pid -stats cpu,mem | tail -1; }
"$app" --test > /tmp/l.txt 2>&1 & pid=$!; sleep 12; mem plain; shot plain
for s in Night Dawn Dusk; do defaults write $id sky $s; sleep 4; shot sky-$s; done; defaults write $id sky Day; sleep 6; mem "after every sky"
defaults write $id clockDesktop -bool true; defaults write $id clockSize -float 420; defaults write $id clockHeight -float 90; sleep 3; shot clock; defaults write $id clockDesktop -bool false
for i in 1 2; do for s in Night Dawn Dusk Day; do defaults write $id sky $s; sleep 5; done; sleep 4; mem "round $i again"; done; kill $pid; sleep 1; "$app" --test --show camp > /tmp/l.txt 2>&1 & sleep 8; shot camp; kill $!
for c in ~/Library/Logs/DiagnosticReports/Ridgeline*; do [ -f "$c" ] && head -c 6000 "$c" | tail -c 5000; done
echo "== put back"; keys() { osascript -e "tell application \"System Events\" to $1" 2>&1; sleep "${2:-1}"; }
f=$HOME/Documents/pb; mkdir -p $f/deep; echo 1 > $f/mine.txt; echo 2 > $f/finders.txt; echo 3 > "$f/deep/gone.txt"; defaults write $id filesLook List
echo "== server"; mkdir -p /Users/Shared/drive; echo hi > /Users/Shared/drive/hello.txt; echo "/Users/Shared/drive -mapall=$(id -un) localhost" | sudo tee /etc/exports; sudo nfsd enable 2>&1; sudo nfsd start 2>&1; sleep 2; showmount -e localhost 2>&1
"$app" --test --show files $f > /tmp/l.txt 2>&1 & pid=$!; sleep 8; keys 'keystroke "k" using command down' 3; osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click button "Allow" of window 1' 2>&1; sleep 2; eval $(/usr/bin/osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{print "w="$3" h="$4}'); /tmp/click left $((w * 60 / 100 - w / 2)) $((h / 2 - h)); sleep 1; keys 'keystroke "k" using command down' 3; shot connect; keys 'keystroke "nfs://localhost/Users/Shared/drive"' 1; keys 'key code 36' 8; shot server; limit 25 sample $pid 1 2>/dev/null | grep -A60 -i netfs | head -40 | cut -c1-150; mount | grep -i nfs; sleep 15; shot server2; echo "window in front: $(osascript -e 'tell application "System Events" to get name of windows of process "Ridgeline"')"; defaults read $id servers; cat /tmp/l.txt; kill $pid; sleep 2; kill -9 $pid 2>/dev/null && echo "had to be stopped by force"
