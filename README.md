# ChargeLight

A featherweight, headless macOS app that extracts **all** of [Veylit](https://github.com/code-savan/veylit)'s **Living Light** screen animations — built as a standalone Xcode project designed to sit alongside **Vorssaint** (or any other Dynamic Island app) with zero overlap and zero idle load.

## Included animations

- **Plug-in edge light (`1.45s`):** Mint/cyan/pearl braided threads race from the charger side around the top corner to the MacBook notch, with ripple splash and soft halo.
- **Unplug edge light (`0.9s`):** Warm amber/orange/red current runs back down to the charger side with drifting ember specks.
- **Wake / unlock animations (drawn at 1x scale over the screen):**
  - **Silk (`1.25s`, default):** Iridescent midnight silk folds drawn smoothly upward through the notch with shimmering sparkles.
  - **Ripple (`1.15s`):** Organic soap-bubble ring drops from the notch and clears the dark outward.
  - **Sunrise (`1.35s`):** Curved golden horizon sunrise with sunbeams and twinkling stars.
  - Supports `rotate` to cycle through all three styles automatically.
- **Ambient glow moments (`0.9s`, top edge strip only):**
  - **Low battery (warm amber):** Soft glow around the notch when battery drops to `≤ 20%` while on battery.
  - **Bluetooth headphones connecting (cool mint/cyan):** Soft glow when AirPods, Beats, or other Bluetooth headphones become the active CoreAudio output (zero Bluetooth permission prompt).
- **Reduce Motion:** Swaps travelling streaks and full-screen wake veils for a soft halo glow around the notch.

## Removed (zero Dynamic Island bloat)

- Dynamic Island / notch pill window and `LiquidLevel` HUD animation (leaves Vorssaint untouched).
- Menu bar icon, Dock icon, Settings window, and SwiftUI runtime.
- Media adapter, Bluetooth scanning/permissions, Calendar, Clipboard, Drop, Notes, Spaces, Privacy, updater, polling timers, and permanent global mouse monitors.

## Idle footprint

Between reactions, ChargeLight holds **no window**, **no Metal layers**, **no display link**, **no timers**, and **no global event monitors**. It waits purely on event-driven OS callbacks (`IOPSNotificationCreateRunLoopSource`, CoreAudio default-output listener, and workspace sleep/wake/lock notifications). The precompiled Metal shader (`ChargeLight.metal` → `default.metallib`) loads without spawning `MTLCompilerService`.

Fullscreen detection runs only when a power or wake event fires. A temporary mouse-move failsafe monitor is attached **only while the display is covered/locked** so the black veil can never outlive the lock screen, and is removed immediately on unlock.

## Build & Run in Xcode

Requires **macOS 14.0+** and **Xcode 15+**.

1. Open `ChargeLight.xcodeproj` in Xcode.
2. Select the **ChargeLight** scheme (runs `Release` by default with ad-hoc local signing — no Apple Developer account required).
3. Press **⌘R** to build and run (`LSUIElement` — runs silently with no Dock or menu bar icon).
4. Run unit tests anytime with **⌘U** (`ChargeLightTests`).

To start it automatically at login, copy the built `ChargeLight.app` to `/Applications` and add it under **System Settings → General → Login Items**.

## Preview & Control

Trigger previews or quit cleanly from Terminal using the `chargelight://` URL scheme (or reopen `ChargeLight.app` in Finder/Spotlight to preview plug-in):

```sh
open chargelight://plugin
open chargelight://unplug
open chargelight://wake
open "chargelight://wake?style=silk"
open "chargelight://wake?style=ripple"
open "chargelight://wake?style=sunrise"
open chargelight://glow
open "chargelight://glow?warm=1"
open chargelight://quit
```

Optional launch flags (useful in Xcode Run Arguments): `--preview`, `--preview-unplug`, or `--preview-wake`.

## Optional Preferences

Configure behavior via `defaults` (no UI chrome):

```sh
# Charger side: auto (default) | left | right | both
defaults write com.chargelight.mac chargerSide -string auto

# Wake / unlock animation: enabled by default
defaults write com.chargelight.mac wakeAnimation -bool true

# Wake style: silk (default) | ripple | sunrise | rotate
defaults write com.chargelight.mac wakeStyle -string silk

# Play warm reverse light on unplug (default: true)
defaults write com.chargelight.mac unplugAnimation -bool true

# Soft warm glow when battery crosses <= 20% while unplugged (default: true)
defaults write com.chargelight.mac lowBatteryGlow -bool true

# Soft cool glow when Bluetooth headphones connect as active output (default: true)
defaults write com.chargelight.mac headphonesGlow -bool true

# Allow charging/moment edge light over full-screen apps (default: false)
defaults write com.chargelight.mac allowFullscreen -bool false

# Automatically match Vorssaint's compact Dynamic Island size at animation start (default: true)
defaults write com.chargelight.mac autoDetectIsland -bool true

# Optional: force a fixed width/height (points) or adjust horizontal width (+/- points)
# defaults write com.chargelight.mac islandWidth -float 320
# defaults write com.chargelight.mac islandHeight -float 34
defaults write com.chargelight.mac islandPadding -float 0

# Display target: automatic (default, prefers built-in notched display) or a CGDirectDisplayID
defaults write com.chargelight.mac preferredDisplay -string automatic
```

## Layout

```text
ChargeLight.xcodeproj/   Standalone Xcode project & shared scheme
ChargeLight/
  main.swift             Minimal AppKit entry point
  AppDelegate.swift      Accessory policy, sleep/wake/lock/power/audio wiring, URL actions
  Preferences.swift      UserDefaults keys
  PowerMonitor.swift     Event-driven IOKit power-source & low-battery listener
  AudioDeviceMonitor.swift Zero-permission CoreAudio Bluetooth output listener
  ScreenGeometry.swift   Target display, hardware notch rect, lock & fullscreen checks
  ChargerSide.swift      Model & MagSafe side detection
  LightScore.swift       WakeStyle, uniform struct (25 floats) & timing curves
  LightRenderer.swift    Precompiled Metal pipeline loader
  ChargeLight.metal      Charging, unplug, silk, ripple, sunrise & halo Metal shader
  LivingLight.swift      Transient click-through NSPanel + CAMetalLayer strips/veil
  Info.plist             LSUIElement, chargelight:// scheme, auto-termination disabled
  Assets.xcassets/       macOS AppIcon set
ChargeLightTests/
  LightTests.swift       Layout, timing, side detection, low-battery, cleanup & Metal tests
```

## License

MIT License — see [LICENSE](LICENSE). The shaders, timing curves, and charger-side detection are adapted from [Veylit](https://github.com/code-savan/veylit) (`Copyright (c) 2026 Veylit contributors`).
