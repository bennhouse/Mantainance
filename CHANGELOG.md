# Changelog

## Unreleased

- New icon, redrawn with the rest of the suite from one shared design (same glass parts, light, shadows and safe area on every icon).
- Uninstaller: no "Done" screen after removing an app. The app leaves the list with an animation and the view goes back to "Uninstall an App"; what was freed shows in the status bar.
- No scroll bars in lists.
- Icon all sage green (the gauge and wrench unchanged).
- No more live values next to the sections in the sidebar; Monitor and Network stop reading as soon as another section is shown.
- Network › Connection shows the name of the Wi-Fi network. macOS treats it as location data, so Maintenance asks for Location (once, at launch, and in the permissions window).
- Uninstaller: the "Select all" box is the same checkbox as the items below it.

## 1.0.1

- New icon: the suite's colour icons, Maintenance in grey and sage green.

## 1.0

- First release: Monitor (CPU, memory, cores, GPU, top apps), Network (live traffic, speed test, connection, apps on the network), Cleaner and Uninstaller, in a window with sidebar, toolbar and bottom bar.
- Readings follow what is visible: only the general ones for the sidebar and bottom bar, the rest while its section is open, nothing while the window is hidden.
- Pastel colours only for chart series and warnings.
- Icon in the style of Scene, TextHunter and ScreenControl: a gauge whose needle is a wrench.
- Welcome window on first launch that asks for all the permissions together; Full Disk Access granted while the app is open is detected and the app offers to reopen.
- Bottom bar: free space, battery charge, health and charge cycles on the right; the open section's state on the left (in Uninstaller: number of apps and their total size).
- Monitor: Processor and Cores side by side, Memory across the full width; core labels read from the system.
- Installed in /Applications by the build script.
- Clean Lock, from Vorssaint's Cleaning Mode: keyboard locked for cleaning, unlocked with Escape ×5 or a click, always unlocked on quit.
- Sidebar order: Uninstaller, Monitor, Network, Cleaner, Clean Lock.
- Installer (DMG).
