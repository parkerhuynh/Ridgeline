#!/bin/bash
# Voice typing into TextEdit, and due dates from a made-up Gmail.
. .ci/setup.sh
cat > /tmp/gmail.py <<'P'
import datetime, re, socketserver
now = datetime.datetime.now(datetime.timezone.utc); soon = datetime.datetime.now() + datetime.timedelta(minutes=50); later = datetime.date.today() + datetime.timedelta(days=5)
mail = {5: ("History essay", "Ms. Lee", f"Your essay is due today at {soon:%-I:%M %p}."), 9: ("Permission slip", "Front office", f"Please hand it in by {later:%B %-d}."), 12: ("Lunch?", "Sam", "Tomorrow at noon?")}
class One(socketserver.StreamRequestHandler):
    def handle(self):
        say = lambda t: self.wfile.write(t if isinstance(t, bytes) else (t + "\r\n").encode())
        say("* OK ready")
        for line in self.rfile:
            tag, words = line.decode().strip().split(" ", 1); print(re.sub("LOGIN.*", "LOGIN", words), flush=True)
            if words.startswith("EXAMINE"): say("* OK [UIDVALIDITY 1] ok"); say("* OK [UIDNEXT 13] ok")
            if words.startswith("UID SEARCH"): say("* SEARCH 5 9 12")
            if words.startswith("UID FETCH"):
                for n in map(int, words.split()[2].split(",")):
                    s, who, text = mail[n]; body = f"Subject: {s}\r\nFrom: {who} <x@example.com>\r\nContent-Type: text/plain\r\n\r\n{text}\r\n".encode()
                    say(f"* {n} FETCH (X-GM-MSGID {1278455344230334865+n} UID {n} INTERNALDATE \"{now:%d-%b-%Y %H:%M:%S} +0000\" BODY[]<0> {{{len(body)}}}".encode() + b"\r\n" + body + b")\r\n")
            say(tag + " OK done")
socketserver.ThreadingTCPServer(("127.0.0.1", 9143), One).serve_forever()
P
python3 /tmp/gmail.py > /tmp/gmail.txt 2>&1 & server=$!; sleep 2
"$app" --test --mail 9143 >> "$log" 2>&1 & pid=$!; for i in 1 2 3 4 5 6 7 8; do sleep 2; screencapture -x "$out/run-reminder$i.png"; done; stop reminder
python3 -c 'import plistlib,subprocess,json,sys; d=plistlib.loads(subprocess.check_output(["defaults","export",sys.argv[1],"-"])); print("reminders said:", list(json.loads(d["dueKept"])["told"]))' $id >> "$log" 2>&1
start --mail 9143 --show Due; shot due; stop due
sed 's/^/mail: /' /tmp/gmail.txt >> "$log"; grep -qE "SELECT|STORE" /tmp/gmail.txt && echo "the mail SHOULD NOT be changed" >> "$log"
defaults read $id dueKept > /dev/null 2>&1 || echo "the mail WAS NOT read" >> "$log"
for page in Notch Voice; do start --show settings --page $page; shot "due-$page"; stop "$page"; done
start --show settings --find "Deadlines in my Gmail"; shot due-find; stop find
start --show gmail; sleep 5; shot due-connect; stop connect
# what keeping the list costs: seconds of processor in 30 seconds, off and on
for on in NO YES; do "$app" --test --mail 9143 -due $on >> "$log" 2>&1 & pid=$!; sleep 25; a=$(ps -o time= -p $pid); sleep 30; echo "cost due=$on: $a to $(ps -o time= -p $pid), $(ps -o rss= -p $pid) KB" >> "$log"; kill $pid; wait $pid 2>/dev/null; done; kill $server
echo -n "Hello." > /tmp/typed.txt; open -e /tmp/typed.txt; sleep 4; osascript -e 'tell application "System Events" to key code 125 using command down'
"$app" --test --show talk "um so I I think, uh, we should meet Tuesday" >> "$log" 2>&1 & pid=$!; sleep 2; osascript -e 'tell application "TextEdit" to activate'; sleep 12; shot talk; stop talk
osascript -e 'tell application "System Events" to keystroke "s" using command down'; sleep 2; said=$(cat /tmp/typed.txt); echo "typed: $said" >> "$log"; [ "$said" = "Hello. So I think we should meet Tuesday" ] || echo "the words WAS NOT typed as said" >> "$log"
# without a text box the words wait on the clipboard
pkill -x TextEdit; open -a Calculator; sleep 2; "$app" --test --show talk "keep this" >> "$log" 2>&1 & sleep 3; osascript -e 'tell application "Calculator" to activate'; sleep 7; screencapture -x "$out/run-talk-copied.png"; pkill -x Ridgeline
[ "$(pbpaste)" = "Keep this" ] || echo "the words WAS NOT copied" >> "$log"
# holding the key begins to listen, or asks for the microphone
cat > /tmp/hold.swift <<'C'
import CoreGraphics
import Foundation
for flags in [UInt64(0x80140), 0x100] {
    let e = CGEvent(keyboardEventSource: nil, virtualKey: 61, keyDown: flags != 0x100)!
    e.type = .flagsChanged; e.flags = CGEventFlags(rawValue: flags); e.post(tap: .cghidEventTap)
    if flags != 0x100 { sleep(2) }
}
C
swiftc /tmp/hold.swift -o /tmp/hold; start; /tmp/hold & sleep 1.2; shot talk-hold; sleep 2; shot talk-held; stop hold
