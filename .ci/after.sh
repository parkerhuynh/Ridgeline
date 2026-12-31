#!/bin/bash
# What came with 0.6: the pull-down timer, Claude's questions, shortcuts while Command is held, parking, notes for apps, clearing Downloads, dimming, and the real world on the mountain.
. .ci/setup.sh
late() { start "$@"; sleep 4; } # for what opens a while after the app does
keys() { osascript -e "tell application \"System Events\" to $1" 2>> "$log"; sleep "${2:-1}"; }
defaults write $id sky Night; defaults write $id snow Never; defaults write $id rain Never; defaults write $id city "San Francisco"; defaults write $id toured -bool true
pkill -x TextEdit; pkill -x Calculator; pkill -x "System Settings"; /tmp/click move 0 -600
start --show arrive; for n in 1 2 3; do shot after-arrive$n; done; stop arrive
start; for x in -420 -210 0 210 420; do /tmp/click move $x -640; sleep 0.8; shot "after-stars$x"; done; stop stars
defaults write $id sky Dusk; start --light 0.35; shot after-light1; stop light; start --light 0.9; shot after-light2; stop light2
defaults write $id sky Night; defaults write $id snow Always; start --wind 0.9; shot after-wind; stop wind; defaults write $id snow Never
late --show flare; shot after-embers; stop embers
start --show pull; shot after-pull; sleep 3; shot after-timer; stop pull
echo "one" > /tmp/note.txt; open -e /tmp/note.txt; sleep 3
late --show hold; open -a TextEdit; shot after-hold; stop hold
defaults write $id dim -bool true; start; open -a TextEdit; sleep 1; shot after-dim; stop dim; defaults write $id dim -bool false
late --show park; shot after-park; osascript -e "tell application id \"$id\" to quit" 2>> "$log"; sleep 3
echo "TextEdit after quitting: $(osascript -e 'tell application "System Events" to get position of window 1 of process "TextEdit"' 2>&1 | tee /tmp/at.txt)" >> "$log"; [ "$(cut -d, -f1 /tmp/at.txt)" -lt 900 ] || echo "a parked window DID NOT come back" >> "$log"
start; open -a TextEdit; keys 'key code 6 using {control down, option down}' 2; keys 'keystroke "Ask about the second page"'; shot after-sticky; stop sticky; pkill -x TextEdit
for n in 1 2 3; do echo "file $n" > ~/Downloads/sweep$n.txt; done; cp Resources/mountain.jpg ~/Downloads/sweep.jpg
late --show "Clear out Downloads"; sleep 2; shot after-sweep; keys 'key code 123' 2; echo "after one key: $(ls ~/Downloads | tr '\n' ' ')" >> "$log"; keys 'keystroke "z" using command down' 2; echo "after undoing: $(ls ~/Downloads | tr '\n' ' ')" >> "$log"; stop sweep
late --show "Short tour"; shot after-tour; keys 'key code 124' 2; shot after-tour2; stop tour
start --show Notes; shot after-notch; stop notch
late --show "Report a bug"; sleep 2; shot after-report; keys 'keystroke "The moon is square"'; keys 'key code 36' 8; ls ~/Downloads | grep -q "Ridgeline report" && echo "a report was saved" >> "$log" || echo "a report WAS NOT saved" >> "$log"
unzip -p ~/Downloads/Ridgeline\ report*.zip '*report.txt' | head -40 >> "$log"; stop report
# Claude Code's question, from the script it runs
echo '{"theme":"dark","hooks":{"Stop":[{"hooks":[{"type":"command","command":"true"}]}]}}' > /tmp/had.json; mkdir -p ~/.claude; cp /tmp/had.json ~/.claude/settings.json
late --show claude; hook="$support/Ridgeline/claude-ask.sh"
echo '{"hook_event_name":"PermissionRequest","cwd":"/tmp/ridgeline","tool_name":"Bash","tool_input":{"command":"npm test","description":"Run the tests"}}' | "$hook" > /tmp/answer.txt & asked=$!
sleep 3; shot after-claude; kill -0 $asked && echo "Claude waits for an answer" >> "$log"
w=$(osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{print $3" "$4}'); h=${w#* }; w=${w% *}; /tmp/click left -195 $((171 - h)); shot after-allowed
sleep 1; kill $asked 2>/dev/null; echo "answer: $(cat /tmp/answer.txt)" >> "$log"; grep -q allow /tmp/answer.txt || echo "the answer WAS NOT passed on" >> "$log"
echo '{"hook_event_name":"Stop","cwd":"/tmp/ridgeline","last_assistant_message":"All the tests pass."}' | "$hook" finished; sleep 2; shot after-finished; stop claude
echo '{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls"}}' | "$hook" > /tmp/answer.txt; echo "with Ridgeline closed it says: [$(cat /tmp/answer.txt)]" >> "$log"
cat ~/.claude/settings.json | tr -d '\n ' >> "$log"; echo >> "$log"
for page in Windows Tools Sky; do start --show settings --page "$page"; shot "after-settings-$page"; stop settings; done
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i ridgeline | while read f; do head -c 9000 "$HOME/Library/Logs/DiagnosticReports/$f" >> "$out/crash.txt"; done
for f in "$out"/run-after*.png; do sips -Z 1100 "$f" >/dev/null; done; true
