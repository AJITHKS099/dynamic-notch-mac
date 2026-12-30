# Dynamic Notch for Mac

A dynamic island that lives behind the MacBook's own notch. macOS 14 or newer, Apple silicon.

- At rest it is hidden behind the notch.
- Volume and brightness widen it sideways, in place of macOS' own display.
- It vanishes the moment you change desktops, and returns when the new one has settled.
- Rest the mouse on the notch and it drops down.

The Windows version is a separate project: https://github.com/AJITHKS099/dynamic-notch

## Privacy

It needs **Accessibility** permission to catch the volume and brightness keys. macOS then shows it every key press. It acts only on volume, brightness, Control with an arrow, Mission Control and Control-Option-M, and neither stores nor sends any of them.
Song title, artist and length go to lrclib.net for lyrics, and the city you type goes to open-meteo.com for weather. Nothing else leaves the Mac.

## Build

`bash build.sh` on a Mac with Xcode. The app lands in `build/`.

## Licence

MIT, see [LICENSE](LICENSE).
