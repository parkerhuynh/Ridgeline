# Ridgeline

A live desktop for Mac, built around one mountain. Needs macOS 14 or later.

## Install

1. Download [Ridgeline.dmg](https://github.com/parkerhuynh/Ridgeline/releases/latest/download/Ridgeline.dmg) and drag Ridgeline to Applications. It needs an Apple silicon Mac.
2. Open it. macOS will say it can't check the app, because it isn't signed with a paid Apple developer account. Click **Done**.
3. Go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to Ridgeline. You do this once per download.
4. Ridgeline opens the settings page for each permission it uses, one after the other, with a card that says what to switch on. Skip any you don't want.

Everything is in the mountain icon in the menu bar. Hide the icon in Settings > Menu Bar, and right-click the notch for the same menu. After each update, What's new shows once.

To build it yourself instead, run `./build.sh` and copy `build/Ridgeline.app` to Applications. If `swift` is missing, run `xcode-select --install` first.

## What it does

- **Sky:** dawn, day, dusk and night follow the real sunrise and sunset. Snow falls when it's snowing where you are. Rain and storms roll in when it's raining. The moon has tonight's real phase. Aurora shows on the lock screen at night, or every night.
- **The mountain:** the Southern Alps, Fuji, the Matterhorn or Half Dome. Now and then an eagle glides past or a goat crosses the ridge.
- **Day on the ridge:** a climber crosses the mountain's edge over a day, a week or a month, with your events along the way, a headlamp after dark and a tent at the end. The climber dresses and leans for the weather outside. A campfire burns in front of the tent. Click the climber for a closer look, where they rest on a rock, and again to get an answer. A flag goes up on the summit when you reach Podium's weekly debate hours. The climber can be a line of light instead.
- **Camp:** click the climber to see camp up close. A dog lives there (pick its breed, coat and name; click it to pet it, or click the snow to throw a stick). Snowballs, footprints, the season outside, a fox, an owl or a deer after dark, and a hammock, telescope, radio and string lights. In a storm everyone waits in the tent. Pick the climber's jacket, pack and hat, or let them follow the season.
- **The real world outside:** tonight's real stars from where you are, with a constellation's name when you point at it. Sunset climbs to the summit and warms the panels. The snow, flag, flames and smoke blow with the real wind. The campfire is your battery, and the view flies up the mountain when you unlock.
- **Your tasks:** a shooting star follows each one you finish in Podium.
- **Now and then:** morning fog for the first 15 minutes you use the Mac each day, and the mountain dresses up for ten special days, from lanterns at Lunar New Year to bats at Halloween.
- **More in the notch:** updates for your other apps, translation, scores, a Wi-Fi doctor, sending things to your phone, answering messages, and one line before it rains. Drag a file up to keep, convert or AirDrop it.
- **From your iPhone:** drag photos, files and links onto the Mac with a finger. Press **Show the Code** in Settings > Notch, or **Connect** in the notch's Phone panel, and scan it with your iPhone's camera. The page that opens shows a small Mac: drag what you picked onto it, and it moves on the real screen until you let go. No app and no account.
- **Emoji and symbols:** Control Command Space, in place of Apple's.
- **Folders at the edge:** rest the pointer at the middle of the left edge.
- **Apps:** what opens with your Mac, smart sleep for ones you aren't using, and an uninstaller that finds what's left behind.
- **Files on the tent:** drop files there and they wait, on the tent and in the notch, until you want them.
- **Podium:** days to your next tournament, debate hours this week and today's tasks. While Podium's timer runs, an aurora hangs over the mountain, the widgets step aside and the ridge fills as you work.
- **Widgets:** put any of 23 kinds on the desktop: time, weather, checklists, photos, your own words, buttons for apps and folders, messages, a website or one part of it, and more. Drag one to move it. Control-Option-W, or right-click one, to add widgets and change each one's size, colors, font, background and contents.
- **Closet:** an outfit for today, or for tomorrow after 6 PM, picked by Closet's own rules. Point at it and press **Another** for a different one.
- **Now playing:** the small wave above the dock becomes a player when something is on. Click along the wave to jump.
- **Voice:** say "Hey Vantage" or press Control-Option-A. It answers, opens things, controls the Mac and takes notes, and Vantage doesn't have to be open. Teach it your voice in Settings > Voice and it only answers you. Quit Vantage if you use this, or both will answer.
- **Live captions:** Control-Option-O puts words on the screen for any video, class or call, worked out on this Mac and never kept. Point at them to pick the languages, translate, or listen to the room instead. Drag them anywhere.
- **Voice typing:** hold Right Option in any app, talk and let go. The words land where your cursor is, without the ums. Say "new line" or "scratch that" along the way. Settings > Voice changes the key.
- **Due dates:** a list in the notch of what's due in the next 30 days, from your calendar and, if you connect it, your Gmail. It reminds you the day before and on the day. Check one off and it's gone.
- **Notch:** one thing at a time: what's playing, your day, Podium's to-dos, timer, notes, files, Claude's limits, a mirror and links to your apps, with a row of icons at the top to move between them. Click it or press Control-Option-N. It is the black of the camera notch, grows out of it like a drop and closes when the pointer leaves. A to-do you check off or add there changes in Podium too. Every setting is behind its gear, and Settings > Notch picks what else is in it and where. The volume and brightness keys show a level inside it. It also says when headphones connect, something is about to start or a download is coming in.
- **Lock screen clock:** your clock over Apple's when you lock the Mac, and full screen after five minutes away or from the menu, with widgets if you like. Font, weight, size, color, position and more are in Settings.
- **Dock:** what's pinned in Apple's Dock plus what's running, in one row of see-through icons, or full color ones if you prefer. Drag an icon to move it. Rest the pointer on an app to see its windows, or right-click it to hide it, close its windows or quit it. Push the pointer to the bottom edge to bring the dock over your windows; it can also stay hidden until then. The Trash is at the end.
- **Files:** Ridgeline's own file windows take the place of Finder's. Recents is at the top of the sidebar, then your favorites, then iCloud Drive, Dropbox and any other cloud folders on your Mac. Icons, a list you can sort with folders that open in place, or columns with a preview. Finder's own color tags: right-click a file, or drop it on a color in the sidebar. Right-click a photo to crop, turn or resize it or remove its background, as a copy. Tabs (Command T, or the +), search, Space for a quick look, the usual shortcuts, and undo. Right-click something in the Trash to put it back where it was. Network drives nearby, or any server's address, are under Connect to Server (Command K). Settings > Dock gives you Finder back.
- **Folders:** the ones on your desktop become lamps, lit while something from the last day is inside.
- **Windows:** Rectangle's shortcuts for halves, corners, thirds and more, or drag a window to an edge. They're listed in Settings > Windows. While Rectangle is open, Ridgeline leaves windows to it. Command-Tab shows pictures of your windows.
- **Parked windows:** hold a window at the right edge a moment and it waits there as a sliver until you click it. All of them come back when Ridgeline quits.
- **Dim the rest:** darkens everything behind the window you're in. One button in the notch turns it on and off.
- **Hold Command:** the shortcuts of the app you're using, for as long as you hold it.
- **Notes that stay with an app:** each shows only while you're in its app.
- **Clear out Downloads:** one file at a time: keep it, put it on the tent, or put it in the Trash. Every step can be undone, and nothing is deleted.
- **Claude Code in the notch:** Allow or Don't Allow its questions from the notch, and hear when it's done. Turn it on in Settings > Notch.
- **Report a bug:** the ladybug in the notch saves a picture of your screen, what you say went wrong and what Ridgeline was doing in one file in Downloads.
- **Search in plain words:** Control-Option-Space opens it from the notch. Type a name, or a line such as "the pdf Maya sent last week", "photos of the dog in the snow" or "what I was writing on Monday". It shows what it understood, then where each thing is and why it fits. Return opens the first one.
- **When to leave:** for calendar events with an address. Half an hour before you should go, the notch says so beside the camera. With 15 minutes left it opens with the route and the travel time, by car, on foot or by transit.
- **Night check:** at your bedtime, or when you press Sleep in the control panel or the menu, one short list of what needs you first: unsaved work, a low battery, low AirPods and downloads still running. Nothing shows when there's nothing to look at.
- **Panels:** search everything, a clipboard shelf and Mac health. Notifications and the control panel grow out of the top right corner: click the time for one, the switches icon for the other. The control panel has the song, brightness, volume for each app, switches and batteries, and is see-through or dark. See the shortcuts below.
- **Menu bar:** plain time at the far right that opens your notifications and calendar, all the way into the corner, and a dot that tucks icons away. Drag your icons into any order, or hide any app's, in Settings > Menu Bar.
- **Focus:** while Podium's timer runs, the sites and apps you choose close as soon as they open. App lock asks for Touch ID or your password before an app shows.
- **Games and videos:** while a game or a full-screen video is open, Ridgeline stops drawing, moving and looking around, until you're back.
- **Light and power:** a glow for the charger and a low battery, and a warmer screen after sunset.
- **Small things:** mute the microphone in any call, lock the keys while you clean them, install apps straight from downloaded DMGs, hold Command-Q to quit, and copy links without their trackers.
- **Apple's widgets:** hidden while Ridgeline runs, and back when it quits. There's a switch in Settings.
- **Top bar:** the sky darkens softly behind Apple's menu bar, which is otherwise untouched.

Everything has a switch in Settings.

It keeps out of the way: the clock, stars and panels stay clear of the camera notch, and the notch pulls in when an app's menus need the room. Only the pictures on screen are in memory. If Ridgeline ever stops by surprise, Apple's Dock and folders opening in Finder come back by themselves.

## Shortcuts

These are the ones it comes with. Change any of them in Settings, next to what it opens. If another app already uses one, Ridgeline says so there and once in the notch. macOS doesn't share every app's shortcuts, so it can miss one. Hold Control and Option, then press:

| Key | Opens |
| --- | --- |
| Space | Search |
| N | Notch |
| A | Voice |
| S (hold) | Voice memo, into the notch's notes |
| Right Option alone (hold) | Voice typing, in any app |
| V, then 1 to 5 | Clipboard shelf |
| W | Edit the widgets on your desktop |
| P | Control panel |
| H | Mac health |
| B | Notifications |
| L | Translate what's selected |
| Q | Quick capture, onto your calendar or into notes |
| O | Live captions |
| M | Mute the microphone |
| X | Park the window you're in |
| Z | The note for the app you're in |
| Arrows, letters | Windows, listed in Settings > Windows |
| Nothing else, for a moment | Tool wheel. Point and let go. |

## Limits

- Sending from your iPhone needs both devices on the same Wi-Fi, and some school and hotel networks keep devices apart. What you send goes straight to your Mac, but it isn't encrypted on the way, so use it on Wi-Fi you trust. It stays off until you press Connect, and never listens on Wi-Fi without a password. An iPhone can't drag past its own screen, so the drag starts on that page, not in Photos.
- On Apple's lock screen, Ridgeline covers the clock and picture. The password box and the icons at the top right stay Apple's. The full-screen clock you open from the menu doesn't lock the Mac.
- Dropbox and other clouds need their own app on the Mac, and macOS asks once before Ridgeline can look in each. Color tags are the seven colors; a tag without one stays on its file but isn't shown. Recents, tags and searching inside folders come from Spotlight, so they only know what it does. Finder's own windows are swapped only when you open one from inside Finder, and that one can still show for a moment. Put Back knows only what Finder or Ridgeline wrote down when it went in the Trash.
- Spotify and Music show the song and can jump around in it. For videos in Chrome, Safari, Arc, Brave and Edge, the notch shows the page's name and the site's icon, once you allow Ridgeline to control the browser. With several videos open it can pick the wrong one. For other apps, macOS only says which one is making sound (macOS 14.2 or later). Pausing browsers and other apps needs Accessibility permission. So do **Close Windows** in the dock's menu and moving windows.
- macOS shows its widgets again when you click the wallpaper to move your windows aside. **Leave windows alone when I click the wallpaper**, in Settings, turns that click off.
- Changing the photo loses the clock behind the peak, the ridge and the skies, because those are made for this mountain.
- **Hide Apple's Dock** is off at first. Turning it off or quitting puts Apple's Dock back. It also comes back by itself if Ridgeline is force-quit.

- The file converter covers pictures, sound, video, PDFs and text documents. A Word file becomes a PDF with a close, not exact, layout, and a PDF becomes a Word file with its words but not its layout. PowerPoint, Keynote, Pages, Numbers and Excel files need Apple's free apps.
- Clock, notifications, notes and messages: Apple's clock can only shrink, not go away. Reading notifications, Notes and Messages needs Full Disk Access.
- Live captions need macOS 26, and you pick the spoken language yourself. Older Macs use Apple's dictation model, which leaves out some punctuation. Each language downloads once.
- The stars are the ones bright enough to see by eye. Planets aren't drawn. Without your location, they're placed by your time zone.
- Due dates go by words such as "due", "deadline" and "turn in" near a date, so an unusual email can be missed. Google doesn't offer app passwords on most school and work accounts.
- "Say when a long job is done" goes by an app's own progress or by how long it worked hard, so it can miss some.
- Search in plain words knows who sent a file only when Messages, Mail or AirDrop wrote it down. For the rest it offers to look in Gmail. It goes through your newest 4,000 pictures, the first time slowly and then from memory, and can't tell people apart.
- When to leave needs a place from Calendar's own list, or an address with a street and number. Travel times come from Apple Maps, so without a connection it stays quiet.
- The night check only sees unsaved work in apps that mark it, with a dot in the window's red button. Pages, TextEdit and others that save by themselves don't. A Mac can't be kept awake with its lid closed.
- Closing distracting sites works in Safari and in Chrome and its relatives, not in Firefox.

## Permissions

Ridgeline takes you to each settings page when you install it, and again when something new needs one. Settings > Permissions lists them all. It works without the ones you refuse.

| Permission | For |
| --- | --- |
| Accessibility | Moving windows, the tool wheel, the volume and brightness bar, cleaning mode, Command-Tab |
| Screen Recording | Pictures of windows |
| Full Disk Access | Notifications, and finding notes and messages |
| Microphone, Speech Recognition | Voice, voice typing, memos, and captions of the room |
| Camera | The mirror |
| System Audio Recording | Sound for each app, and live captions |
| Location | Weather and sunset where you are, and when to leave |
| Bluetooth, Calendar, Desktop folder | Headphone batteries, events, lamp folders |
| Photos | Finding a photo by what's in it |
| Reminders | The reminder to charge something, from the night check |
| Finder (Automation) | Swapping Finder's windows for Ridgeline's |

From macOS 27.3, Accessibility moved: Ridgeline goes under **Privacy & Security > System & App Protection Override**, added with the + button. macOS warns you there, because it's the strongest permission there is. Without it you lose window snapping, the tool wheel, the notch's volume bar and cleaning mode, and keep the rest.

Every download is signed with the same certificate of Ridgeline's own, so macOS should remember your answers between updates. It isn't a paid Apple certificate, so macOS still can't check the app when you first open it.

## Updates

Ridgeline looks for a new version when it opens and every half hour, downloads it, checks it and puts it in when you quit. **Restart to Update** in the menu does it right away. If this repo is ever private again, Settings > Updates takes a read-only token.

## Privacy

Closet's files, notes, messages and notifications are only read, stay on this Mac and are never changed. Podium's are too, except its to-do list when you check one off or add one in the notch. The clipboard shelf skips passwords and is forgotten when Ridgeline quits. "Hey Vantage" is heard on the Mac itself. A bug report stays in Downloads until you send it; look at its picture first, because it shows your screen. Claude's questions and your answers pass through a folder on this Mac only. These go online:

- your Mac's location to about a kilometer, or a city's, to [Open-Meteo](https://open-meteo.com), for the weather and sunset
- where you are and the address of your next event, to Apple Maps, to work out when to leave. It has its own switch
- your Gmail address and app password, to Gmail only, if you connect it for due dates. The inbox is opened read-only, and what it finds stays on this Mac
- the check for new versions, to GitHub
- a song's name and artist, to [LRCLIB](https://lrclib.net), if lyrics are on
- the websites you put on your desktop
- a question for the assistant, to Wikipedia, or to OpenRouter if you add your own key
- the natural voice and voice matching, downloaded once from GitHub if you turn them on

## Credits

Sound and video are converted by [FFmpeg](https://ffmpeg.org), under the LGPL 2.1; `.ci/ffmpeg.sh` builds it and its license is inside the app. The natural voice is [Kokoro](https://github.com/hexgrad/kokoro) and voice matching is [WeSpeaker](https://github.com/wenet-e2e/wespeaker), both run by [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx). The moon is NASA's [CGI Moon Kit](https://svs.gsfc.nasa.gov/4720), from Lunar Reconnaissance Orbiter pictures and heights, in the public domain. The stars and constellations come from [d3-celestial](https://github.com/ofrohn/d3-celestial) by Olaf Frohn, under the BSD license that's inside the app.

## Develop

To publish an update, write what changed in `NOTES.md`, raise the number in `VERSION` and push to `main`. `./build.sh` runs the checks and builds the app. `stylist.sh` copies Closet's outfit rules in again after they change. `SIGNING_KEY`, a secret in the repo, holds the certificate; `.ci/key.sh` puts it in place, and without it macOS asks for permissions again after each update. On a branch, GitHub also runs the app with made-up data; its pictures are on each run's page under **Artifacts**. Merge a branch to `main` rather than pushing there, so that check has happened.
