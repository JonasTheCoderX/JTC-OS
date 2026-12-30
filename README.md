# JTC OS 25H2

**JTC OS is Windows 11 25H2 Pro, set up the way it should have come out of the box:** no ads, no Copilot, no Edge if you don't want it, your browser already installed, and one place to change everything later. It has its own setup page, its own look and its own settings app.

It is still Windows underneath. Programs, games, drivers and Windows' monthly security updates work as usual.

> **Not released yet.** JTC OS is still being tested.

![Desktop with the Start menu open](docs/desktop.png)

## What's different from a normal Windows ISO

| | Normal Windows 11 ISO | JTC OS |
|---|---|---|
| **Languages** | One per ISO | 38 on one ISO; you pick one and only that one is installed |
| **Editions** | Home, Pro, Education and more | Pro only |
| **Options in setup** | None | Browser, type of PC, debloat level, account, updates |
| **Browser** | Edge | Chrome, Firefox, Brave, Vivaldi, Opera or Edge, installed from the ISO |
| **Account** | Microsoft account | Local account or Microsoft account |
| **Hardware check** | TPM 2.0, Secure Boot, supported CPU | Not required |
| **Extra apps** | Copilot, Teams, News, Clipchamp, Solitaire ... | Removed, see below |
| **Ads and suggestions** | In Start, Settings, Explorer and Search | Off |
| **Pins** | Filled with apps and placeholders | File Explorer, your browser, JTC OS Settings (Start) |
| **Look** | Light | Dark, with its own desktop, lock screen, setup and theme |
| **Drive encryption** | Can switch itself on | Never switches itself on (you can still turn it on) |
| **New Windows versions** | Installed when Microsoft offers them | Stays on 25H2, security updates continue |
| **After big updates** | Settings and apps can quietly come back | JTC OS Settings tells you and can undo it |

## Setup

First you pick the language, then the options. After that, Windows Setup continues as usual: you choose the disk yourself, and nothing is deleted before that.

![Language page](docs/setup-language.png)
![Options page](docs/setup-options.png)

### Browser

The one you pick is installed during setup, becomes the default for links, web pages and (where the browser supports it) PDFs, and takes the place of every Edge shortcut. Edge is uninstalled. The WebView2 runtime stays, because many programs need it. If you pick Edge, it stays.

If you pick Chrome, its ads features, AI features, telemetry and background mode are switched off too.

### Type of PC

| | |
|---|---|
| **Everyday** | Windows' normal power and mouse settings |
| **Gaming** | Game Mode, no background recording, hardware-accelerated GPU scheduling, no mouse acceleration, no Sticky Keys popup, High performance power plan on desktop PCs |
| **Low-end gaming** | Like Gaming, and also: no search indexing, no Store apps running in the background, no hibernation file, no reserved storage, Defender scans at low priority, no Game Bar, Memory Integrity off |

### Debloat level

| Level | Removes |
|---|---|
| **Light** | Copilot, Recall, Teams, Widgets, News, Weather, Clipchamp, Microsoft 365, Solitaire, To Do, Sticky Notes, Power Automate, Dev Home, Feedback Hub, Get Help, Quick Assist, face sign-in, old Windows tools |
| **Recommended** | Everything in Light, plus Xbox app, Game Bar, OneDrive, Outlook, Phone Link |
| **Maximum** | Everything in Recommended, plus Paint, Camera, Clock, Media Player |

"Old Windows tools" are Steps Recorder, Internet Explorer mode, Math Recognizer, PowerShell ISE, Windows Media Player Legacy, Fax and Scan, Print Management, the OpenSSH client and WMIC. The Microsoft Store always stays, so you can get any app back.

### Account and updates

- **Account:** a local account that stays on the PC, or a Microsoft account.
- **Windows updates:** automatic, or Windows asks before it downloads them.

## What's changed inside

- **Privacy:** diagnostic data at the lowest level Pro allows, telemetry services and tasks off, no advertising ID, no activity history, no feedback requests, no web results in Search.
- **No surprises:** Microsoft's gradual feature rollouts are off, Windows doesn't share updates with other PCs, and it doesn't sign you in by itself after an update.
- **Uninstalled means uninstalled:** if you uninstall a built-in app, it is removed for all accounts and doesn't come back for new ones.
- **Explorer:** file name extensions are shown.
- **First start:** no Windows Update page and no privacy or advertising questions in the way.

## JTC OS Settings

An app that looks and feels like Windows' own settings, for everything you may want to change later. It is in Start, in the Control Panel and in the right-click menu of the desktop.

- **Personalisation:** left-aligned taskbar, seconds in the clock, End task on the taskbar, classic right-click menu, file extensions, hidden files
- **Privacy:** suggestions, tips, ads, web search, advertising ID, Recall, diagnostic data
- **Gaming:** Game Mode, background recording, GPU scheduling, mouse acceleration, Sticky Keys
- **Updates:** turn automatic updates off, ask first, restart notifications, optional updates
- **System and built-in apps:** fast startup, status messages, uninstall built-in apps

Every switch can go back to Windows' default. The app is in English and German so far.

## JTC Updater

New tweaks and new versions of JTC OS Settings arrive through a small updater. It runs at startup on the lock screen, after Windows has finished its own updates, and only installs files that carry the project's signature. It is separate from Windows Update.

## Good to know

These changes have a price:

- **Drive encryption doesn't turn itself on.** On a laptop you carry around, turn BitLocker on yourself.
- **Low-end gaming turns Memory Integrity off.** That gives more performance and less protection, and a few anti-cheat programs require it to be on.
- **With automatic updates off, security updates stop as well** until you install them yourself.
- **PCs without TPM or with an unsupported CPU** are not supported by Microsoft for Windows 11.
- **25H2 won't get updates forever.** Moving to a newer Windows version will come with a new version of JTC OS.
- **You need your own Windows licence.** JTC OS contains no activation and no licence key, only Microsoft's public key that selects the Pro edition.

## In this repository

There is no ISO and no Windows file here, only what turns an original Windows 11 ISO into JTC OS.

| Folder | What's in it |
|---|---|
| `autounattend.xml`, `autounattend-lowend.xml` | Answer files with all setup scripts. They also work alone on a USB stick with a normal Windows ISO |
| `setup` | The setup page (C++). All its texts are in `texts.txt`, one section per language |
| `settings` | JTC OS Settings (C#, WPF) |
| `updater` | JTC Updater and the numbered updates |
| `browsers` | Installs the chosen browser and replaces Edge |
| `iso` | Builds the image, adds the languages and the look |
| `branding` | Desktop, lock screen and setup pictures, and the scripts that draw them |

**Translations:** corrections to `setup/texts.txt` are welcome. They haven't been checked by native speakers yet.

---

JTC OS is an independent project and is not affiliated with or endorsed by Microsoft. Windows is a trademark of Microsoft. The browsers belong to their makers.
