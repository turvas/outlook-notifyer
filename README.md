# Outlook Notifier

A small macOS menu-bar app that shows upcoming Microsoft Outlook meetings as a yellow banner (red once the meeting has started) at the top of **every attached display**. Outlook's own reminder appears on only one display.

- The banner appears 15 min before a meeting starts, with a sound and a live countdown. In the last minute before the start it pulses between yellow and red. It still appears for a meeting that started up to 5 min ago.
- Banner buttons:
  - **Join**: opens the Teams, Zoom, Meet or Webex link, if the meeting has one, and dismisses Outlook's own reminder like Dismiss does.
  - **Snooze**: 5 min, 15 min, or until 2 min before the start.
  - **Dismiss**: closes the banner and also dismisses Outlook's own reminder for that meeting, in every Outlook client.
- The menu-bar bell lists the meetings in the next 24 hours. Clicking a meeting that has a video icon opens its join link.

## Requirements

- An Apple Silicon Mac with macOS 14 or later.
- Microsoft Outlook for Mac with a work (Microsoft 365) account. Both modes work; the app detects which one Outlook is in:
  - **Legacy Outlook:** the app reads the calendar directly from Outlook.
  - **New Outlook:** the app reads the calendar from Microsoft 365. This needs a [one-time setup per organization](#new-outlook-one-time-setup-per-organization) by your IT admin, who then gives you two IDs.

## Install

1. Download `OutlookNotifier-arm64.zip` from the [latest release](https://github.com/turvas/outlook-notifyer/releases/latest) and unzip it.
2. Move `OutlookNotifier.app` to `/Applications`.
3. Open the app. It isn't notarized by Apple, so macOS blocks the first launch:
   - Go to System Settings → Privacy & Security, scroll down, click **Open Anyway** next to OutlookNotifier, and confirm.
   - Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/OutlookNotifier.app`
4. With Legacy Outlook: allow it to control Microsoft Outlook when asked. You can change this later in System Settings → Privacy & Security → Automation.
   With New Outlook: open **Settings…** in the app's menu, enter the **Application (client) ID** and **Directory (tenant) ID** from your IT admin, and click Save. Then choose **Sign in to Microsoft 365…** in the menu and sign in with your work account in the browser.

The app shows a bell in the menu bar; it has no Dock icon. To start it automatically, add it under System Settings → General → Login Items.

## New Outlook: one-time setup per organization

New Outlook mode needs an app registration in your organization's Microsoft Entra ID (Azure AD). An IT admin does this **once for the whole organization**; everyone in the organization then uses the same two IDs. Legacy Outlook doesn't need it.

1. Entra admin center → **App registrations** → **New registration**.
   - Name: `Outlook Notifier`
   - Supported account types: **Accounts in this organizational directory only** (single tenant).
   - Redirect URI: platform **Public client/native (mobile & desktop)**, value `outlooknotifier://auth`
2. **API permissions** → Add a permission → Microsoft Graph → **Delegated permissions** → `Calendars.ReadWrite`. Keep the default `User.Read`. (`offline_access` is requested at sign-in and needs no entry here.)
3. If users aren't allowed to consent to apps themselves, click **Grant admin consent for** *(your organization)*.
4. From the app's **Overview** page, give the **Application (client) ID** and the **Directory (tenant) ID** to the users. Each user enters them in the app under **Settings…**.

No client secret or certificate is needed. The app only accesses the signed-in user's own calendar. It needs write access solely so that **Dismiss** and **Join** can dismiss Outlook's reminder; it never changes meetings otherwise.

Organizations that set up an earlier version with `Calendars.Read` need to switch the permission to `Calendars.ReadWrite` (and grant consent again); users are then asked to sign in again.

## How up to date it is

- New Outlook: all changes appear within about a minute.
- Legacy Outlook: one-off meetings, and single meetings moved out of a recurring series, appear within about a minute. A new recurring series, or a change to a series' pattern, can take up to 15 minutes to appear.

## Limitations

- Only your main calendar is read; other calendars in your mailbox, such as per-person calendars, are ignored.
- New Outlook needs the one-time IT setup described above, and you may need to sign in again occasionally (for example after a password change).
- Legacy Outlook only:
  - Outlook must be running. The app never launches it.
  - Declined meetings aren't filtered out.
  - Recurring meetings organized in another time zone may show at the wrong time around midnight or daylight-saving changes.
- All-day events are listed in the menu but don't trigger a banner.
- Outlook's own reminder still pops up as well. **Dismiss** and **Join** in the banner close it; Snooze doesn't. To get only the app's banner, turn off calendar reminders in Outlook's settings.
- In Legacy Outlook, Dismiss and Join turn the reminder off for that meeting. For a recurring meeting this saves a change to that one occurrence in your calendar; the other occurrences keep their reminders.

Building from source and releasing: see [DEVELOPMENT.md](DEVELOPMENT.md).
