# Development

For what the app does and how to install it, see [README.md](README.md).

## Requirements

- macOS 14 or later, with the Xcode command line tools installed.
- Legacy Outlook for Mac, running, to test against real data.

## Build and run

```sh
./build.sh
open OutlookNotifier.app
```

On the first run, macOS asks whether the app may control Microsoft Outlook. Allow it.

Launch the app with `open` as shown above. Running it with `swift run` or from Xcode skips the Info.plist, and macOS won't show the permission prompt.

The whole app is in `Sources/OutlookNotifier/main.swift`. `build.sh` compiles it with SwiftPM, assembles `OutlookNotifier.app` with an Info.plist, and signs it ad hoc. The app version comes from the `VERSION` environment variable (default `0.0.0-dev`).

## Test notification

The menu can show a **Test Notification** item, which displays a banner for a fake meeting that starts 3 minutes after you click. You can use it to check the banner on every display, the yellow↔red pulse in the last minute, and the red background once the meeting starts.

The item is hidden by default. Turn it on or off per Mac:

```sh
# show
defaults write local.outlook-notifier ShowTestNotification -bool YES
# hide
defaults delete local.outlook-notifier ShowTestNotification
```

The menu reads this setting each time it opens, so you don't need to restart the app.

## How it works

The app reads Outlook's local calendar via AppleScript, run through `osascript`:

- **One-off meetings** are read every 60 s, and also whenever you open the menu. A single meeting moved out of a recurring series counts as a one-off meeting. The same read also fetches the original times of moved occurrences, so those slots are dropped from the series.
- **Recurring series rules** are read every 15 min (`seriesRefresh`), because that read is slow (~12 s). Outlook only returns the first meeting of each series, so the app works out the upcoming dates itself from the series rule. It also skips the dates listed as removed in the series' iCalendar data (EXDATE).
- **New Outlook detection:** before each read the app checks Outlook's `IsRunningNewOutlook` setting via `/usr/bin/defaults`. New Outlook still answers AppleScript, but from a stale local database. `defaults` reads Outlook's sandboxed preferences without triggering macOS's "access data from other apps" prompt.

Outlook's `get occurrence of` command is deliberately not used: it creates an exception (a modified copy of the meeting) in the calendar.

## Technical limitations

- Legacy Outlook is being phased out. The long-term alternative is the Microsoft Graph API, which expands recurring meetings itself and exposes your response to invitations, but needs an Azure app registration and sign-in.
- Each AppleScript query makes Outlook scan the whole calendar, so a read takes several seconds: ~5–6 s per minute for one-off meetings, ~12 s every 15 min for series.
- Recurring dates are calculated with weeks starting on Sunday and in the Mac's local time zone.

## Releasing

Push a version tag to publish a release:

```sh
git tag v1.0.1
git push origin v1.0.1
```

The [Release workflow](.github/workflows/release.yml) builds the app on an Apple Silicon GitHub runner, sets the app version from the tag, and attaches `OutlookNotifier-arm64.zip` to a new GitHub Release.

To build the package locally, run `./package.sh`. It writes `dist/OutlookNotifier-arm64.zip`, which is not committed.

The app is signed ad hoc and not notarized, because there's no Apple Developer ID certificate. Users therefore have to approve the first launch.
