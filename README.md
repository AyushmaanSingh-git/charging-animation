# ChargeLight

A featherweight, headless macOS app that extracts **only** [Veylit](https://github.com/code-savan/veylit)'s charging edge-light animation — built as a standalone Xcode project designed to sit alongside **Vorssaint** (or any other Dynamic Island app) with zero overlap and zero idle load.

## What's included (and removed)

- **Included:**
  - Mint/cyan/pearl braided edge light racing from the charger side around the top corner to the MacBook notch on plug-in (`1.45s`), with ripple splash and soft halo.
  - Warm amber/orange/red reverse edge light and drifting ember specks on unplug (`0.9s`).
  - Automatic `Reduce Motion` support (swaps edge streak for a soft halo glow around the notch).
  - Automatic charger-side detection (left-only MacBooks + live MagSafe IORegistry check).
  - Extended Display P3 / EDR rendering on the low-power GPU using a **precompiled** Metal shader (`ChargeLight.metal` → `default.metallib`, zero runtime shader compilation).
- **Removed:**
  - Dynamic Island / notch pill window and liquid-level HUD animation (leaves Vorssaint completely untouched).
  - Menu bar icon, Dock icon, Settings window, and SwiftUI runtime.
  - Wake animations (`Silk`, `Ripple`, `Sunrise`), media adapter, Bluetooth, Calendar, Clipboard, Drop, Notes, Spaces, Privacy, updater, timers, and global mouse monitors.

## Idle footprint

Between charging events, ChargeLight holds **no window**, **no Metal layers**, **no display link**, **no timers**, and **no global event monitors**. It sleeps on the main run loop waiting purely for the kernel `IOPSNotificationCreateRunLoopSource` callback from IOKit. The overlay panel, edge-strip `CAMetalLayer`s, and `CADisplayLink` are created only for the ~0.9–1.45s animation and torn down immediately afterward.

Fullscreen detection runs only at the instant a power event fires.

## Build & Run in Xcode

Requires **macOS 14.0+** and **Xcode 15+**.

1. Open `ChargeLight.xcodeproj` in Xcode.
2. Select the **ChargeLight** scheme (runs `Release` by default with ad-hoc local signing — no Apple Developer account required).
3. Press **⌘R** to build and run.
   - Because there is no Dock icon and no menu bar icon (`LSUIElement`), it launches silently in the background.
4. Run unit tests anytime with **⌘U** (`ChargeLightTests`).

To keep it running permanently, copy the built `ChargeLight.app` to `/Applications` (via **Product → Archive** or from DerivedData / **Product → Show Build Folder in Finder**) and add it under **System Settings → General → Login Items**.

## Preview & Control

Trigger previews or quit cleanly from Terminal using the `chargelight://` URL scheme (or reopen `ChargeLight.app` in Finder/Spotlight to preview plug-in):

```sh
open chargelight://plugin
open chargelight://unplug
open chargelight://glow
open "chargelight://glow?warm=1"
open chargelight://quit
```

Optional launch flags (useful in Xcode Run Arguments): `--preview` or `--preview-unplug`.

## Optional Preferences

Configure behavior via `defaults` (no UI chrome):

```sh
# Charger side: auto (default) | left | right | both
defaults write com.chargelight.mac chargerSide -string auto

# Allow edge light over full-screen apps (default: false)
defaults write com.chargelight.mac allowFullscreen -bool false

# Play warm reverse light on unplug (default: true)
defaults write com.chargelight.mac unplugAnimation -bool true

# Display target: automatic (default, prefers built-in notched display) or a CGDirectDisplayID
defaults write com.chargelight.mac preferredDisplay -string automatic
```

## Layout

```text
ChargeLight.xcodeproj/   Standalone Xcode project & shared scheme
ChargeLight/
  main.swift             Minimal AppKit entry point
  AppDelegate.swift      Accessory policy, power wiring, sleep cleanup, URL actions
  Preferences.swift      UserDefaults keys
  PowerMonitor.swift     Event-driven IOKit power-source listener
  ScreenGeometry.swift   Target display, hardware notch rect, lock & fullscreen checks
  ChargerSide.swift      Model & MagSafe side detection
  LightScore.swift       Uniform struct & plug-in/unplug/glow timing curves
  LightRenderer.swift    Precompiled Metal pipeline loader
  ChargeLight.metal      Edge-light Metal shader
  LivingLight.swift      Transient click-through NSPanel + CAMetalLayer edge strips
  Info.plist             LSUIElement, chargelight:// scheme, auto-termination disabled
  Assets.xcassets/       macOS AppIcon set
ChargeLightTests/
  LightTests.swift       Layout, timing, side detection, cleanup & Metal rendering tests
```

## License

MIT License — see [LICENSE](LICENSE). The charging edge-light shader, timing curves, and charger-side detection are adapted from [Veylit](https://github.com/code-savan/veylit) (`Copyright (c) 2026 Veylit contributors`).
