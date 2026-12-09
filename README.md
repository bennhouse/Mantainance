<p align="center">
  <img src="Resources/icon-preview.png" width="128" alt="Maintenance icon">
</p>

<h1 align="center">Maintenance</h1>

<p align="center">
  Keep an eye on your Mac and keep it tidy:<br>
  a system monitor, network traffic with a speed test, a junk cleaner and an app uninstaller, in one window.
</p>

<p align="center">
  <img src="docs/monitor.png" width="700" alt="Monitor in light mode">
</p>
<p align="center">
  <img src="docs/monitor-dark.png" width="700" alt="Monitor in dark mode">
</p>

Maintenance is a small native app (Swift, SwiftUI and AppKit) with the layout of Scene: a sidebar with the five sections (Uninstaller, Monitor, Network, Cleaner, Clean Lock), a toolbar with the buttons of the open section, and a bottom bar with the Mac's vital signs. Nothing is ever deleted in place: everything you remove goes to the Trash.

## Sections

### Monitor

- CPU load (user and system) with a history graph, load average and GPU use.
- Memory used out of the total, split into app, wired, compressed and cached memory, plus swap and the memory pressure the system reports.
- Load of every core, labelled E (efficiency) or P (performance) as macOS itself classifies them on Apple silicon.
- The apps using the most CPU and memory. Helper processes are added up under the app they belong to, so each app appears once.

### Network

- Live download and upload speed with a graph, the session's peaks and totals, and the totals since startup.
- **Speed test**: latency, download and upload against Cloudflare's speed test servers (speed.cloudflare.com), about 15 seconds. The upload sends only zeros.
- Connection details: active interfaces, local addresses, router and DNS. All read locally.
- The apps sending and receiving data right now (from `nettop`).

### Cleaner

Scans for junk and lets you review every item, with its path and size, before anything moves:

- leftovers of apps you uninstalled (start unchecked: they are found by analysis);
- orphaned startup items whose program no longer exists;
- caches (Apple's are listed but not selected), logs and crash reports;
- Xcode build products, simulator caches and device symbols;
- old iPhone and iPad backups (never preselected);
- screenshots you haven't opened in 30 days that still have the name macOS gave them;
- the Trash (emptying it is the only permanent action, and it is never preselected).

### Uninstaller

<p align="center"><img src="docs/uninstaller.png" width="600" alt="Uninstaller"></p>

- Every app in /Applications and ~/Applications, with its size, searchable and sortable by name, size or most recently opened.
- Pick an app (or drop one on the window) to see its files: caches, preferences, containers, saved state, logs, crash reports, plug-ins and helpers.
- Files matched by the app's identifier start checked; files matched only by its name start unchecked.
- If the app is open it is quit first. Everything goes to the Trash.
- System apps, apps inside other apps and Maintenance itself are refused.

### Clean Lock

<p align="center">
  <img src="docs/cleanLock.png" width="430" alt="Clean Lock section">
  &nbsp;
  <img src="docs/cleanlock-overlay.png" width="430" alt="Clean Lock overlay">
</p>

Locks the keyboard (system keys included), scrolling and trackpad gestures so you can wipe the Mac; the pointer and clicks keep working. The screen goes black, or a small indicator stays in the corner if you choose to keep the screen visible.

- Unlock by pressing Escape 5 times in a row (any other key, modifiers included, starts the count again; key repeat doesn't count; a pause over 6 seconds restarts it), or by clicking Unlock.
- Quitting Maintenance or switching user always unlocks. An unlock waits for a click in progress to be released, for at most 5 seconds.
- Needs the Accessibility permission; without it the keyboard is never locked.

### Bottom bar

On the left, the state of the open section: processes and uptime, connection or last speed test, what is selected, or how many apps are installed and how much they weigh in total. On the right, always: free disk space and the battery's charge, health (maximum capacity, as System Information shows it) and charge cycles. Values turn amber or rose only when they need attention (nearly full disk, low or worn battery).

## Efficiency

Readings follow what is on screen:

- **Always**, for the sidebar: total CPU and network counters (two system calls). Disk space and battery every 30 seconds, battery health every 5 minutes, for the bottom bar.
- **Only while their section is open**: memory, per-core load and GPU every reading, the app lists every 4 seconds (Monitor); `nettop` every 4 seconds and the connection details (Network).
- **Nothing** while the window is minimized, hidden or completely covered.

The interface uses fine-grained observation: each card, badge and half of the bottom bar redraws only when its own values change. Graphs are drawn with Canvas, and app icons are reduced once and cached.

Measured on an M1 (release build, window in front): about 2.5% of one core with Monitor open, under 1% on the other sections, nothing when covered.

## Safety

The cleaner and the uninstaller follow the rules of the tools they come from (see Credits):

- Review first: every item shows its full path and size; uncertain finds start unchecked.
- Trash, not delete. Files the system owns go through Finder, which asks for your administrator password.
- Never against a living app: a leftover's owner must not be installed, running, Apple's or related to any installed app. Ownership is checked again at removal time.
- Fixed roots only, no symbolic links followed, and each file is bound to the identity it had when it was scanned: if it changed, it stays.

## Permissions

All asked together in a welcome window on first launch (reopen it from Maintenance › Permissions…):

- **Full Disk Access** (optional): without it, app containers and device backups can't be read and are skipped. A banner in Cleaner and Uninstaller says so. macOS applies it only from the app's next launch: when it is on but not yet in effect, the banner offers to reopen Maintenance.
- **Automation of Finder**: asked the first time you empty the Trash or remove a file that needs an administrator password.
- **Accessibility**: for Clean Lock, which needs it to lock and unlock the keyboard.

The app makes no network connections except the speed test you start.

## Install

Download the DMG from the [Releases page](https://github.com/bennhouse/Maintenance/releases), open it and drag Maintenance to Applications. Maintenance is not notarized: the first time, open System Settings › Privacy & Security and click Open Anyway. Universal build (Apple Silicon and Intel), macOS 15 Sequoia or later.

## Build

Requires macOS 15 and Swift 6.

```bash
scripts/setup-signing.sh   # once: local signing identity, keeps permissions across rebuilds
scripts/build-app.sh       # build, sign, install in /Applications and launch
scripts/make-dmg.sh        # universal build packed in build/Maintenance-<version>.dmg
```

Tests:

```bash
swift build
.build/debug/Maintenance --selftest [--speedtest]          # reads and scans only, removes nothing
MAINTENANCE_FIXTURE_HOME=/tmp/maintenance-fixture .build/debug/Maintenance --fixture-test
```

`--fixture-test` builds a fake home folder, Library and Trash inside the given folder and runs a real clean and a real uninstall there only. `--snapshot <folder> [--dark]` saves a picture of each section.

## Credits and license

The monitoring, speed test, cleaner and uninstaller logic is adapted from [Vorssaint Utils](https://github.com/vorssaint/vorssaint-utils) by Vorssaint, licensed under the GNU GPL v3.0 or later. Maintenance is therefore released under the same license: see [LICENSE](LICENSE). It is not affiliated with Vorssaint and uses none of its name, icon or branding.
