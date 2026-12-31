#!/bin/bash
# Sending from the phone: the page, the code it needs, what moves on the screen, and what lands on the desktop.
. .ci/setup.sh
desk=$HOME/Desktop
up() { for n in $(seq 40); do curl -s -m 1 -o /dev/null http://127.0.0.1:47620/ && break; sleep 1; done; sleep 2; } # a slow test Mac takes longer to open the app
defaults write $id sky Night; defaults write $id snow Never; defaults write $id rain Never; defaults write $id toured -bool true; defaults write $id lastVersion "$(cat VERSION)"; defaults write $id phoneCode testcode
at=http://127.0.0.1:47620
say() { curl -s -m 20 -o /tmp/said -w '%{http_code}' -X POST -H "X-Key: ${key:-testcode}" "$@"; }
want() { [ "$2" = "$3" ] && echo "phone $1: ok" >> "$log" || echo "phone $1 DID NOT work: $2, not $3" >> "$log"; }
defaults write $id phoneSync -bool false; start --show Phone; for n in $(seq 40); do /tmp/click wallpaper > /dev/null 2>&1 && break; sleep 1; done; sleep 4; shot phone-off; want "off" "$(curl -s -m 3 -o /dev/null -w '%{http_code}' $at/)" 000; stop phone-off
defaults write $id phoneSync -bool true; defaults write $id phoneSeen -bool false; start --show Phone; up; shot phone-code
curl -s -m 5 $at/ | cmp -s - Resources/phone.html && echo "phone page: ok" >> "$log" || echo "the phone's page DID NOT come" >> "$log"
want "wrong code" "$(key=wrong say --data-binary @Resources/mountain.jpg -H 'X-Name: evil.jpg' "$at/drop?x=0.5&y=0.5")" 403
want "hello" "$(say $at/hello)" 200; cat /tmp/said >> "$log"; echo >> "$log"
/tmp/click move 0 -300; sleep 2; sips -Z 480 Resources/mountain.jpg --out /tmp/small.jpg > /dev/null
want "hold" "$(say --data-binary @/tmp/small.jpg "$at/hold?x=0.3&y=1")" 200
for n in 1 2 3 4 5 6 7 8; do say "$at/move?x=0.3$n&y=0.$((9 - n / 2))" > /dev/null; sleep 0.05; done; shot phone-air
say "$at/let?x=0.4&y=0.5" > /dev/null
want "photo" "$(say --data-binary @Resources/mountain.jpg -H 'X-Name: Peak%201.jpg' "$at/drop?x=0.4&y=0.5&last=0")" 200; sleep 1; shot phone-between
want "second" "$(say --data-binary @Resources/mountain.jpg -H 'X-Name: Peak%201.jpg' "$at/drop?x=0.4&y=0.5&last=1")" 200; sleep 2; shot phone-landed
cmp -s Resources/mountain.jpg "$desk/Peak 1.jpg" && cmp -s Resources/mountain.jpg "$desk/Peak 1 2.jpg" || echo "photos from the phone DID NOT arrive whole: $(ls "$desk")" >> "$log"
want "place" "$(osascript -e 'tell application "Finder" to get desktop position of item "Peak 1.jpg" of desktop' 2>&1)" "$(osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{printf "%d, %d", $3*0.4, $4*0.5}')"
want "link" "$(say -d 'https://example.com/a?b=1' "$at/words?x=0.6&y=0.4")" 200; sleep 1.5; shot phone-link; grep -q 'https://example.com/a?b=1' "$desk/example.com.webloc" || echo "a link from the phone WAS NOT saved" >> "$log"
want "note" "$(say -d 'two words' "$at/words?x=0.6&y=0.6")" 200; [ "$(cat "$desk/Note from phone.txt")" = "two words" ] || echo "a note from the phone WAS NOT saved" >> "$log"
want "odd name" "$(say -d x -H 'X-Name: ..%2F..%2Fevil.sh' "$at/drop")" 200; [ -e "$HOME/evil.sh" ] && echo "a file outside the desktop SHOULD NOT be made" >> "$log"
xattr -p com.apple.quarantine "$desk"/*evil.sh >> "$log" 2>&1 || echo "a script from the phone WAS NOT marked" >> "$log"
# a phone that goes away in the middle leaves nothing behind
say --data-binary @/tmp/small.jpg "$at/hold?x=0.5&y=0.5" > /dev/null; mkfile 200m /tmp/big
curl -s -m 1 --limit-rate 1m -X POST -H "X-Key: testcode" -H "X-Name: half.mov" --data-binary @/tmp/big "$at/drop" > /dev/null; sleep 2; shot phone-cut
[ -e "$desk/half.mov" ] && echo "half a file SHOULD NOT be kept" >> "$log"
want "leftovers" "$(ls "$(getconf DARWIN_USER_TEMP_DIR)" | grep -c '^phone-')" 0
want "a big file" "$(say -T /tmp/big -H 'X-Name: big.mov' "$at/drop?x=0.2&y=0.2")" 200; cmp -s /tmp/big "$desk/big.mov" || echo "a big file DID NOT arrive whole" >> "$log"
stop phone; start --show Phone; up; shot phone-seen; stop phone-seen
defaults write $id phoneSync -bool false
