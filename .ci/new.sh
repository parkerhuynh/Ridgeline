#!/bin/bash
# What came with 0.5: the new notch panels, the sheets, the edge, special days and the new conversions.
. .ci/setup.sh
defaults write $id sky Night; defaults write $id snow Never; defaults write $id rain Never; defaults write $id city "San Francisco"
defaults write $id scoreLeagues "NBA,NFL,NHL,Premier League"; defaults write $id notchLeft Weather; defaults write $id notchRight Processor
echo "Bring the red folder" | pbcopy; touch ~/Desktop/flow.txt ~/Desktop/case.txt ~/Desktop/Briefs
for one in Updates Scores Wi-Fi Phone Translate capture drop side "Emoji and symbols" "What opens with my Mac" "Uninstall an app"; do start --show "$one"; sleep 3; shot "new-$(echo ${one} | tr -d ' ')"; stop "$one"; done
start; shot new-closed; stop closed
# the still picture of each day too, since the windows below cover some of it
for one in "$out"/Day*.png; do cp "$one" "$out/run-$(basename "$one" | tr -d " ")"; done
pkill -x TextEdit; pkill -x "System Settings"; pkill -x Calculator; sleep 1; /tmp/click move 0 -600
for day in "Lunar New Year" "Halloween" "Christmas" "Valentine's Day" "Spring" "Thanksgiving"; do [ "$day" = Spring ] && defaults write $id sky Day; start --season "$day"; shot "day-${day%% *}"; stop "$day"; done
defaults write $id sky Night
# Emoji by keyboard into a real app, then a snippet.
defaults write $id snippetList -data "$(printf '[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","short":";hi","long":"Hello there"}]' | xxd -p | tr -d '\n')"
echo "Typed: " > /tmp/type.txt; open -e /tmp/type.txt; sleep 3; start; osascript -e 'tell application "TextEdit" to activate' -e 'delay 1' -e 'tell application "System Events" to key code 125 using command down' -e 'tell application "System Events" to key code 49 using {control down, command down}' -e 'delay 2' -e 'tell application "System Events" to keystroke "rocket"' -e 'delay 1' -e 'tell application "System Events" to key code 36' -e 'delay 1.5' -e 'tell application "System Events" to keystroke " ;hi"' -e 'delay 1' 2>> "$log"; shot new-typed
echo "typed: $(osascript -e 'tell application "TextEdit" to get text of front document' 2>&1 | tr '\n' ' ')" >> "$log"; stop typing; osascript -e 'tell application "TextEdit" to close every document saving no' 2>> "$log"
python3 - <<'P'
import zipfile
z=zipfile.ZipFile("/tmp/Scores.xlsx","w"); m='xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
z.writestr("xl/sharedStrings.xml",f'<sst {m}><si><t>Round</t></si><si><t>When</t></si></sst>'); z.writestr("xl/styles.xml",f'<styleSheet {m}><cellXfs><xf numFmtId="0"/><xf numFmtId="14"/></cellXfs></styleSheet>')
z.writestr("xl/worksheets/sheet1.xml",f'<worksheet {m}><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row><row r="2"><c r="A2"><v>3</v></c><c r="B2" s="1"><v>46386</v></c></row></sheetData></worksheet>'); z.close()
z=zipfile.ZipFile("/tmp/Book.epub","w"); z.writestr("mimetype","application/epub+zip"); z.writestr("META-INF/container.xml",'<container><rootfiles><rootfile full-path="OEBPS/a.opf"/></rootfiles></container>')
z.writestr("OEBPS/a.opf",'<package><manifest><item id="one" href="b.xhtml"/><item id="two" href="a.xhtml"/></manifest><spine><itemref idref="one"/><itemref idref="two"/></spine></package>')
for n,t in (("b","First chapter"),("a","Second chapter")): z.writestr(f"OEBPS/{n}.xhtml",f"<html><body><h1>{t}</h1><p>Words.</p></body></html>")
z.close()
P
cp /System/Library/Fonts/Supplemental/Arial.ttf /tmp/Letters.ttf
for one in "csv Scores.xlsx" "json Scores.xlsx" "pdf Book.epub" "txt Book.epub" "woff Letters.ttf"; do start --show convert ${one% *} "/tmp/${one#* }"; kill $pid; wait $pid 2>/dev/null; done
{ echo "sheet: $(tr '\n' '|' < /tmp/Scores.csv)"; tr -d '\n' < /tmp/Scores.json; echo; echo "book: $(tr '\n' ' ' < /tmp/Book.txt)"; ls -l /tmp/Book.pdf /tmp/Letters.*; } >> "$log" 2>&1
# Live captions for the sound file run.sh made. Without Apple's speech model on the Mac, only the picture is missing words.
start --show captions /tmp/files/voice.aiff; shot captions; stop captions
for page in Sky Notch Tools Dock; do start --show settings --page "$page"; shot "settings-$page"; stop settings; done
defaults delete $id notchLeft; defaults delete $id notchRight
