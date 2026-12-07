# Outlook Notifier

A small macOS menu-bar app that shows upcoming Microsoft Outlook meetings as a yellow banner (red once the meeting has started) at the top of **every attached display**. Outlook's own reminder appears on only one display.

- The banner appears 15 min before a meeting starts, with a sound and a live countdown. In the last minute before the start it pulses between yellow and red. It still appears for a meeting that started up to 5 min ago.
- Banner buttons:
  - **Join**: opens the Teams, Zoom, Meet or Webex link, if the meeting has one.
  - **Snooze**: 5 min, 15 min, or until 2 min before the start.
  - **Dismiss**: closes the banner.
- The menu-bar bell lists the meetings in the next 24 hours. Clicking a meeting that has a video icon opens its join link.

## Requirements

- An Apple Silicon Mac with macOS 14 or later.
- **Legacy Outlook for Mac**. The app doesn't work with New Outlook. To switch, turn off the "New Outlook" toggle in Outlook. If Outlook is in New Outlook mode, the app's menu tells you so.

## Install

1. Download `OutlookNotifier-arm64.zip` from the [latest release](https://github.com/turvas/outlook-notifyer/releases/latest) and unzip it.
2. Move `OutlookNotifier.app` to `/Applications`.
3. Open the app. It isn't notarized by Apple, so macOS blocks the first launch:
   - Go to System Settings → Privacy & Security, scroll down, click **Open Anyway** next to OutlookNotifier, and confirm.
   - Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/OutlookNotifier.app`
4. Allow it to control Microsoft Outlook when asked. You can change this later in System Settings → Privacy & Security → Automation.

The app shows a bell in the menu bar; it has no Dock icon. To start it automatically, add it under System Settings → General → Login Items.

## How up to date it is

- New and changed one-off meetings, and single meetings moved out of a recurring series, appear within about a minute.
- A new recurring series, or a change to a series' pattern, can take up to 15 minutes to appear.

## Limitations

- Works only with Legacy Outlook, which Microsoft is phasing out.
- Outlook must be running. The app never launches it.
- Only calendars named "Calendar" are read; other calendars in your mailbox, such as per-person calendars, are ignored.
- Declined meetings aren't filtered out.
- Recurring meetings organized in another time zone may show at the wrong time around midnight or daylight-saving changes.
- All-day events are listed in the menu but don't trigger a banner.
- Outlook's own reminder still pops up as well; you can turn it off in Outlook.

Building from source and releasing: see [DEVELOPMENT.md](DEVELOPMENT.md).
