<p align="center"><img src="Resources/Logo.svg" width="128" alt="Panorama logo"></p>

<h1 align="center">Panorama</h1>

<p align="center">A Liquid Glass dashboard for your Mac that you build yourself.</p>

<p align="center"><img src="Resources/Preview.jpg" width="900" alt="Panorama widgets: processor, clock, moon, rings, calendar, weather, year and core map"></p>

Panorama is a native macOS app written in SwiftUI, with no dependencies. It follows your Mac's language: English or French.

## Features

- **30 widgets** to pick, move, resize and color one by one.
- **On your desktop**: place widgets directly on your wallpaper, behind your windows.
- **In the menu bar**: a panel you can customize too.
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

To see upcoming songs and search Spotify, you need a Premium account and your own app ID:

1. Create an app on the [Spotify developer site](https://developer.spotify.com/dashboard) and check "Web API".
2. Add `panorama://spotify` to the Redirect URIs.
3. In the Music widget, click **Connect Spotify** and paste the Client ID.

## Privacy

Panorama has no account, no ads and no usage tracking. Your settings stay on your Mac. The app only connects to:

- **Open-Meteo**, for the city you choose in the weather widget;
- **Spotify**, if you connect your account. The sign-in token is kept in the macOS keychain;
- **Spotify's image server**, to show the cover art when you listen with Spotify.

## Code

| File | Role |
| --- | --- |
| `Sources/Sampler.swift`, `Monitor.swift` | Mac measurements and refresh rate |
| `Sources/Layout.swift` | Widget list, sizes and grid |
| `Sources/Dashboard.swift`, `Desktop.swift`, `MenuBar.swift` | The window, the desktop and the menu bar |
| `Sources/Tiles.swift`, `Widgets.swift`, `Visuals.swift` | The widgets |
| `Sources/Theme.swift`, `Customizer.swift` | Colors, backgrounds and customization |
| `Sources/Services.swift`, `Spotify.swift` | Music, weather, shortcuts and tasks |

Texts in the code are in French; the English ones are in `Resources/en.lproj/Localizable.strings`. Ideas and fixes are welcome.

## Credits

Weather data: [Open-Meteo](https://open-meteo.com/) (CC BY 4.0). Panorama is not affiliated with Apple or Spotify.

## License

[MIT](LICENSE)
