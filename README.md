# barepane

Scripts that turn Microsoft's official Windows 11 ISO into a minimal Windows 11 Pro:
no bloatware, as little telemetry as Windows Pro allows without breaking it, a black
desktop, and a small command to turn features back on when you want them.

This repo contains **scripts only**. You download Windows from Microsoft and need your
own Windows 11 Pro license.

> **Status: early.** Tested with Windows 11 26H2 (build 26300.9457) in a Hyper-V VM.
> The real-PC version (`-Target PC`) has **not been tested on real hardware yet**.
> Try it in a VM first, and back up anything you care about.

## What you need

- Windows 11 on the PC you build with, and an administrator account
- About 60 GB free on an NTFS drive, plus about 30 GB if you make the test VM
- The official Windows 11 ISO (step 2)
- `oscdimg`, Microsoft's free ISO tool (step 3)
- **For the test VM:** Hyper-V, which needs Windows Pro, Enterprise or Education, and
  virtualization turned on in your BIOS/UEFI
- **For a real PC:** a USB stick of 16 GB or more, and [Rufus](https://rufus.ie)

To turn on Hyper-V, run this in PowerShell as administrator, then restart:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All
```

## Build it

**1. Get the scripts.** Download this repo (**Code > Download ZIP**) and extract it to
`C:\barepane`. Avoid paths with spaces.

**2. Get Windows.** Go to <https://www.microsoft.com/software-download/windows11>, find
**Download Windows 11 Disk Image (ISO) for x64 devices**, and choose **English (United
States)**. Save the ISO in `C:\barepane\iso`.

**3. Open PowerShell as administrator** and install the ISO tool (only needed once):

```powershell
winget install --id Microsoft.OSCDIMG -e --source winget
```

**4. Build the test version:**

```powershell
cd C:\barepane
powershell -ExecutionPolicy Bypass -File .\Build.ps1
```

This takes around 10 minutes on a fast PC. The ISO ends up in `C:\barepane\out`.

## Try it in a VM

```powershell
powershell -ExecutionPolicy Bypass -File .\New-TestVM.ps1
```

This creates a Hyper-V VM called `barepane-test` and installs Windows by itself. You
end up at the desktop, signed in as `user` with a blank password.

Running it again **deletes that VM and starts fresh**. To keep the old one, add
`-Name another-name`.

To try changes to the scripts or the menu in a running VM without building again:

```powershell
powershell -ExecutionPolicy Bypass -File .\Update-TestVM.ps1
```

> **`barepane-VM-WIPES-DISK.iso` erases the disk without asking.** It shuts down if it
> isn't running in a Hyper-V VM, but still don't use it on a real PC.

## Put it on a real PC

**1. Build the real-PC version.** This one asks which disk to install to:

```powershell
powershell -ExecutionPolicy Bypass -File .\Build.ps1 -Target PC -UserName yourname
```

**2. Optional: test it in a VM first.** Press a key when it says
*Press any key to boot from CD or DVD*:

```powershell
powershell -ExecutionPolicy Bypass -File .\New-TestVM.ps1 -Name barepane-pc -Iso C:\barepane\out\barepane-PC.iso
```

**3. Write it to USB with the latest [Rufus](https://rufus.ie).** This erases the USB stick.

1. **Device:** your USB stick
2. **Boot selection:** click **SELECT** and choose `C:\barepane\out\barepane-PC.iso`
3. **Partition scheme:** GPT
4. **Target system:** UEFI (non CSM)
5. Leave the rest alone and click **START**
6. When Rufus offers to customize the Windows installation, **untick every box**. Those
   options add a second answer file that can override the one in this ISO.

**4. Install.** Back up the PC, restart it, and open its boot menu (often F12, F11, F8
or Esc) to pick the USB stick. Choose the disk carefully: **whatever you delete or
format there is gone.**

Setup doesn't need internet. Your account starts with a blank password, and Windows
makes you set one the next time you sign in.

### Network or other drivers

If a PC needs drivers that Windows doesn't include, put the extracted driver folders
(with `.inf` files) in `drivers` before building. To copy all drivers from a PC that
already works, run this there as administrator:

```powershell
Export-WindowsDriver -Online -Destination C:\barepane\drivers
```

## After installing

Open **barepane** from the Start menu, or run `bp ui`. Tick what you want and click **Apply**.

![The barepane window](docs/ui.png)

Prefer typing? Open PowerShell (it's on the taskbar). The command is `barepane`, or `bp` for short:

| Command | What it does |
|---|---|
| `bp ui` | Opens the window |
| `bp list` | Shows what you can turn on, and what is on |
| `bp enable store hyperv` | Turns things on |
| `bp enable linux` | Turns on a pack (see below) |
| `bp disable store` | Turns things off again |
| `bp check` | Reports on apps, settings and telemetry |
| `bp cleanup` | Removes apps that came back, for example after a feature update |
| `bp trim` | Deletes replaced Windows Update files |

### Packs

Nothing here is on until you ask for it. A pack turns on several things at once:

| Pack | What's in it |
|---|---|
| `basics` | Notepad with tabs, Calculator, Photos, Snipping Tool |
| `linux` | Terminal, PowerShell 7, sudo, WSL, Git, Neovim, fastfetch, long file paths |
| `admin` | RSAT, Hyper-V, Windows Sandbox, Sysinternals |
| `gaming` | Steam, Xbox app, Visual C++ runtime |
| `tweaks` | Delayed updates, End task on the taskbar, hidden files, full right-click menu, long file paths |

Change them or add your own in `config\packs.txt`.

- **`sudo`** runs in the same window, like on Linux. Microsoft's default opens a new window, which is
  [a bit safer](https://learn.microsoft.com/windows/advanced-settings/sudo/): `sudo config --enable forceNewWindow`.
- **`update-delay`** also delays security fixes by 4 days. That gives Microsoft time to pull a bad update.

## The custom desktop (optional)

Tiling windows, a slim black bar and a keyboard launcher, in the spirit of i3. It's off
unless you ask for it. **It hasn't been tested on a full install yet, so try it in a VM.**

![The bar](docs/desktop-bar.png)

![The launcher](docs/desktop-launcher.png)

Build it in:

```powershell
powershell -ExecutionPolicy Bypass -File .\Build.ps1 -CustomDesktop
powershell -ExecutionPolicy Bypass -File .\New-TestVM.ps1 -Iso C:\barepane\out\barepane-VM-WIPES-DISK-desktop.iso
```

It works with `-Target PC` too. Or turn it on and off later: `bp enable desktop` and `bp disable desktop`.

| Keys | What they do |
|---|---|
| Alt+Space | Launcher: apps, commands, lock, restart |
| Alt+Enter | PowerShell |
| Alt+H J K L | Move between windows |
| Alt+Shift+H J K L | Move the window |
| Alt+1 to 9 | Go to a workspace |
| Alt+Shift+1 to 9 | Send the window to a workspace |
| Alt+- and Alt+= | Narrower, wider |
| Alt+Shift+F | One window at a time |
| Alt+Shift+Space | Float the window |
| Alt+Shift+Q | Close the window |
| Alt+Shift+R | Load your settings again |
| Alt+Shift+E | Tiling off or on |

Your settings are in `%USERPROFILE%\.config\barepane`: `keys.txt` for the hotkeys and
`komorebi.json` for gaps, colors and layouts.

- **The normal desktop is still there.** The taskbar hides itself: touch the bottom of the screen to see it.
- **Windows running as administrator aren't tiled,** including the barepane window. They float on top.
- **What it's made of:** [komorebi](https://github.com/LGUG2Z/komorebi) does the tiling. The bar, launcher and
  hotkeys are one small program, `scripts\Desktop.cs`, compiled on your PC with the compiler built into Windows.
- **Personal use only.** [komorebi's license](https://github.com/LGUG2Z/komorebi/blob/master/LICENSE.md) doesn't
  allow using it at work without paying for it.

## Change what's in it

Edit these before building:

| File | What it controls |
|---|---|
| `config\apps.txt` | Apps to remove or keep |
| `config\packs.txt` | Packs for `bp enable` |
| `config\features.txt` | Optional Windows parts and services |
| `config\telemetry.txt` | Telemetry services and tasks |
| `config\registry.csv` | Privacy and ad settings, with a reason for each |
| `config\look.csv` | Dark mode, taskbar, Start menu, lock screen |
| `config\keys.txt`, `config\komorebi.json` | Starting settings for the custom desktop |

## Good to know

- **Kept:** Defender, Windows Update, Edge, WebView2, winget, PowerShell and the classic
  Notepad.
- **Removed but easy to add back:** Terminal, the new Notepad, Calculator and Photos. For
  example, `bp enable terminal calculator`.
- **Some data still goes to Microsoft.** Windows Update, activation and Defender's cloud
  protection are left on.
- **Yearly feature updates may not be offered,** because the compatibility check behind
  them is telemetry and is turned off.
- **You can't join the Windows Insider Program** from this install: it needs optional
  diagnostic data.
- **Snipping Tool is removed** because it can record the screen. Get it back with
  `barepane enable snipping`.
- **Activation:** a PC that already had Windows 11 Pro activated should reactivate
  once it's online. The key in the answer file is Microsoft's generic one. It picks the
  Pro edition and doesn't activate anything.

To put the telemetry services and tasks back to the Windows defaults:

```powershell
powershell -ExecutionPolicy Bypass -File C:\barepane\scripts\Telemetry.ps1 -Undo
```

## If something goes wrong

- **The build stops:** read the newest file in `logs`. Running `Build.ps1` again cleans
  up after a failed run.
- **The first sign-in looks wrong:** check `C:\barepane\logs` inside the new Windows.
- **The custom desktop misbehaves:** run `bp disable desktop`. Its log is `%LOCALAPPDATA%\barepane\desktop.log`.

## Legal

Don't share the ISOs you build: Microsoft's license doesn't allow redistributing
Windows. This project isn't affiliated with or endorsed by Microsoft. Use it at your
own risk.
