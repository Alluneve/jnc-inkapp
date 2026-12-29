# J-Novel Club Prepub Reader for Xteink

An unofficial J-Novel Club client for Xteink e-readers running Licorice firmware, providing access to prepublication light novel releases through a lightweight, device-native interface.

This project is a fork of [jpazer/jnc-inkapp](https://github.com/jpazer/jnc-inkapp), with a focus on maintainability, modular architecture, resource efficiency, and continued development.

## Features

### Library and discovery

- View followed series and their latest updates.
- Browse recent prepublication releases by date.
- Explore the complete light novel catalog alphabetically or by newest release.
- Search for series by title.
- Follow and unfollow series directly from the application.
- Navigate between series, volumes, and individual parts.
- View release progress and part availability.

### Reading and downloading

- Preview the first five pages of a part directly within the application.
- Download available volume contents as an EPUB.
- Include cover artwork and illustrations when available.
- Configure the destination folder: Downloads, Documents, or Public.
- Track previously downloaded volumes and parts.
- Download partially released volumes containing the currently available parts.

### Account management

- Authenticate using your existing J-Novel Club account.
- Optionally display your password during login.
- Retain your authentication token without storing your password.
- Log out directly from the application settings.

## Requirements

- A J-Novel Club account with an active subscription.
- An Xteink device running Licorice firmware with InkApp API 2.33 or later.
- An active Wi-Fi connection.

The original application was developed and tested on the Xteink X4 Pro. Compatibility with other Licorice devices is not guaranteed.

Only light novels are supported. DRM-protected manga content is not supported.

## Installation

1. Download the latest `.xtapp` package from the [Releases](https://github.com/Alluneve/jnc-inkapp/releases) page.
2. Copy the package to your device's SD card.
3. Open **All Files** on your Xteink device.
4. Select the **All** file filter.
5. Locate the `.xtapp` package and select **Install**.
6. Launch **J-Novel Club** from the InkApp drawer.
7. Sign in using your J-Novel Club account.

## Usage and limitations

Due to limitations of the InkApp API, the application cannot directly launch the device's native EPUB reader.

After downloading a volume, exit the application and open the resulting EPUB through the device's Bookshelf.

The native Books directory is not writable by InkApps. Downloaded files are therefore stored in Downloads, Documents, or Public, depending on your selected preference.

Content availability is determined by your J-Novel Club account and subscription. Expired and unreleased parts are identified within the interface and excluded from downloads when inaccessible.

No publication content is bundled with this application.

## Development

The project aims to provide a maintainable and resource-efficient application suited to the constraints of embedded e-reader hardware.

Development priorities include:

- Modular application architecture.
- Clear separation of responsibilities.
- Predictable memory consumption.
- Minimal unnecessary processing.
- Efficient rendering and navigation.
- Explicit management of application state and resources.
- Reliable network request handling.
- Automated packaging and release workflows.

The application is written in Lua and packaged into the Xteink `.xtapp` format.

## Screenshots

![Followed series](screenshots/01-followed.png)
![Browse catalog](screenshots/02-browse.png)
![Series overview](screenshots/03-series.png)
![Volume overview](screenshots/04-volume.png)
![Part preview](screenshots/05-preview.png)
![Application settings](screenshots/06-settings.png)
![Completed EPUB download](screenshots/07-completion.png)
![Recent releases](screenshots/08-recent.png)

## Contributing

Contributions, bug reports, and suggestions are welcome through GitHub Issues and Pull Requests.

Contributions to this fork are accepted under the GNU General Public License, version 3 only (GPL-3.0-only), unless explicitly stated otherwise.

## License

This project is distributed under the GNU General Public License, version 3 only (GPL-3.0-only).

See [LICENSE](LICENSE) for the full license text.

The original upstream project was released under the MIT License. Its original copyright and permission notices are preserved in [LICENSE-MIT](LICENSE-MIT).

Copyrightable modifications and additions introduced by Alluneve are licensed under GPL-3.0-only. The upstream MIT license does not extend to these modifications unless explicitly stated otherwise.

Redistribution of the combined modified application is subject to the terms of GPLv3.

## Credits

- [jpazer](https://github.com/jpazer): Original application, design, implementation, and initial on-device testing.
- [Alluneve](https://github.com/Alluneve): Fork maintenance, architectural refactoring, release infrastructure, and continued development.

## Disclaimer

This is an independent, unofficial project. It is not affiliated with, endorsed by, or supported by J-Novel Club or Xteink.

The application is intended for personal use with legitimately accessible content through your own J-Novel Club account.