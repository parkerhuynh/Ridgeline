
shot() { echo "APP $(date +%T) picture $1"; screencapture -x "$out/run-$1.png" & local p=$!; for i in $(seq 20); do kill -0 $p 2>/dev/null || return 0; sleep 1; done; kill $p; }
( sleep 480; echo "APP TIME IS UP"; cat "$log"; pkill -f "Ridgeline --test"; pkill -f /tmp/chrome ) 3>&- &
lim() { perl -e 'alarm shift; exec @ARGV' "$@"; }
exec 3>> "$log"
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --version >&3
(brew install --quiet switchaudio-osx; brew install --cask blackhole-2ch) > /tmp/brew.txt 2>&1 & b=$!; for i in $(seq 40); do kill -0 $b 2>/dev/null || break; sleep 5; done; tail -2 /tmp/brew.txt >&3
echo "APP $(date +%T) brew done"; sudo killall coreaudiod; sleep 4; lim 10 SwitchAudioSource -t output -s "BlackHole 2ch" >&3 2>&1
mkdir -p /tmp/w; cat > /tmp/w/tone.html <<'H'
<title>(3) Lofi beats - Localhost</title><script>const c=new AudioContext(),o=c.createOscillator();o.connect(c.destination);o.start()</script>
H
echo '<title>Quiet page</title>' > /tmp/w/quiet.html
(cd /tmp/w && python3 -m http.server 8123 >/dev/null 2>&1 3>&- &) ; sleep 1
db="/Library/Application Support/com.apple.TCC/TCC.db"; udb="$HOME$db"
for d in "$db" "$udb"; do for c in "$id:0" /bin/bash:1 /usr/bin/osascript:1; do
 sudo sqlite3 "$d" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier_type,indirect_object_identifier,flags) VALUES ('kTCCServiceAppleEvents','${c%:*}',${c#*:},2,4,1,0,'com.google.Chrome',0)" >&3 2>&1; done; done
axs() { sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier,flags) VALUES ('kTCCServiceAccessibility','$id',0,$1,4,1,'UNUSED',0)" >&3 2>&1; sudo killall tccd; sleep 2; }
echo "APP $(date +%T) permissions"; for d in "$db" "$udb"; do for k in Microphone AudioCapture SpeechRecognition Calendar Reminders ScreenCapture; do sudo sqlite3 "$d" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier,flags) VALUES ('kTCCService$k','$id',0,2,4,1,'UNUSED',0)" >&3 2>&1; done; done; axs 2
chrome() { "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --no-first-run --no-default-browser-check --autoplay-policy=no-user-gesture-required --force-renderer-accessibility=basic --user-data-dir=/tmp/chrome "$@" > /dev/null 2>&1 3>&- & chromepid=$!; sleep 12; }
go() { lim 20 open -n --stderr /tmp/err --stdout /tmp/err build/Ridgeline.app --args --test "$@"; sleep 26; pid=$(pgrep -f 'Ridgeline --test' | head -1); }
end() { kill -0 $pid && echo "$1: still running" >&3; ps -o %cpu=,rss= -p $pid >&3; cat /tmp/err >&3; rm -f /tmp/err; kill $pid; sleep 2; }
# a YouTube page beside a tone from another tab: Chrome's speaker mark has to win
chrome "https://www.youtube.com/watch?v=jNQXAC9IVRw" http://localhost:8123/tone.html http://localhost:8123/quiet.html
shot chrome
cat > /tmp/ask.applescript <<'A'
set t to character id 9
set n to character id 10
set out to ""
tell application id "com.google.Chrome"
 try
  repeat with w in windows
   set hits to (every tab of w whose «class CrAu» is true)
   if hits is not {} then set out to out & "audible" & t & (URL of item 1 of hits) & t & (title of item 1 of hits) & n
  end repeat
 on error e
  set out to out & "no property: " & e & n
 end try
 repeat with w in windows
  if mode of w is not "incognito" then
   set names to title of every tab of w
   set links to URL of every tab of w
   set a to active tab index of w
   repeat with i from 1 to count names
    set out to out & (i = a) & t & (item i of links) & t & (item i of names) & n
   end repeat
  end if
 end repeat
end tell
return out
A

cat > /tmp/ax.swift <<'S'
import AppKit
let app = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.google.Chrome" }!
print("trusted", AXIsProcessTrusted())
func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: AnyObject?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
var n = 0
func walk(_ e: AXUIElement, _ d: Int) {
    n += 1; let role = get(e, "AXRole") as? String ?? "?"
    print(String(repeating: " ", count: d) + role, "|", get(e, "AXTitle") as? String ?? "", "|", get(e, "AXDescription") as? String ?? "", "|", get(e, "AXValue").map { "\($0)".prefix(30) } ?? "")
    if role == "AXWebArea" || d > 14 { return }
    for c in get(e, "AXChildren") as? [AXUIElement] ?? [] { walk(c, d + 1) }
}
for w in get(AXUIElementCreateApplication(app.processIdentifier), "AXWindows") as? [AXUIElement] ?? [] { walk(w, 0) }
print(n)
S

go; shot tone; /tmp/click move 0 -$((768-5)); lim 60 swift /tmp/ax.swift 2>&1 | grep -iE "trusted|radio|tab|audio" | head -30 >&3; end tone
# the sound still comes from the tone, but without Accessibility it has to guess, and YouTube is the better guess
axs 0
go; shot tube; end tube
go --show Now; shot tubeopen; end tubeopen
go --show "Control panel"; shot tubecontrols; end tubecontrols
curl -m 20 -sL -A "Mozilla/5.0" https://www.youtube.com/ | grep -oE '<link rel="(shortcut )?icon"[^>]*>' | head -5 >&3
kill $chromepid; true
