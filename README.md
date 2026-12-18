# Mistral OCR App (macOS)

Einfache SwiftUI-App für macOS, die PDFs und Bilder (PNG, JPEG, WEBP, GIF, …) per **Mistral OCR** (`mistral-ocr-latest`, `POST https://api.mistral.ai/v1/ocr`) verarbeitet — inkl. **Batch-Verarbeitung**.

## Features

- **Drag & Drop / Dateiauswahl** für PDFs und Bilder, **Batch-Warteschlange** (2 parallele Requests, Fortschrittsanzeige, Abbrechen, Fehler pro Datei brechen den Batch nicht ab)
- **Markdown-Export**: pro Datei `<name>.md` (die API liefert pro Seite Markdown)
- **Durchsuchbares PDF** („Sandwich-PDF“): `<name>.ocr.pdf` mit Original-Seite als Bild + unsichtbarem Textlayer, positioniert über die Absatz-Bounding-Boxes (`include_blocks: true`) der OCR-Antwort
- **PDF/A-2b-Export** (Schalter in der UI): XMP-Metadaten (`pdfaid:part=2`, `conformance=B`), `GTS_PDFA1`-OutputIntent mit eingebettetem sRGB-ICC-Profil, eingebettete Font-Subsets (kein Base-14-Font), `/ID` im Trailer
- **API-Key sicher im macOS-Schlüsselbund** (Fallback: Umgebungsvariable `MISTRAL_API_KEY`) — wird nirgends hardcodiert

## Voraussetzungen

- macOS 13 (Ventura) oder neuer, Xcode 15+
- Mistral-API-Key von https://console.mistral.ai (API Keys)

## Setup & Start

```bash
git clone <dieses-repo>
cd mistral-ocr-app
open Package.swift   # in Xcode öffnen
```

In Xcode das Scheme **MistralOCRApp** wählen und mit ▶ starten. Beim ersten Start den API-Key über das Zahnrad (**Einstellungen**) eintragen — er landet im Schlüsselbund. Alternativ `MISTRAL_API_KEY` in der Run-Scheme-Umgebung setzen.

## Nutzung

1. Dateien per Drag & Drop in das Fenster ziehen (oder „Dateien auswählen …“)
2. Optionen wählen: Markdown, durchsuchbares PDF, PDF/A-2b, Zielordner
3. „OCR starten“ — Ergebnisse erscheinen in der Liste; Klick zeigt das Markdown, Buttons zeigen die Dateien im Finder

## PDF/A-Hinweis (ehrlich)

Die App erzeugt ein **PDF/A-2b-nahes** Dokument (eingebettete Fonts, XMP/pdfaid, sRGB-OutputIntent). Eine formale Validierung z. B. mit [veraPDF](https://verapdf.org):

```bash
verapdf --flavour 2b <name>.ocr.pdf
```

Falls Ghostscript installiert ist (`brew install ghostscript`), kann eine strikt konvertierte Variante erzeugt werden:

```bash
gs -dPDFA=2 -dPDFACompatibilityPolicy=1 -sColorConversionStrategy=RGB -sDEVICE=pdfwrite \
   -o out.pdf /path/to/PDFA_definition.ps <name>.ocr.pdf
```

## Datenschutz

Dokumente werden zur Erkennung an die Mistral-API (`api.mistral.ai`) übertragen — das Modell läuft serverseitig. Auf Organisations-Ebene kann bei Mistral **Zero Data Retention (ZDR)** aktiviert werden. Der API-Key verlässt das Gerät nur Richtung Mistral.

## Architektur

| Datei | Zweck |
|---|---|
| `OCRClient.swift` | `POST /v1/ocr`, Base64-Data-URIs, Fehlerbehandlung |
| `OCRModels.swift` | Codable-Modelle für Request/Response (Pages, Blocks, Bounding Boxes, Dimensions) |
| `SearchablePDFBuilder.swift` | Sandwich-PDF: Seitenbild + unsichtbarer Textlayer via CoreText (Block-BBoxes) |
| `PDFAEnhancer.swift` | Inkrementelles PDF-Update: XMP/pdfaid + OutputIntent (sRGB-ICC aus `Resources/sRGB.icc`) |
| `BatchProcessor.swift` | Batch-Queue mit begrenzter Parallelität, Fortschritt, Abbruch, Fehler-Resume |
| `KeychainStore.swift` | API-Key im Schlüsselbund (Security-Framework) |
| `ContentView.swift` / `SettingsView.swift` | SwiftUI-Oberfläche |

Hinweis: Das Projekt ist als Swift Package ohne App-Sandbox angelegt (damit Batch-Ausgabe in beliebige Ordner schreiben darf). Build & Test erfolgen in Xcode auf dem Mac.
