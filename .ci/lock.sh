#!/bin/bash
# Locks the Mac for real, so it has to come last: nothing can unlock it again.
. .ci/setup.sh
cat > /tmp/lock.swift <<'C'
import Foundation
typealias Lock = @convention(c) () -> Int32
print("locking: \(unsafeBitCast(dlsym(dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY), "SACLockScreenImmediate")!, to: Lock.self)())")
C
swiftc /tmp/lock.swift -o /tmp/lock; : > "$out/lock.txt"; log="$out/lock.txt"
defaults write $id sky Dusk; defaults write $id clockFont Rounded; start; /tmp/lock >> "$log"; sleep 7; shot latest-locked; stop locked
cat "$log" >> "$out/app.txt"; sed 's/^/APP /' "$log"; sips -Z 1400 -s format jpeg -s formatOptions 70 "$out/run-latest-locked.png" --out /tmp/one.jpg > /dev/null; echo "PIC run-latest-locked $(base64 -i /tmp/one.jpg | tr -d '\n')"
