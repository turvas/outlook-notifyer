# Outlook Notifier

A small macOS menu-bar app that shows upcoming Microsoft Outlook meetings as a yellow banner (red once the meeting has started) at the top of **every attached display**. Outlook's own reminder appears on only one display.

- The banner appears 15 min before a meeting starts, with a sound and a live countdown. It still appears for a meeting that started up to 5 min ago.
- Banner buttons:
  - **Join**: opens the Teams, Zoom, Meet or Webex link, if the meeting has one.
  - **Snooze**: 5 min, 15 min, or until 2 min before the start.
  - **Dismiss**: closes the banner.
- The menu-bar bell lists the meetings in the next 24 hours. Clicking a meeting that has a video icon opens its join link.

## Requirements

- macOS 14 or later, with the Xcode command line tools installed.
- **Legacy Outlook for Mac**. New Outlook doesn't support AppleScript; it still answers, but returns stale data. To switch, turn off the "New Outlook" toggle in Outlook. The app detects New Outlook mode and says so in the menu instead of showing stale meetings.

## Install (Apple Silicon Macs)

1. Download `OutlookNotifier-arm64.zip` from the [latest release](https://github.com/turvas/outlook-notifyer/releases/latest) and unzip it.
2. Move `OutlookNotifier.app` to `/Applications`.
3. Open the app. It isn't notarized by Apple, so macOS blocks the first launch:
   - Go to System Settings → Privacy & Security, scroll down, click **Open Anyway** next to OutlookNotifier, and confirm.
   - Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/OutlookNotifier.app`
4. Allow it to control Microsoft Outlook when asked.

The app shows a bell in the menu bar; it has no Dock icon.

## Releasing

Push a version tag to publish a release:

```sh
git tag v1.0.1
git push origin v1.0.1
```

The [Release workflow](.github/workflows/release.yml) builds the app on an Apple Silicon GitHub runner, sets the app version from the tag, and attaches `OutlookNotifier-arm64.zip` to a new GitHub Release.

To build the package locally, run `./package.sh`. It writes `dist/OutlookNotifier-arm64.zip`, which is not committed.

## Build and run

```sh
./build.sh
open OutlookNotifier.app
```

On the first run, macOS asks whether the app may control Microsoft Outlook. Allow it. You can change this later in System Settings → Privacy & Security → Automation.

Launch the app with `open` as shown above. Running it with `swift run` or from Xcode skips the Info.plist, and macOS won't show the permission prompt.

## Test notification (developer option)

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

- **One-off meetings** (including moved occurrences of a recurring series) are read every 60 s, and also whenever you open the menu.
- **Recurring series rules** are read every 15 min, because that read is slow (~12 s). Outlook only returns the first meeting of each series, so the app works out the upcoming dates itself from the series rule. It skips occurrences that were deleted or moved.

## Limitations

- Works only with Legacy Outlook, which Microsoft is phasing out. The long-term alternative is the Microsoft Graph API.
- Outlook must be running. The app never launches it.
- Only calendars named "Calendar" are read; other calendars in the mailbox, such as per-person calendars, are ignored.
- Changes to a recurring series can take up to 15 min to show up.
- Declined meetings aren't filtered out, because AppleScript doesn't expose your response.
- Recurring dates are calculated with weeks starting on Sunday and in the Mac's local time zone. Series organized in other time zones may be off around midnight or daylight-saving changes.
- Each read keeps Outlook busy for a few seconds, because Outlook scans the whole calendar on every query.
- All-day events are listed in the menu but don't trigger a banner.
- The app doesn't start at login; add it under System Settings → General → Login Items.
- Outlook's own reminder still pops up as well; you can turn it off in Outlook.
