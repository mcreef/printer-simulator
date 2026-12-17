<p align="center">
  <img src="docs/icon.png" width="160" alt="Printer Simulator icon">
</p>

<h1 align="center">Printer Simulator</h1>

<p align="center">
  Virtual IPP printers for macOS – test printing without paper or hardware.<br>
  <a href="https://github.com/mcreef/printer-simulator/releases/latest"><b>Download the latest release</b></a>
  · macOS 14 or later · Apple Silicon & Intel
</p>

---

Printer Simulator creates **virtual printers** and adds them to macOS as real printer queues. Everything you print to them – from Pages, Safari, your own app or `lp` – lands in the simulator, where you can inspect every detail of the job:

- **Paper:** size (e.g. “A5 portrait, 148 × 210 mm”), source/tray, media type, margins
- **Options:** copies, duplex, color mode, orientation, quality, resolution, page ranges, scaling …
- **Document:** page count, page sizes, PDF producer – plus a live **PDF preview**
- **Raw IPP attributes** of every request, filterable and copyable

It is built for developers who need to test printing features (labels, receipts, invoices, photo prints) without a printer on the desk.

## Features

- **Any number of printers**, from templates (office A4, US laser, A3, photo, label, 80 mm receipt) or fully custom: paper sizes incl. custom sizes in mm, color, duplex, resolutions, margins, borderless, paper sources and types.
- **Real macOS integration:** one click runs `lpadmin` with IPP Everywhere. macOS asks the simulator for its capabilities, so the print dialog shows exactly the paper sizes, trays and options you configured.
- **Error simulation:** out of paper, paper jam, out of toner, cover open, toner low, paused. macOS shows the alerts and holds the job just like with a real printer – and releases it when you switch back to “Ready”.
- **Processing time and toner levels** to test progress handling and supply level display.
- **Test page** with mm rulers and margin markers, **print any file**, and an **IPP log** of every request.
- English and German user interface.

## How it works

The app runs a small IPP/2.0 server on `127.0.0.1:8631` (local only, port configurable). Each simulated printer has a URI like

```
ipp://127.0.0.1:8631/ipp/print/Sim_Office_A4
```

“Add to macOS” runs

```bash
lpadmin -p Sim_Office_A4 -E -v ipp://127.0.0.1:8631/ipp/print/Sim_Office_A4 -m everywhere
```

If IPP Everywhere is not available, the app falls back to a generated PPD file. macOS sends jobs as PDF; they are stored in `~/Library/Application Support/PrinterSimulator/Jobs/`.

The app must be running for jobs to arrive. If it is not, macOS keeps the jobs in its queue and delivers them as soon as the simulator is back. Closing the window keeps the app running in the menu bar.

> **Note:** The app is not sandboxed because it calls `lpadmin`, `lpstat` and `lp`. Adding a printer may ask for an administrator password if your account is not allowed to manage printers.

## Install

1. Download `PrinterSimulator-x.y.z.dmg` from the [latest release](https://github.com/mcreef/printer-simulator/releases/latest).
2. Open it and drag **Printer Simulator** to **Applications**.
3. Start it, pick a printer and click **Add to macOS**.

## Build from source

Requirements: Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (optional, to regenerate the project).

```bash
git clone https://github.com/mcreef/printer-simulator.git
cd printer-simulator
xcodegen generate   # optional – the generated project is checked in
open PrinterSimulator.xcodeproj
```

Debug builds are signed ad hoc. `scripts/make-dmg.sh` builds a signed, universal Release version and packs it into a DMG; set `NOTARY_PROFILE` to notarize it as well.

### Testing without adding a printer

The server can be tested with Apple’s `ipptool` and the test files that ship with macOS:

```bash
cd /usr/share/cups/ipptool
ipptool -tv -f document-a4.pdf ipp://127.0.0.1:8631/ipp/print/Sim_Office_A4 print-job.test
ipptool -t  -f document-a4.pdf ipp://127.0.0.1:8631/ipp/print/Sim_Office_A4 ipp-1.1.test
```

## Project structure

| Folder | Contents |
|---|---|
| `IPP/` | IPP types, parser and encoder (including collections such as `media-col`) |
| `Server/` | HTTP/1.1 server (Network.framework), IPP operations, printer attributes |
| `Model/` | Printers, paper sizes, jobs, job analysis (PDFKit) |
| `System/` | `lpadmin`/`lpstat`/`lp` integration, PPD fallback, test page |
| `Store/` | App state and persistence (JSON in Application Support) |
| `Views/` | SwiftUI user interface |

## Built with Claude

This project was designed and written with [Claude Code](https://claude.com/claude-code), Anthropic’s AI coding agent – from the IPP protocol implementation to the icon. The development was directed and tested by REBE Solutions.

<p align="center"><img src="docs/about.jpg" width="380" alt="About window"></p>

## Deutsch

**Printer Simulator** legt virtuelle Drucker in macOS an. Alles, was darauf gedruckt wird, landet in der App – mit allen Eigenschaften des Auftrags (Papierformat, Fach, Papiertyp, Ränder, Kopien, Duplex, Farbmodus, Ausrichtung, Qualität), PDF-Vorschau und den rohen IPP-Attributen. Fehlerzustände wie „Papier leer“ oder „Papierstau“ lassen sich simulieren. Ideal, um Druckfunktionen ohne echten Drucker zu entwickeln und zu testen. Die Oberfläche ist auf Deutsch und Englisch verfügbar.

Download: [neueste Version](https://github.com/mcreef/printer-simulator/releases/latest) · macOS 14 oder neuer.

## License

Copyright © 2026 [REBE Solutions UG (haftungsbeschränkt)](https://rebe.solutions/)

Printer Simulator is free software: you can redistribute it and/or modify it under the terms of the [GNU General Public License v3.0](LICENSE) as published by the Free Software Foundation.
