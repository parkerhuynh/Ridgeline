# Ridgeline

A live desktop for Mac, built around one mountain. Needs macOS 14 or later.

## Install

1. Download [Ridgeline.dmg](https://github.com/parkerhuynh/Ridgeline/releases/latest/download/Ridgeline.dmg) and drag Ridgeline to Applications. It needs an Apple silicon Mac.
2. Open it. macOS will say it can't check the app, because it isn't signed with a paid Apple developer account. Click **Done**.
3. Go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to Ridgeline. You do this once per download.

Everything is in the mountain icon in the menu bar.

To build it yourself instead, run `./build.sh` and copy `build/Ridgeline.app` to Applications. If `swift` is missing, run `xcode-select --install` first.

## What it does

- **Sky:** dawn, day, dusk and night follow the real sunrise and sunset. Snow falls when it's snowing where you are. Rain and storms roll in when it's raining. The moon has tonight's real phase. Aurora shows on the lock screen at night, or every night.
- **Day on the ridge:** a climber crosses the mountain's edge as the day passes, with your events along the way, a headlamp after dark and a tent where the day ends. A flag goes up on the summit when you reach Podium's weekly debate hours. The climber can be a line of light instead. Turn it on or off from the menu.
- **Podium:** days to your next tournament, debate hours this week and today's tasks. While Podium's timer runs, the sky takes on its focus colors, the widgets step aside and the ridge fills as you work.
- **Closet:** an outfit for today, or for tomorrow after 6 PM, picked by Closet's own rules. Point at it and press **Another** for a different one.
- **Now playing:** the small wave above the dock becomes a player when something is on. Click along the wave to jump. Otherwise it's Vantage's.
- **Lock screen clock:** appears after five minutes away, or from the menu. Font, weight, size, color, position and more are in Settings.
- **Dock and launcher:** what's pinned in Apple's Dock plus what's running. Push the pointer to the bottom edge to bring it over your windows. It can also stay hidden until then. Right-click an app to hide it, close its windows or quit it. Downloads and Trash are at the end; drag files onto the Trash to throw them away. Control-Option-Space opens the launcher.
- **Windows:** Rectangle's shortcuts for halves, corners, thirds and more, or drag a window to an edge. They're listed in Settings > Windows. While Rectangle is open, Ridgeline leaves windows to it.

- **Apple's widgets:** hidden while Ridgeline runs, and back when it quits. There's a switch in Settings.
- **Top bar:** the sky darkens softly behind Apple's menu bar, which is otherwise untouched.

## Limits

- macOS doesn't let apps draw on its own lock screen. Ridgeline's clock is a full-screen picture that appears before it and doesn't lock the Mac. Apple's lock screen gets a matching picture but keeps its own clock.
- Spotify and Music show the song and can jump around in it. For browsers and other apps, macOS only says which app is making sound (macOS 14.2 or later), and pausing them needs Accessibility permission. So do **Close Windows** in the dock's menu and moving windows.
- macOS shows its widgets again when you click the wallpaper to move your windows aside. **Leave windows alone when I click the wallpaper**, in Settings, turns that click off.
- Changing the photo loses the clock behind the peak, the ridge and the skies, because those are made for this mountain.
- **Hide Apple's Dock** is off at first. Turning it off or quitting puts Apple's Dock back. If Ridgeline is ever force-quit while it's hidden, open Ridgeline and turn the setting off.

## Updates

Ridgeline looks for a new version when it opens and every half hour, downloads it, checks it and puts it in when you quit. **Restart to Update** in the menu does it right away. While this repo is private, GitHub only shows it to someone signed in, so Settings > Updates takes a read-only token.

## Privacy

Podium's and Closet's files are read and never changed. The only things that go online are a city's location or name, to [Open-Meteo](https://open-meteo.com) for the weather and sunset, and the check for new versions on GitHub.

## Develop

To publish an update, write what changed in `NOTES.md`, raise the number in `VERSION` and push to `main`. `./build.sh` runs the checks and builds the app. `stylist.sh` copies Closet's outfit rules in again after they change. GitHub builds every push and runs the app with made-up data; its pictures are on each run's page under **Artifacts**.
