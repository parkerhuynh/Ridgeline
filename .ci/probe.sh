exec > probe.txt 2>&1
sw_vers; "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --version
brew install --quiet blackhole-2ch switchaudio-osx > /dev/null 2>&1; sudo killall coreaudiod; sleep 3; SwitchAudioSource -a; SwitchAudioSource -s "BlackHole 2ch"
mkdir -p /tmp/w; cat > /tmp/w/tone.html <<'H'
<title>(3) Lofi beats - YouTube</title><script>const c=new AudioContext(),o=c.createOscillator();o.connect(c.destination);o.start()</script>
H
echo '<title>Quiet page - YouTube</title>' > /tmp/w/quiet.html
(cd /tmp/w && python3 -m http.server 8123 >/dev/null 2>&1 &) ; sleep 1
open -na "Google Chrome" --args --no-first-run --no-default-browser-check --autoplay-policy=no-user-gesture-required --user-data-dir=/tmp/chrome http://localhost:8123/quiet.html http://localhost:8123/tone.html http://localhost:8123/quiet.html https://www.youtube.com/watch?v=jNQXAC9IVRw
sleep 14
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
time osascript /tmp/ask.applescript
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
swift /tmp/ax.swift
curl -sL -A "Mozilla/5.0" https://www.youtube.com/ | grep -oE '<link rel="(shortcut )?icon"[^>]*>' | head; curl -sIL https://www.youtube.com/favicon.ico | grep -iE "^HTTP|content"
screencapture -x out/run-chrome.png
