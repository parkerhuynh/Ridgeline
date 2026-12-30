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
- **The mountain:** the Southern Alps, Fuji, the Matterhorn or Half Dome. Now and then an eagle glides past or a goat crosses the ridge.
- **Day on the ridge:** a climber crosses the mountain's edge over a day, a week or a month, with your events along the way, a headlamp after dark and a tent at the end. Click the climber for a closer look. A flag goes up on the summit when you reach Podium's weekly debate hours. The climber can be a line of light instead.
- **Your tasks:** morning fog covers the mountain until you finish the day's first task in Podium, and a shooting star follows each one.
- **Files on the tent:** drop files there and they wait, on the tent and in the notch, until you want them.
- **Podium:** days to your next tournament, debate hours this week and today's tasks. While Podium's timer runs, the sky takes on its focus colors, the widgets step aside and the ridge fills as you work.
- **Closet:** an outfit for today, or for tomorrow after 6 PM, picked by Closet's own rules. Point at it and press **Another** for a different one.
- **Now playing:** the small wave above the dock becomes a player when something is on. Click along the wave to jump.
- **Voice:** say "Hey Vantage" or press Control-Option-A. It answers, opens things, controls the Mac and takes notes, and Vantage doesn't have to be open. Quit Vantage if you use this, or both will answer.
- **Notch:** music, timer, mirror, scratchpad, Claude limits, tasks, file converter and links to your apps. Click it or press Control-Option-N. Settings > Notch picks what's in it and where. It also says when headphones connect, something is about to start or a download is coming in.
- **Lock screen clock:** appears after five minutes away, or from the menu, with widgets if you like. Font, weight, size, color, position and more are in Settings.
- **Dock:** what's pinned in Apple's Dock plus what's running, in one row. Rest the pointer on an app to see its windows, or right-click it to hide it, close its windows or quit it. Push the pointer to the bottom edge to bring the dock over your windows; it can also stay hidden until then. Downloads and Trash are at the end.
- **Folders:** the ones on your desktop become lamps, lit while something from the last day is inside.
- **Windows:** Rectangle's shortcuts for halves, corners, thirds and more, or drag a window to an edge. They're listed in Settings > Windows. While Rectangle is open, Ridgeline leaves windows to it. Command-Tab shows pictures of your windows.
- **Panels:** search everything, a clipboard shelf, notifications, nine app widgets, a control panel with sound for each app, and Mac health. See the shortcuts below.
- **Menu bar:** plain time that opens a calendar, and a dot that tucks icons away.
- **Focus:** while Podium's timer runs, the sites and apps you choose close as soon as they open. App lock asks for Touch ID or your password before an app shows.
- **Light and power:** lines at the screen's edges for volume and brightness, a glow for the charger and a low battery, and a warmer screen after sunset.
- **Small things:** mute the microphone in any call, lock the keys while you clean them, install apps straight from downloaded DMGs, hold Command-Q to quit, and copy links without their trackers.
- **Apple's widgets:** hidden while Ridgeline runs, and back when it quits. There's a switch in Settings.
- **Top bar:** the sky darkens softly behind Apple's menu bar, which is otherwise untouched.

Everything has a switch in Settings.

## Shortcuts

Hold Control and Option, then press:

| Key | Opens |
| --- | --- |
| Space | Search |
| N | Notch |
| A | Voice |
| S (hold) | Voice memo, into the notch's notes |
| V, then 1 to 5 | Clipboard shelf |
| W | App widgets |
| P | Control panel |
| H | Mac health |
| B | Notifications |
| M | Mute the microphone |
| Arrows, letters | Windows, listed in Settings > Windows |
| Nothing else, for a moment | Tool wheel. Point and let go. |

## Limits

- macOS doesn't let apps draw on its own lock screen. Ridgeline's clock is a full-screen picture that appears before it and doesn't lock the Mac. Apple's lock screen gets a matching picture but keeps its own clock.
- Spotify and Music show the song and can jump around in it. For browsers and other apps, macOS only says which app is making sound (macOS 14.2 or later), and pausing them needs Accessibility permission. So do **Close Windows** in the dock's menu and moving windows.
- macOS shows its widgets again when you click the wallpaper to move your windows aside. **Leave windows alone when I click the wallpaper**, in Settings, turns that click off.
- Changing the photo loses the clock behind the peak, the ridge and the skies, because those are made for this mountain.
- **Hide Apple's Dock** is off at first. Turning it off or quitting puts Apple's Dock back. If Ridgeline is ever force-quit while it's hidden, open Ridgeline and turn the setting off.

- The file converter covers pictures, sound, video, PDFs and text documents. A Word file becomes a PDF with a close, not exact, layout, and a PDF becomes a Word file with its words but not its layout. PowerPoint, Excel, Pages, Numbers, Keynote, ebooks and fonts aren't covered.
- Clock, notifications, notes and messages: Apple's clock can only shrink, not go away. Reading notifications, Notes and Messages needs Full Disk Access.
- Closing distracting sites works in Safari and in Chrome and its relatives, not in Firefox.

## Permissions

macOS asks for each one the first time something needs it, and Ridgeline works without the ones you refuse.

| Permission | For |
| --- | --- |
| Accessibility | Moving windows, the tool wheel, volume and brightness lines, cleaning mode, Command-Tab |
| Screen Recording | Pictures of windows |
| Full Disk Access | Notifications, and finding notes and messages |
| Microphone, Speech Recognition | Voice and memos |
| Camera | The mirror |
| System Audio Recording | Sound for each app |
| Bluetooth, Calendar, Desktop folder | Headphone batteries, events, lamp folders |

The download isn't signed with a paid Apple account, so macOS can ask for these again after an update.

## Updates

Ridgeline looks for a new version when it opens and every half hour, downloads it, checks it and puts it in when you quit. **Restart to Update** in the menu does it right away. While this repo is private, GitHub only shows it to someone signed in, so Settings > Updates takes a read-only token.

## Privacy

Podium's and Closet's files, notes, messages and notifications are only read, stay on this Mac and are never changed. The clipboard shelf skips passwords and is forgotten when Ridgeline quits. "Hey Vantage" is heard on the Mac itself. These go online:

- a city's location or name, to [Open-Meteo](https://open-meteo.com), for the weather and sunset
- the check for new versions, to GitHub
- a song's name and artist, to [LRCLIB](https://lrclib.net), if lyrics are on
- a question for the assistant, to Wikipedia, or to OpenRouter if you add your own key
- the natural voice and voice matching, downloaded once from GitHub if you turn them on

## Credits

Sound and video are converted by [FFmpeg](https://ffmpeg.org), under the LGPL 2.1; `.ci/ffmpeg.sh` builds it and its license is inside the app. The natural voice is [Kokoro](https://github.com/hexgrad/kokoro) and voice matching is [WeSpeaker](https://github.com/wenet-e2e/wespeaker), both run by [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx).

## Develop

To publish an update, write what changed in `NOTES.md`, raise the number in `VERSION` and push to `main`. `./build.sh` runs the checks and builds the app. `stylist.sh` copies Closet's outfit rules in again after they change. On a branch, GitHub also runs the app with made-up data; its pictures are on each run's page under **Artifacts**. Merge a branch to `main` rather than pushing there, so that check has happened.
