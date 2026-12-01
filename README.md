# Slack Notifier

A macOS menu bar app that mirrors the Slack desktop app’s Dock badge. The red badge shows single-digit counts and displays `9+` for larger counts.

## Requirements

- macOS 12 or later
- The Slack desktop app
- Xcode to build from source

## Build

Install the full **Xcode** app from the Mac App Store and open it once to finish setup. Apple's standalone Command Line Tools do not include the `xcodebuild` support this project needs. If your active developer directory is `/Library/Developer/CommandLineTools`, select Xcode:

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
xcodebuild -version
```

Use your Xcode installation's path if it is installed elsewhere.

From the project folder, run:

```sh
./scripts/build-slack-notifier.sh
```

You can also open `SlackNotifier.xcodeproj` in Xcode and select the **Slack Notifier** scheme. Xcode resolves Swift Package Manager dependencies on the first build. The project currently fetches SwiftUI-Introspect over GitHub SSH.

The script creates `dist/Slack Notifier.app` and `dist/Slack Notifier.zip`. It signs the app ad hoc for local use. `dist/` is ignored by Git.

## Install and use

1. Move `Slack Notifier.app` to Applications and open it.
2. Right-click the menu bar icon and choose **Dock Badge Access…** for permission setup. The app does not request global Accessibility trust at launch. See the minimum-access instructions below.
3. Make sure the Slack desktop app is showing its unread badge in the Dock. The notifier mirrors the badge Slack provides.

Click the menu bar icon to open Slack. Right-click or Option-click for Quit and Dock badge access help.

## Minimum permissions

Opening Slack requires no special permission. Reading the badge uses the Accessibility API against **Dock** (`com.apple.dock`), not Slack’s windows. The app only reads Dock attributes and observes Dock changes; it does not perform Accessibility actions, inspect other apps’ windows, or monitor keyboard input. Full Disk Access, Screen Recording, Input Monitoring, and Automation permissions are not required.

On **macOS 27.3 and later**, in **System Settings → Privacy & Security → System & App Protection Override**, add Slack Notifier and choose access to **specific apps**, rather than **Bypass System Protections**. If macOS allows selecting **Dock** (`/System/Library/CoreServices/Dock.app`), choose only Dock, with **At Any Time** access for background badge checks. Selecting only Slack will not grant access to the badge hosted by Dock.

Dock-only access must be verified on the macOS version you use: Apple documents selecting specific apps, but does not guarantee that Dock is an eligible target. If Dock cannot be selected or badge reads fail, leave the broad override disabled. The app will still open Slack, but cannot show its count with that restriction. There is no permission-free badge fallback. See [Apple’s permission guidance](https://support.apple.com/en-us/149699).

On **older macOS versions**, enable Slack Notifier under **Accessibility** (called **Device Control and Data Access** on some versions). These versions grant broader Accessibility access; the app cannot narrow that system permission to Dock. You can decline it and still use the icon to open Slack.

The app detects access by attempting Dock reads, rather than requiring global Accessibility trust. If reading is denied or Dock is unavailable, it clears the displayed count, keeps the menu icon available, and offers setup help. It retries automatically when permissions change or Dock restarts.

Updating the app does **not** revoke permissions previously granted. To replace a broad override, remove Slack Notifier from that permission list, add it again, and select specific apps. If an updated build loses access, re-add the app from Applications.

To verify a restricted setup:

1. Remove any existing broad override and grant only Dock access, if available.
2. With Slack displaying a numeric Dock badge, confirm the menu bar count matches and follows badge changes while Slack is in the background.
3. Revoke Dock access. Confirm the count disappears, the icon remains available, and clicking it still opens Slack.
4. Restore Dock access and confirm the count returns without relaunching Slack Notifier. Also confirm recovery after Dock restarts or the Mac wakes.

## Credits

Based on [Doll](https://github.com/xiaogdgenuine/Doll) by xiaogdgenuine and contributors. Slack artwork belongs to its respective rights holder.
