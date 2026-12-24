<p align="center"><img src="Resources/Logo.svg" width="128" alt="Panorama logo"></p>

<h1 align="center">Panorama</h1>

<p align="center">A Liquid Glass dashboard for your Mac that you build yourself.</p>

<p align="center"><a href="https://cdn.jsdelivr.net/gh/alexridderrrr/panorama@main/Resources/Panorama.mp4"><img src="Resources/Panorama.gif" width="800" alt="Panorama in motion: widgets arrive in the window, move to new layouts and change color"></a></p>

<p align="center"><a href="https://cdn.jsdelivr.net/gh/alexridderrrr/panorama@main/Resources/Panorama.mp4"><b>Watch the full video with sound</b></a> (45 seconds)</p>

Panorama is a native macOS app written in SwiftUI, with no dependencies. It follows your Mac's language: English or French.

## What's new in 2.0

- **The island**: your music and videos live around the notch, or in a small pill in the menu bar on a Mac without one.
- **Standby**: turn a second display into a glass clock, a music player or gaming gauges.
- **Lock screen**: see the current song without unlocking your Mac.
- **A calmer panel**: one number and one curve per widget, with ready-made layouts to start from.
- **Out of the Dock**: close the window and Panorama keeps running from the menu bar.

See the [release notes](../../releases/tag/v2.0) for the full list.

### The island

<p align="center"><img src="Resources/Screenshots/Island.png" width="900" alt="The island closed, then open with a song, then open with a video"></p>

It shows the cover of the song, or the thumbnail of the video you are watching in your browser. Point at it to open it, then pause, skip or drag the bar to seek.

### Standby

<p align="center">
<img src="Resources/Screenshots/Standby-Clock.png" width="32%" alt="Standby with a large glass clock, the date and the weather">
<img src="Resources/Screenshots/Standby-Music.png" width="32%" alt="Standby with a large album cover and the song title">
<img src="Resources/Screenshots/Standby-Gauges.png" width="32%" alt="Standby with processor, graphics and memory gauges">
</p>

### Make it yours

<p align="center"><img src="Resources/Screenshots/Customize.png" width="900" alt="Customize mode with ready-made layouts and the list of widgets"></p>

The song and the video in these pictures are made up. The film above is an animated re-creation of the app, with an original soundtrack.

## Features

<p align="center"><img src="Resources/Screenshots/Dashboard.png" width="900" alt="The Panorama window with music, processor, clock, weather, rings, calendar and moon widgets"></p>

- **30 widgets** to pick, move, resize and color one by one, with ready-made layouts: Essentials, Gaming, Music and Work.
- **An island around the notch**: your music, videos, timer and charger, shown on the desktop and hidden when a window covers the screen. On a Mac without a notch, it floats in the menu bar.
- **Standby** for a second display: a glass clock, your music, or processor and graphics gauges while you play. It can start by itself when a game goes full screen.
- **On the lock screen**: the current song and, if you want, the weather.
- **On your desktop**: place widgets directly on your wallpaper, behind your windows.
- **In the menu bar**: a panel you can customize too. Close the window and Panorama leaves the Dock but keeps running up there.
- **Fits your Mac**: it adapts to your model, chip, displays, and local units (°C or °F, km/h or mph).
- **Your style**: 7 themes or your own color, with a see-through, gradient or image background, in light or dark mode.

| Category | Widgets |
| --- | --- |
| Activity and hardware | Processor, Memory, Graphics, Storage, Disk activity, Network, Apps, Rings, Core map, Battery, Accessories, Displays, About this Mac |
| Controls | Sound, Keep awake, Quick launch, Shortcuts |
| Daily | Clock, World clocks, Calendar, Timer, Countdown, Note, Tasks |
| Mood | Music, Weather, Sun, Moon, Year, Photo |

## Install

You need a Mac with Apple silicon and **macOS 26** or later.

1. Download `Panorama.zip` from the [latest release](../../releases/latest) and open it.
2. Drag **Panorama** into your **Applications** folder.
3. Open the app. macOS blocks it the first time because it is not notarized by Apple. Go to **System Settings > Privacy & Security** and click **Open Anyway**.

If you would rather not override that warning, build the app yourself.

## Build

Apple's command line tools are enough, you don't need Xcode. The macOS 26 SDK is required.

```bash
xcode-select --install
./build.sh
```

`Panorama.app` appears in the project folder.

## Music and Spotify

Playback, the seek bar and the buttons work with the Spotify app or Apple's Music app. macOS asks for your permission the first time.

The island also follows any other app that reports what it plays to macOS, such as a YouTube video in your browser, with its thumbnail. This relies on macOS functions that Apple does not document, so a future update may break it. The island would then follow only Spotify and Music.

To see upcoming songs and search Spotify, you need a Premium account and your own app ID:

1. Create an app on the [Spotify developer site](https://developer.spotify.com/dashboard) and check "Web API".
2. Add `panorama://spotify` to the Redirect URIs.
3. In the Music widget, click **Connect Spotify** and paste the Client ID.

## Privacy

Panorama has no account, no ads and no usage tracking. Your settings stay on your Mac. The app only connects to:

- **Open-Meteo**, for the city you choose in the weather widget;
- **Spotify**, if you connect your account. The sign-in token is kept in the macOS keychain;
- **Spotify's image server**, to show the cover art when you listen with Spotify.

## Lock screen

macOS has no official way to show a widget there, so Panorama uses undocumented system functions that a macOS update could break. It only displays information and never sees your password. Anyone near your Mac can see the song and use its buttons. You can turn it off in **Customize > Standby**.

## Code

| File | Role |
| --- | --- |
| `Sources/Sampler.swift`, `Monitor.swift` | Mac measurements and refresh rate |
| `Sources/Layout.swift` | Widget list, sizes and grid |
| `Sources/Dashboard.swift`, `Desktop.swift`, `MenuBar.swift` | The window, the desktop and the menu bar |
| `Sources/Island.swift`, `Standby.swift`, `LockScreen.swift` | The island, standby and the lock screen |
| `Sources/Watcher.swift` | Which displays are covered by a window |
| `Sources/Tiles.swift`, `Widgets.swift`, `Visuals.swift` | The widgets |
| `Sources/Theme.swift`, `Customizer.swift` | Colors, backgrounds and customization |
| `Sources/Media.swift`, `Tools/NowPlaying.swift` | What is playing on the Mac, in any app |
| `Sources/Services.swift`, `Spotify.swift` | Music, weather, shortcuts and tasks |

Texts in the code are in French; the English ones are in `Resources/en.lproj/Localizable.strings`. Ideas and fixes are welcome.

## Credits

Weather data: [Open-Meteo](https://open-meteo.com/) (CC BY 4.0). Panorama is not affiliated with Apple or Spotify.

## License

[MIT](LICENSE)
