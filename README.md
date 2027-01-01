# JTC OS 25H2

**JTC OS is Windows 11 25H2 Pro, set up the way it should have come out of the box:** no ads, no Copilot, no Edge if you don't want it, your browser already installed, and one place to change everything later. It has its own setup page, its own look and its own settings app.

It is still Windows underneath. Programs, games, drivers and Windows' monthly security updates work as usual.

> **[Download the JTC OS Media Creation Tool](https://github.com/JonasTheCoderX/JTC-OS/releases/latest)**. This is the first release: back up your files before you install, and read what has not been tested yet [below](#get-jtc-os).

![Desktop with the Start menu open](docs/desktop.png)

## What's different from normal Windows

| | Normal Windows 11 | JTC OS |
|---|---|---|
| **Languages** | Chosen when you download it | 38 to choose from, also for the setup page; only the one you pick is installed |
| **Editions** | Home, Pro, Education and more | Pro only |
| **Options in setup** | None | Browser, type of PC, debloat level, account, updates |
| **Browser** | Edge | Chrome, Firefox, Brave, Vivaldi, Opera or Edge, installed during setup without a download |
| **Account** | Microsoft account | Local account or Microsoft account |
| **Hardware check** | TPM 2.0, Secure Boot, supported CPU | Not required |
| **Extra apps** | Copilot, Teams, News, Clipchamp, Solitaire ... | Removed, see below |
| **Ads and suggestions** | In Start, Settings, Explorer and Search | Off |
| **Pins** | Filled with apps and placeholders | File Explorer, your browser, JTC OS Settings (Start) |
| **Look** | Light | Dark, with its own desktop, lock screen, setup and theme |
| **Drive encryption** | Can switch itself on | Never switches itself on (you can still turn it on) |
| **New Windows versions** | Installed when Microsoft offers them | Stays on 25H2, security updates continue |
| **After big updates** | Settings and apps can quietly come back | JTC OS Settings tells you and can undo it |

## Get JTC OS

The **JTC OS Media Creation Tool** makes JTC OS on your own PC. It works like Microsoft's Media Creation Tool: choose a language and what you want, and it does the rest.

| | |
|---|---|
| **Create a USB stick** | For any PC. Starts on UEFI, or also on old PCs with a legacy BIOS |
| **Install on this PC** | Installs JTC OS on the PC you're using, without a stick |
| **Create an ISO file** | For virtual machines |

![JTC OS Media Creation Tool](docs/media-creation-tool.png)

1. It downloads Windows 11 25H2 in your language from Microsoft's own server and checks that the file is complete and unchanged.
2. It downloads the browsers from their makers and checks their signatures. For "Install on this PC" that's only the one you picked.
3. It removes the unwanted apps and old Windows features and adds the setup page, the look, JTC OS Settings and JTC Updater.
4. It writes JTC OS to the USB stick or the ISO file, or restarts and installs it on this PC. A stick is erased for that. That's the last step, and it asks you first.

**You need:** a PC with Windows 11, about 35 GB of free space while it works (37 GB for installing on this PC), a USB stick with 16 GB or more if you want one, and an internet connection (it downloads about 6.6 GB).

**UEFI or legacy BIOS:** the default is UEFI (GPT), which is right for almost every PC. For old PCs with a legacy BIOS there is an MBR option.

**Install on this PC:** you pick all options in the tool. Your old files are kept in the folder `Windows.old`, but programs have to be installed again. **Back up your files first.** It doesn't work on drives encrypted with BitLocker; the tool tells you before it changes anything.

The tool always uses the same Windows version, build 26200.8037, because that's the one JTC OS is tested with. Later security updates come through Windows Update as usual.

**"Unknown publisher":** Windows shows this when you start the tool, and may warn about it, because it isn't signed with a paid certificate. Only download it from this repository.

> [!WARNING]
> **Not tested yet.** These may work, but nobody has checked:
>
> - **Most real PCs:** JTC OS has mainly been tested in virtual machines and on very few real PCs. Other hardware and its drivers may behave differently.
> - **Rufus:** writing the ISO file to a stick with Rufus. If you try it, leave every option in its "Windows User Experience" window off (local account, no TPM check, privacy questions and so on). Rufus makes those changes with an answer file of its own, and that can get in the way of the one JTC OS needs for its setup.
> - **Ventoy:** starting the ISO file from a Ventoy stick, also with Ventoy's own options for Windows and its auto install plugin.
> - **Other programs that make USB sticks.**
>
> The tested way is to let the JTC OS Media Creation Tool create the stick.

Don't start `setup.exe` from the stick inside Windows. JTC OS can't be installed that way, and it only shows a message that says so.

## Setup

Start the PC from the USB stick and pick your options. Then you choose where JTC OS goes: erase a whole drive, or install over an existing Windows and keep its files in `Windows.old`. Nothing is selected for you, and nothing is deleted before you confirm it. **Back up your files first.**

The installation itself is done by Windows' own Setup, in the background.

![Options page](docs/setup-options.png)

![Disk page](docs/setup-disk.png)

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
- **Uninstalled means uninstalled:** if an administrator uninstalls a built-in app, it is removed for all accounts and doesn't come back for new ones. For everyone else it's only removed from their own account.
- **Explorer:** file name extensions are shown.
- **First start:** no Windows Update page and no privacy or advertising questions in the way.

## JTC OS Settings

An app that looks and feels like Windows' own settings, for everything you may want to change later. It is in Start, in the Control Panel and in the right-click menu of the desktop.

- **Personalization:** left-aligned taskbar, seconds in the clock, End task on the taskbar, classic right-click menu, file extensions, hidden files, File Explorer opens to This PC, item check boxes
- **Privacy and suggestions:** suggestions, tips, ads, web search, advertising ID, Recall, diagnostic data, activity history, feedback requests
- **Gaming:** Game Mode, background recording, GPU scheduling, mouse acceleration, Sticky Keys
- **Windows Update:** turn automatic updates off, ask first, restart notifications, optional updates, sharing updates with other PCs
- **System:** fast startup, status messages, automatic sign-in after updates, Microsoft Defender
- **Built-in apps:** uninstall every app that Windows, your PC maker or drivers set up for all accounts, also those your own account doesn't have

Every switch can go back to Windows' default. The app works with mouse, keyboard and touch, and is in English and German so far.

It is part of the system, like JTC Updater: both are in `C:\Windows\JTC OS` and have no entry under Installed apps. The files belong to SYSTEM. Everyone else, administrators included, can only read and run them.

## JTC Updater

New tweaks and new versions of JTC OS Settings arrive through a small updater. It runs at startup on the lock screen, after Windows has finished its own updates, and only installs files that carry the project's signature. It is separate from Windows Update.

From the first release on, changes mainly come this way. That's why there is rarely a new version of the Media Creation Tool, and an old USB stick or ISO stays fine: after the first restart, the updater installs everything that is newer, in order.

At every start it also checks whether Windows changed something on its own. If removed apps were put back, or a Windows update reset system settings of JTC OS, it repairs that and shows it in its window. What you changed yourself stays, and so do apps you got from the Store.

## Good to know

These changes have a price:

- **Drive encryption doesn't turn itself on.** On a laptop you carry around, turn BitLocker on yourself.
- **Low-end gaming turns Memory Integrity off.** That gives more performance and less protection, and a few anti-cheat programs require it to be on.
- **Microsoft Defender is on.** The switch in JTC OS Settings can turn off real-time scanning (turn off Tamper Protection in Windows Security first). Defender’s background service keeps running — Windows won’t let it be fully stopped from a running system — so the switch shows a note with a link to a third-party tool for removing it completely.
- **Fast startup is off**, so JTC Updater runs every time you turn the PC on. If you turn it on, the updater only runs after a restart.
- **With automatic updates off, security updates stop as well** until you install them yourself.
- **PCs without TPM or with an unsupported CPU** are not supported by Microsoft for Windows 11.
- **25H2 won't get updates forever.** Moving to a newer Windows version will come with a new version of JTC OS.
- **You need your own Windows licence.** JTC OS contains no activation and no licence key, only Microsoft's public key that selects the Pro edition.

## In this repository

There is no ISO and no Windows file here, only what turns an original Windows 11 into JTC OS. Windows itself always comes from Microsoft.

| Folder | What's in it |
|---|---|
| `autounattend.xml`, `autounattend-lowend.xml` | Answer files with all setup scripts. They also work alone on a USB stick with a normal Windows ISO |
| `setup` | The setup page (C++). All its texts are in `texts.txt`, one section per language |
| `settings` | JTC OS Settings (C#, WPF) |
| `updater` | JTC Updater and the numbered updates |
| `browsers` | Installs the chosen browser and replaces Edge |
| `media-tool` | JTC OS Media Creation Tool |
| `iso` | Builds an image with several languages, adds the look |
| `branding` | Desktop, lock screen and setup pictures, and the scripts that draw them |

**Translations:** corrections to `setup/texts.txt` are welcome. They haven't been checked by native speakers yet.

---

JTC OS is an independent project and is not affiliated with or endorsed by Microsoft. Windows is a trademark of Microsoft. The browsers belong to their makers.
