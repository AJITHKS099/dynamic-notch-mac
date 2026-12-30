# Dynamic Notch for Mac

A dynamic island that lives behind the MacBook's own notch. macOS 14 or newer, Apple silicon.

- On a desktop it reaches out beside the notch: the cover and a wave while a song plays, or a running timer. Otherwise it stays hidden behind the notch, and in fullscreen apps too.
- Volume and brightness show there, in place of macOS' own display. So do Focus, the charger, headphones, the microphone and Wi-Fi when they change.
- The lyrics below the closed notch fold away while text or icons are behind them. For that it looks at that thin strip of the screen, if you allow Screen Recording. The picture is measured and thrown away at once.
- Lyrics in many languages: Malayalam in its own script, Hindi, Tamil and other Indian languages in English letters.
- New screenshots land in its clipboard tab, screen recordings and AirDrop files on its shelf. Cards can be dragged into other apps.
- It follows Claude Code, Codex and Antigravity, and says when one finishes or needs you.
- It vanishes the moment you change desktops, and returns when the new one has settled.
- Rest the mouse on the notch and it drops down.

The Windows version is a separate project: https://github.com/AJITHKS099/dynamic-notch

## Privacy

It needs **Accessibility** permission to catch the volume and brightness keys. macOS then shows it every key press. It acts only on volume, brightness, Control with an arrow, Mission Control and Control-Option-M, and neither stores nor sends any of them.
The song's title, its artist and whatever else the title names, such as the film or the singers, go to lrclib.net for lyrics, and the city you type goes to open-meteo.com for weather. The sites you save are visited once for their icons, without cookies. Nothing else leaves the Mac.

## Build

`bash build.sh` on a Mac with Xcode. The app lands in `build/`.

## Licence

MIT, see [LICENSE](LICENSE).
