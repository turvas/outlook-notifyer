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

## App icon

The icon (yellow bell on a blue calendar) is drawn in code by `Icon/make-icon.swift`. `build.sh` copies the generated `Icon/AppIcon.icns` into the app. After changing the drawing, run `Icon/make-icon.sh` to regenerate the `.icns` and commit it.

The artwork fills the whole square; macOS cuts it to its rounded-square shape. Artwork that doesn't fill the square is shown shrunk on a grey tile on macOS 26. The bell is drawn by hand, because Apple's SF Symbols license doesn't allow using symbols in app icons.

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
- **New Outlook detection:** before each read the app checks Outlook's `IsRunningNewOutlook` setting via `/usr/bin/defaults`. New Outlook still answers AppleScript, but from a stale local database, so in that mode the app uses Microsoft Graph instead (see below). `defaults` reads Outlook's sandboxed preferences without triggering macOS's "access data from other apps" prompt.

Outlook's `get occurrence of` command is not used for reading, because it creates an exception (a modified copy of the meeting) in the calendar.

**Dismiss/Join → Outlook's reminder (Legacy):** AppleScript has no dismiss command, so the banner's Dismiss and Join buttons set `has reminder` to false (`dismissOutlookReminder`). For a one-off event that's done on the event itself. For an occurrence of a series it uses `get occurrence of` to create an exception for just that occurrence, then turns its reminder off; the series keeps its reminder. Outlook's reminder window picks up the change within about 5–30 s. On the next refresh the exception is read back as a one-off event, but keeps the occurrence's banner key (series id + original time), so its banner isn't shown again.

## Microsoft Graph (New Outlook)

When Outlook runs in New Outlook mode, the app reads the calendar from Microsoft Graph instead of AppleScript (`Sources/OutlookNotifier/Graph.swift`). The mode is checked on every refresh, so switching Outlook's mode takes effect within a minute.

- **Sign-in:** OAuth 2.0 authorization code flow with PKCE, opened in the default browser via `ASWebAuthenticationSession`, so an existing Microsoft 365 browser session is reused. The app is a public client and has no secret.
- **Tokens:** the refresh token is stored in the login Keychain (service `local.outlook-notifier`). Access tokens are kept in memory only. If the refresh token expires or is revoked, the menu asks you to sign in again.
- **Data:** `GET /me/calendarView` for the next 24 hours on the default calendar, every 60 s. Graph expands recurring meetings itself. Cancelled and declined meetings are skipped. The join link comes from `onlineMeeting.joinUrl`, falling back to links in the location and body.
- **Dismiss/Join:** `POST /me/events/{id}/dismissReminder` for events with `isReminderOn`, which dismisses the reminder in every Outlook client. This is why the app requests `Calendars.ReadWrite`; it's the only write the app does. With a login made under `Calendars.Read`, the token refresh fails and the user is asked to sign in again (and consent).
- Outlook doesn't need to be running in this mode.

### Configuring the client ID

Each user enters the IDs in the app: menu → **Settings…** (shown only in New Outlook mode) → Application (client) ID and Directory (tenant) ID → Save. That way one build works for any organization. The values are stored in the app's preferences (`GraphClientID`, `GraphTenantID`); changing them signs the user out, because a login only works with the app registration it was made for. The Settings window also shows the redirect URI and permission to pass on to the admin. The admin steps for the app registration are in the [README](README.md#new-outlook-one-time-setup-per-organization).

The tenant ID can be the directory GUID, a domain such as `contoso.com`, or `organizations` (any work account; the default).

For a build specific to one organization, you can instead set `builtInGraphClientID` and `builtInGraphTenantID` at the top of `Graph.swift`. They are used when nothing is entered in Settings. Client and tenant IDs are not secrets.

Without a client ID, New Outlook mode shows "Microsoft Graph client ID not configured" in the menu.

The Keychain entry is tied to the app's ad-hoc signature. After installing a new version, macOS may ask once whether OutlookNotifier may use its saved Keychain item; choose **Always Allow**.

## Technical limitations

- Legacy Outlook is being phased out; Graph mode is the long-term path.
- Each AppleScript query makes Outlook scan the whole calendar, so a read takes several seconds: ~5–6 s per minute for one-off meetings, ~12 s every 15 min for series.
- Recurring dates are calculated with weeks starting on Sunday and in the Mac's local time zone (Legacy mode only).

## Releasing

Push a version tag to publish a release:

```sh
git tag v1.0.1
git push origin v1.0.1
```

The [Release workflow](.github/workflows/release.yml) builds the app on an Apple Silicon GitHub runner, sets the app version from the tag, and attaches `OutlookNotifier-arm64.zip` to a new GitHub Release.

To build the package locally, run `./package.sh`. It writes `dist/OutlookNotifier-arm64.zip`, which is not committed.

The app is signed ad hoc and not notarized, because there's no Apple Developer ID certificate. Users therefore have to approve the first launch.
