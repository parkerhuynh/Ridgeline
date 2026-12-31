#!/bin/bash
# What came with 0.7.0: tabs, the list with its folders and columns, Recents, and Dropbox in the sidebar.
. .ci/setup.sh
keys() { osascript -e "tell application \"System Events\" to $1" 2>> "$log"; sleep "${2:-1}"; }
defaults write $id sky Night; defaults write $id snow Never; defaults write $id rain Never; defaults write $id filesLook Icons
f=/tmp/files3; rm -rf $f /tmp/box; mkdir -p "$f/Trips/Alps" $f/Music "/tmp/box/Dropbox/Debate files" "$HOME/.dropbox"; cp Resources/mountain.jpg $f/Peak.jpg; echo hello > $f/notes.txt; echo "a,b" > $f/list.csv; echo day > "$f/Trips/packing.txt"; echo hut > "$f/Trips/Alps/huts.txt"; echo plan > "/tmp/box/Dropbox/plan.txt"
echo '{"personal":{"path":"/tmp/box/Dropbox"}}' > "$HOME/.dropbox/info.json"
# something for Recents to find, on a Mac whose Spotlight may be off
sudo mdutil -i on / >> "$log" 2>&1; mkdir -p "$HOME/Documents/Cards"; for n in Uniqueness Links Impacts; do echo "$n" > "$HOME/Documents/Cards/$n.txt"; open -a TextEdit "$HOME/Documents/Cards/$n.txt"; sleep 1; done; sleep 5; pkill -x TextEdit
start --show files $f; keys "keystroke \"f\" using {command down, shift down}" 4; shot finder-recents-icons; keys "keystroke \"[\" using command down" 2; shot finder-icons
keys 'keystroke "2" using command down' 2; keys 'keystroke "trips"'; keys 'key code 124' 2; keys 'key code 125'; keys 'key code 124' 2; shot finder-list
# what's picked is inside a folder that's open in the list, and that's where its copy goes
keys 'keystroke "packing"' 2; keys 'keystroke "d" using command down' 2; echo "after duplicating in an open folder: $(ls $f/Trips | tr '\n' ' ')" >> "$log"; [ -e "$f/Trips/packing copy.txt" ] || echo "a copy in an open folder WAS NOT made" >> "$log"
keys 'keystroke "packing copy"' 2; keys 'key code 36'; keys 'keystroke "bags"'; keys 'key code 36' 2; [ -e "$f/Trips/bags.txt" ] || echo "a file in an open folder WAS NOT renamed: $(ls $f/Trips | tr '\n' ' ')" >> "$log"
keys 'keystroke "1" using command down' 2; keys 'key code 51 using command down' 2; [ -e "$f/Trips/bags.txt" ] || echo "a file out of sight went to the Trash and SHOULD NOT" >> "$log"
keys 'keystroke "2" using command down'; keys 'keystroke "t" using command down' 4; shot finder-recents
open /tmp/box/Dropbox; sleep 5; shot finder-dropbox
tabs() { osascript -e 'tell application "System Events" to tell (first process whose name is "Ridgeline") to get name of windows' 2>&1; }
echo "in Dropbox: $(tabs)" >> "$log"; keys 'key code 48 using control down' 2; echo "after Control Tab: $(tabs)" >> "$log"; keys 'keystroke "[" using {command down, shift down}' 2; echo "and back: $(tabs)" >> "$log"
keys 'keystroke "w" using command down' 2; echo "after closing a tab: $(tabs)" >> "$log"; shot finder-closed
keys 'keystroke "h" using {command down, shift down}' 2; keys 'keystroke "f" using command down'; keys 'keystroke "uniq"' 4; shot finder-search; stop finder
# columns, and color tags that Apple's Finder reads too
cat > /tmp/tag.swift <<'C'
import Foundation
let file = NSURL(fileURLWithPath: CommandLine.arguments[1]); var names: AnyObject?
if CommandLine.arguments.count > 2 { try! file.setResourceValue(Array(CommandLine.arguments.dropFirst(2)), forKey: .tagNamesKey) }
try? file.getResourceValue(&names, forKey: .tagNamesKey); print((names as? [String] ?? []).joined(separator: ","))
C
swiftc /tmp/tag.swift -o /tmp/tag; /tmp/tag $f/Peak.jpg Red Blue > /dev/null; /tmp/tag $f/Trips Green > /dev/null; /tmp/tag $f/notes.txt Yellow > /dev/null; /tmp/tag "$HOME/Documents/Cards/Links.txt" Red > /dev/null
start --show files $f; keys 'keystroke "2" using command down' 2; keys 'keystroke "peak"' 2; shot finder-tags
eval $(osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{print "w="$3" h="$4}')
/tmp/click left $((29 - w / 2)) $((489 - h)); sleep 4; shot finder-red; keys 'keystroke "[" using command down' 2
keys 'keystroke "3" using command down' 2; keys 'keystroke "trips"' 2; keys 'key code 124' 2; keys 'key code 124' 2; shot finder-columns
keys 'keystroke "n" using {command down, shift down}' 2; keys 'keystroke "Swiss"'; keys 'key code 36' 2; [ -d "$f/Trips/Alps/Swiss" ] || echo "a folder in the last column WAS NOT made: $(find $f | tr '\n' ' ')" >> "$log"; shot finder-columns-new
keys 'key code 126 using command down' 2; keys 'keystroke "bags"' 2; shot finder-columns-file
keys 'key code 123' 2; keys 'keystroke "peak"' 2; shot finder-columns-picture; keys 'keystroke "1" using command down' 2; shot finder-tag-icons; stop columns
# a photo: the editor, a turned and smaller copy, and one without its background
animal=$(find "/Library/User Pictures" /System/Library -iname "*.heic" -path "*Animals*" 2>/dev/null | head -1); echo "photo: $animal" >> "$log"; rm -rf /tmp/photos; mkdir /tmp/photos; sips -s format jpeg -Z 1200 "$animal" --out /tmp/photos/Bird.jpg > /dev/null 2>> "$log"; [ -e /tmp/photos/Bird.jpg ] || cp Resources/mountain.jpg /tmp/photos/Bird.jpg
menu() { /tmp/click right $((285 - w / 2)) $((133 - h)); sleep 1; [ -n "$2" ] && shot "$2"; keys "keystroke \"$1\""; keys 'key code 36' 4; }
start --show files /tmp/photos; keys 'keystroke "2" using command down' 2; menu "edit photo" photo-menu; shot photo-editor; keys 'keystroke "r" using command down' 3
/tmp/click drag 512 73 512 204; sleep 1; /tmp/click left $((362 - w / 2)) $((659 - h)); keys 'keystroke "a" using command down'; keys 'keystroke "600"' 2; shot photo-crop; keys 'keystroke "s" using command down' 5
sips -g pixelWidth -g pixelHeight "/tmp/photos/Bird copy.jpg" 2>&1 | tr '\n' ' ' | grep -E "Width: 600 .*Height: 4[0-9][0-9]" >> "$log" || echo "an edited photo WAS NOT saved smaller: $(sips -g pixelWidth -g pixelHeight /tmp/photos/*.jpg | tr '\n' ' ')" >> "$log"
used() { echo "$1: $(ps -axo pcpu,rss,comm | grep "Ridgeline$" | tr '\n' ' ')" >> "$log"; }; used "after the editor"
menu "remove back"; sleep 12; sips -g hasAlpha "/tmp/photos/Bird copy.png" 2>&1 | grep "yes" >> "$log" || echo "a background WAS NOT removed: $(ls /tmp/photos | tr '\n' ' ')" >> "$log"; used "after a background"; keys 'keystroke "1" using command down' 2; shot photo-saved
keys 'keystroke "z" using command down' 3; [ -e "/tmp/photos/Bird copy.png" ] && echo "undoing a background WAS NOT done" >> "$log"; sleep 15; used "a while later"; stop photo
