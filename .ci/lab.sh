defaults write $id dockIcons "See-through"; start; screencapture -x "$out/run-dock.png"; stop dock
start --show settings --page Dock; sleep 1; screencapture -x "$out/run-dockpage.png"; stop dockpage
defaults write $id dockExtras -bool false; start; screencapture -x "$out/run-notrash.png"; stop notrash; defaults delete $id dockExtras
true
