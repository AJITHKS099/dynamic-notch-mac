# Dynamic Notch for Mac

A dynamic island that lives behind the MacBook's own notch. macOS 14 or newer, Apple silicon.

- On a desktop it reaches out beside the notch: the cover and a wave while a song plays, or a running timer. Otherwise it stays hidden behind the notch. It does so over fullscreen apps too, except that an app's own song or message does not show over itself.
- Volume and brightness show there, in place of macOS' own display. So do Focus, the charger, headphones, the microphone, Wi-Fi, Bluetooth and AirDrop when they change, connect or lose their connection.
- The lyrics below the closed notch fold away while text or icons are behind them. For that it looks at that thin strip of the screen, if you allow Screen Recording. The picture is measured and thrown away at once.
- Lyrics in many languages: Malayalam in its own script, Hindi, Tamil and other Indian languages in English letters.
- New screenshots land in its clipboard tab, screen recordings and AirDrop files on its shelf. Cards can be dragged into other apps.
- Next and previous, on the page and on the keyboard, also work for single videos in a browser: next goes to the end, where autoplay goes on, and previous back to the start.
- If you like, notifications of other apps come out of it instead of the corner: the app on the left, how many wait there on the right, who wrote and what below.
- macOS shows no banner for some web apps, such as WhatsApp from Safari. The notch then goes by the sound of the message and shows the app and the number.
- Play, next and previous, here and on the keyboard, always mean the music, also when a message made the last sound. For players on the web the app then presses the page's own buttons through Accessibility, for Music and Spotify it asks them by Apple's scripting.
- When the music is paused, the cover dims and a pause sign drops in beside the notch for a moment.
- After a voice message or a short clip it returns to the music that is still playing.
- It follows Claude Code, Codex and Antigravity, and says when one finishes or needs you.
- It vanishes the moment you change desktops, and returns when the new one has settled.
- Rest the mouse on the notch and it drops down, over fullscreen apps too. It opens on what runs, a timer or a song, and otherwise on the page you chose last. Right after a message it shows once who wrote, and a click goes to the app.

The Windows version is a separate project: https://github.com/AJITHKS099/dynamic-notch

## Privacy

It needs **Accessibility** permission to catch the volume and brightness keys, to read banners and to read the unread number on an app's Dock icon. macOS then shows it every key press. It acts only on volume, brightness, next and previous, Control with an arrow, Mission Control and Control-Option-M, and neither stores nor sends any of them.
The song's title, its artist and whatever else the title names, such as the film or the singers, go to lrclib.net for lyrics, and the city you type goes to open-meteo.com for weather. The sites you save are visited once for their icons, without cookies. With "Messages from other apps" on, it reads the words of each banner through Accessibility, shows them and forgets them. If you allow Contacts, it looks there for the sender's picture. If you allow Full Disk Access, it reads the newest notification of a web app that macOS shows no banner for, such as WhatsApp from Safari, and nothing else there. Once a day the app asks GitHub for the newest version, without anything about you; Settings can switch that off. Nothing else leaves the Mac.

## Build

`bash build.sh` on a Mac with Xcode. The app lands in `build/`.

## Updates

The app installs new releases by itself, while nobody uses the Mac. It takes only those signed with the certificate of the copy that runs. To publish one, raise `VERSION` and push a tag of the same number, such as `v0.2.1`; [release.yml](.github/workflows/release.yml) says which secret that needs.

## Licence

MIT, see [LICENSE](LICENSE).
