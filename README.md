<div align="center">
<img src="docs/icon.png" width="96" alt="">

# Notchito

Your music, reminders, files and Claude Code in the MacBook notch.<br>
Free, open source, and nearly invisible to your battery.

[**Download**](../../releases/latest/download/Notchito.zip) · [Install in 2 minutes](#install) · [Português](README.pt.md)

<img src="docs/preview.png" width="760" alt="The closed notch showing an album cover, and the open panel with music, reminders and Claude">

<sub>Illustration of the interface.</sub>
</div>

## What it does

Move the pointer to the notch and it opens. Move away and it closes.

- **Spotify:** cover and sound bars in the closed notch, with play, skip and seek in the open one.
- **Reminders:** see what's next, tick it off or add one.
- **Files and AirDrop:** drag a file towards the notch, then keep it there for later or send it by AirDrop.
- **Clipboard history:** the last 50 things you copied, one click away.
- **Study timer:** 5, 25 or 50 minutes, visible while it runs.
- **Claude Code:** tells you when Claude needs an answer or has finished. Off until you turn it on.

It speaks English, and Portuguese on a Mac set to Portuguese.

## Install

You need macOS 14 or later. It's made for MacBooks with a notch.

1. [Download **Notchito.zip**](../../releases/latest/download/Notchito.zip) and double-click it to unzip. On the releases page, "Source code" is not the app.
2. Drag **Notchito** to your **Applications** folder and open it.
3. macOS will say it can't verify the app. Click **Done**, not "Move to Bin".
4. Open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. Confirm.

You only do steps 3 and 4 once. Then move the pointer to the notch.

**Why the warning?** Apple checks apps only for developers who pay 99 USD a year, and this is a free project without that. The code is all here, and the download is [built by GitHub](../../actions) from it. If you'd rather not trust the download, [build it yourself](#build-it-yourself).

### Permissions

macOS asks for each one when you first use that feature. You can say no and the rest still works.

| Permission | What for |
| --- | --- |
| Control Spotify | Cover, position and buttons |
| Reminders | Show, complete and add reminders |
| Paste from other apps | Clipboard history |

### If something doesn't work

- **Nothing in the notch:** the app has no window or Dock icon. Move the pointer to the notch.
- **No music:** only the Spotify desktop app works, not the web player. Check System Settings > Privacy & Security > Automation.
- **Mission Control opens when I drag a file:** drop it as soon as the panel opens, before you touch the top of the screen.
- **To quit:** open the notch, click the gear, then **Quit Notchito**.

Anything else, [open an issue](../../issues) with your Mac model and macOS version.

## Privacy

No account, no analytics. The app goes online only to download the album cover. Clipboard history stays in memory and is gone when you quit, and items that password managers mark as private are skipped. Files you keep in the notch are copies, in `~/Library/Application Support/Notchito`.

Claude alerts add [hooks](https://code.claude.com/docs/en/hooks) to `~/.claude/settings.json`, after saving a copy next to it. They pass on the session, folder and tool name, never your prompts. They work for Claude Code sessions on your Mac, not for normal chats.

## How light is it?

On a MacBook Air M5 with macOS 27: about 0.02% CPU at rest, about 0.13% over a minute with music for part of it, and 29 MB of memory. Spotify and Claude tell the app when something changes, so it doesn't keep asking.

## Tested on

So far, only a MacBook Air M5 with macOS 27. The download is also built for Intel and for macOS 14 and later, but nobody has tried those yet. If you do, please [say how it went](../../issues).

## Build it yourself

You need Apple's command line tools (`xcode-select --install`), not the whole of Xcode. It has to be a recent version, with Swift 5.10 or later.

```sh
git clone https://github.com/Manu01873/Notchito.git
cd Notchito
./build.sh install
```

`Sources/NotchCore` holds the logic, `Sources/Notchito` the app, and `swift run NotchChecks` runs the checks. Pull requests are welcome.

## Uninstall

Turn off Claude alerts in the app's settings if you use them, quit, then delete Notchito from Applications and the folder `~/Library/Application Support/Notchito`.

## Licence

[MIT](LICENSE). Written with [Claude Code](https://claude.com/claude-code). Not affiliated with Apple, Spotify or Anthropic.
