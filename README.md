<div align="center">

# iDOShot

**Ultra-Fast Native macOS Screenshot, Inline Annotation, On-Image Translation & Local AI Suite**  
**100% Free • Zero Subscription • Zero Cloud • Zero Telemetry • Open-Source (MIT)**

[![Download Latest DMG](https://img.shields.io/badge/Download-iDOShot--1.3.1.dmg-0A84FF?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/dexxa057/iDOShot/releases/latest)
[![MIT License](https://img.shields.io/badge/License-MIT-30D158?style=for-the-badge)](LICENSE)
[![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-1C1C1E?style=for-the-badge&logo=apple)](https://github.com/dexxa057/iDOShot/releases/latest)
[![Universal Binary](https://img.shields.io/badge/Apple_Silicon_%26_Intel-Universal-5E5CE6?style=for-the-badge)](https://github.com/dexxa057/iDOShot/releases/latest)

</div>

---

## Overview

**iDOShot** is a lightweight (~3.5 MB), blazing-fast (120 Hz) all-in-one screenshot, screen recording, and on-device AI productivity suite built **100% natively from scratch** for macOS using Swift, AppKit, SwiftUI, `ScreenCaptureKit`, `Vision`, `Translation`, `FoundationModels` (Apple Intelligence), and `NaturalLanguage`.

Unlike bloated commercial screenshot utilities that lock clipboard history, scrolling capture, OCR, or AI features behind paid subscriptions, mandatory cloud accounts, or watermarks, **every single feature in iDOShot runs 100% locally on your Mac and is completely free forever**.

---

## Quick Download & Installation

1. **[Download the latest Universal `.dmg` (`iDOShot-1.3.1.dmg`)](https://github.com/dexxa057/iDOShot/releases/latest)** *(supports both Apple Silicon M1–M4 and Intel Macs on macOS 14.0+)*.
2. Open the `.dmg` and drag **iDOShot.app** into your **Applications** folder.
3. Launch **iDOShot** from `/Applications`:
   - *First-launch note (free open-source app distributed outside the Mac App Store)*: if macOS Gatekeeper displays an unverified developer prompt, **Right-click → Open** on `iDOShot.app` (or allow it under *System Settings → Privacy & Security → Open Anyway*, or run `xattr -cr /Applications/iDOShot.app`).
4. Grant **Screen Recording** permission when prompted so iDOShot can capture windows, regions, scrolling views, and video locally on your Mac.

> **Seamless In-App Updates:** Once installed, iDOShot includes a built-in **1-click GitHub Auto-Updater** (*Menu Bar → Check for Updates…*). It checks GitHub Releases directly, verifies `SHA-256` checksums and bundle signatures, installs updates in place, and relaunches automatically — **no browser or GitHub account required**.

---

## Key Features & Technical Review

### 1. 120 Hz Freeze Capture & Floating Around-Selection Editor (`⌃⇧S`)
- **Zero-Lag GPU Overlay:** Instant multi-monitor Retina freeze frame powered by `ScreenCaptureKit` and `CAShapeLayer` GPU compositing.
- **Precision Laser Crosshair & 21×21 Pixel Loupe:** Full-screen cyan guide lines, target intersection ring, live magnified pixel grid, region dimensions (`W × H`), and instant `#HEX` readout.
- **Smart Window Snapping:** Hover over any application window to snap to its exact bounds with a single click, or drag to select a custom region (`⇧` constrains to a square).
- **Direct Inline Toolbar Around the Selection:** Annotate immediately without opening a separate window:
  - **12 Vector & Filter Tools:** Select/Move, Rectangle, Ellipse, Arrow (single/double), Curved Arrow, Line (solid/dashed), Freehand Pen, Highlighter, `1•2•3` Step Counter, Inline On-Canvas Text & Callout Bubbles, Gaussian Blur, and Pixelate Mosaic.
  - **1-Click Local AI Actions:** AI Auto-Redact (faces & PII), OCR Text/Table Extraction, On-Image Translation, Key Points Summary, Foreground Subject Cutout (transparent PNG), Pin to Screen, Studio Backdrop Editor, Save, and `< 1 ms` Deferred Clipboard Copy.

### 2. Flagship On-Image Layout-Preserving Translation (`⌃⇧T`)
- **Paragraph-Aware Coalescing:** Intelligently merges multi-line headings and body paragraphs while preserving typographic hierarchy, compound hyphens, and multi-column tables.
- **Direct Visual Overlay:** Samples local perimeter background pixels to seamlessly erase source text and typesets translated text directly onto the screenshot with auto-fitted contrast typography and uniform margin expansion.
- **100% Offline via Apple `Translation` (macOS 15+):** Includes **On-Image**, **Before / After** side-by-side comparison, and **Editable Text** views, instant language swapping, and on-demand macOS language pack downloads.

### 3. Local AI Smart Summary & Action Checklist (`⌃⇧A`)
- Extracts a **Concise Synthesis**, **Numbered Key Points**, and an interactive **Action Items Checklist** from any captured article, email, or document.
- Powered on-device by **Apple Intelligence (`FoundationModels`)** on macOS 26+ with an automatic, deterministic **`NaturalLanguage`** extractive fallback on macOS 14 and macOS 15.

### 4. Instant Local OCR, Structured Tables & QR Code Reader (`⌃⇧O`)
- Powered by Apple `Vision` (~25–80 ms warm execution) with automatic `2×` upscaling on tight web crops and high-contrast luminance recovery for highlighted browser text (light & dark mode).
- Automatically reconstructs aligned multi-column captures into **Markdown tables** and **TSV spreadsheets** ready to paste directly into **Apple Numbers** or **Excel**, alongside interactive click-to-copy text blocks and QR/barcode decoding.

### 5. Contextual Smart Entity Detection & 1-Click Privacy Redaction
- **Smart Entities Strip:** Automatically detects URLs, email addresses, phone numbers, postal addresses, calendar dates, monetary amounts (`$`, `€`, `£`, `CHF`), and `#HEX` colors with 1-click contextual actions.
- **1-Click AI Auto-Blur:** Detects human faces + sensitive text patterns (emails, phones, IBANs, credit card sequences, IPv4 addresses, API keys/passwords) and pixelates them locally.
- **Privacy Mode:** Toggle from the menu bar or any AI window to translate, OCR, or summarize sensitive captures strictly in RAM — blocking disk persistence to the local library, preventing automatic clipboard overwrites, and pausing clipboard monitoring.

### 6. Pro Screen Utilities, Scrolling Capture, 60 fps Recorder & Library
- **Always-on-Top Floating Pins (`⌃⇧E`):** Scroll to zoom (`25%–400%`), `⌥ + Scroll` to adjust opacity for pixel-perfect UI comparison.
- **Pixel Color Picker (`⌃⇧P`):** Copy exact `#HEX`, `rgb()`, `hsl()`, or `SwiftUI Color(...)` values with `±1 px` arrow-key nudging.
- **Multi-Segment Pixel & Point Ruler (`⌃⇧R`):** Measure distances, cumulative paths, and angles (`⇧` locks to `0° / 45° / 90°`) and export annotated measurement images.
- **Live Scrolling Capture (`⌃⇧L`):** Real-time vertical frame stitcher with sticky-header/footer resilience for long web pages, chat threads, and code files.
- **Hardware 60 fps H.264 MP4 & Animated GIF Recorder (`⌃⇧G`):** Pause/resume support, odd-dimension Retina safety, and zero watermark.
- **Studio Editor, OCR-Indexed Library (`⌃⇧D`) & Privacy-Filtered Clipboard History (`⌃⇧V`):** CleanShot-style gradient backdrops, instant full-text search across past captures, and configurable clipboard history (`200–2,500` items) that automatically ignores concealed/password-manager entries (*Apple Passwords, Keychain, Bitwarden, 1Password*).

---

## Default Global Shortcuts

All shortcuts use physical key codes (working seamlessly across **QWERTY**, **AZERTY**, and **QWERTZ** layouts) and can be customized or toggled in **Preferences → Shortcuts** (`⌘,`).

| Action | Default Shortcut |
| :--- | :---: |
| **Capture & Annotate** (inline floating editor) | `⌃⇧S` |
| **Quick Capture** (instant copy to clipboard) | `⌃⇧C` |
| **Extract Text (OCR, Tables & QR)** | `⌃⇧O` |
| **Translate Capture** (on-image translation) | `⌃⇧T` |
| **Extract Key Points** (local AI summary & actions) | `⌃⇧A` |
| **Full Screen Capture** | `⌃⇧F` |
| **Pin to Screen** (floating reference window) | `⌃⇧E` |
| **Color Picker** (`HEX` / `RGB` / `HSL` / `SwiftUI`) | `⌃⇧P` |
| **Multi-Segment Pixel Ruler** | `⌃⇧R` |
| **Scrolling Capture** | `⌃⇧L` |
| **Record Screen** (60 fps MP4 / Animated GIF) | `⌃⇧G` |
| **Open Capture Library** | `⌃⇧D` |
| **Open Clipboard History** | `⌃⇧V` |

---

## Privacy & Security Architecture

- **100% On-Device Processing:** Screen capture, OCR, face/PII redaction, background cutout, translation, and summarization execute locally through Apple system frameworks.
- **Zero Telemetry & Zero Accounts:** No analytics SDKs, no tracking pixels, no cloud uploads, and no login walls.
- **Verified Auto-Updates:** The built-in GitHub updater validates `SHA-256` release asset digests, `CFBundleIdentifier` (`com.idoshot.macos`), and macOS `codesign` integrity before atomic installation.

---

## Build & Test from Source

Requirements: **macOS 14.0+** and **Xcode 15.3+ / Swift 5.9+**.

```bash
chmod +x scripts/test.sh scripts/build-dmg.sh

# Run the full 30-test XCTest regression suite
./scripts/test.sh

# Build a Universal (arm64 + x86_64) Release .app and .dmg in dist/
PUBLIC_RELEASE=1 ./scripts/build-dmg.sh --universal
```

---

## License

Released under the [MIT License](LICENSE) — free to use, study, modify, and redistribute forever.
