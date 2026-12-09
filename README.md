# ConvertFiles

A native macOS file converter focused on PDF (SwiftUI, macOS 14+, Apple silicon).
It converts PDFs to other formats and other formats to PDF. Every conversion runs
on the Mac: nothing is uploaded, and there's no account or analytics.

The app only converts files. It doesn't edit, merge, split, compress, protect,
annotate, sign, or watermark PDFs.

## Conversions

| PDF to other formats | Other formats to PDF |
|---|---|
| **JPG, PNG, TIFF**: one image per page, 72–600 dpi, JPG quality, page ranges | **JPG, PNG, HEIC, TIFF**: one or many images (mixed types allowed), combined or one PDF each; page size, orientation, placement, margins; multi-page TIFF |
| **Word (DOCX)**: headings, paragraphs, fonts, bold/italic/colour, real tables, images, page breaks | **Word** (DOCX/DOC/ODT): LibreOffice for full fidelity; built-in macOS reader as a basic fallback that says so |
| **Excel (XLSX)**: one row per text line, aligned columns become cells, plain numbers stored as numbers; a sheet per page or one sheet | **Excel** (XLSX/XLS/ODS): LibreOffice; optional fit-each-sheet-to-one-page |
| **PowerPoint (PPTX)**: one slide per page with positioned, editable text boxes and images | **PowerPoint** (PPTX/PPT/ODP): LibreOffice |
| **HTML**: "Keep layout" (positioned text and images) or "Reflowable" (semantic headings, paragraphs, tables) | **HTML**: WebKit, paginated; remote content blocked unless you allow it |
| **TXT**: text layer in reading order, table cells tab-separated, optional page markers | **TXT / Markdown** (as plain text) and **RTF**: paginated, selectable text |

**Scanned PDFs:** each PDF is labelled *Text PDF*, *Scanned*, or *Partly scanned*
when you add it. For Word, Excel, PowerPoint, HTML, and TXT output, scanned pages
are read with Apple Vision OCR on-device, and the result says how many pages used
OCR. If OCR is off and a page has no text, the result says that too, so output is
never silently incomplete.

## Using the app

The sidebar has five sections: **Home**, **PDF to Other Formats**,
**Other Formats to PDF**, **Recent Conversions**, and **Settings**.

1. **Select** a conversion from a category page, a format chip on Home, the
   *Convert* menu, or by dropping files on Home or the Dock icon. If you drop
   PDFs, the app asks which format to convert them to.
2. **Upload**: add files by dragging or choosing them (several at once, or a
   folder). Each file shows its name, size, format, page count, scanned/text
   status, and any problem. You can remove files, reorder them, and unlock
   password-protected PDFs.
3. **Configure**: only the settings that affect the chosen conversion are shown.
   Choose where to save: the original's folder, the default export folder, or
   another folder.
4. **Convert**: progress is shown for each file and for the whole batch. You can
   cancel. The conversion keeps running while you use other parts of the app, and
   the sidebar shows its progress.
5. **Export**: each row shows the original name next to the converted name, plus
   Open and Show in Finder. The panel shows the folder and offers
   *Convert More Files*. Existing files are never overwritten: a number is added
   instead, as in "Report (2).docx". When a conversion produces several files
   (one image per page), they go in their own folder.

## Setup on your Mac

### 1. Check the requirements

| You need | How to check | How to get it |
|---|---|---|
| macOS 14 Sonoma or later | Apple menu ▸ About This Mac | Software Update |
| Apple silicon Mac (M1 or later) | About This Mac shows "Chip: Apple M…" | Intel Macs need full Xcode for a universal build (see below) |
| Swift 5.10 or later (Command Line Tools or Xcode) | `swift --version` | `xcode-select --install`, or Xcode from the App Store |
| Git | `git --version` | Installed with the Command Line Tools |
| LibreOffice (for building only) | `ls /Applications/LibreOffice.app` | Free download from [libreoffice.org](https://www.libreoffice.org/download/download-libreoffice/), or `brew install --cask libreoffice` |

LibreOffice is only needed on the Mac that builds the app: the build copies a
trimmed version into `ConvertFiles.app`, so people who use the app don't install it.
If you skip it, the app still builds and runs, but Excel→PDF and PowerPoint→PDF
are unavailable, and Word→PDF uses a basic engine.

### 2. Get the code

```sh
git clone https://github.com/ShubhamPathania644/ConvertFiles.git
cd ConvertFiles
```

### 3. Build the app

```sh
Scripts/build_app.sh
```

This builds a release version, creates the icon, embeds LibreOffice, signs the app
for this Mac (ad-hoc), and writes `build/ConvertFiles.app` (about 490 MB). The first
build takes a few minutes. Options:

```sh
BUNDLE_LIBREOFFICE=0 Scripts/build_app.sh                       # without LibreOffice (~7 MB)
LIBREOFFICE_APP=~/Applications/LibreOffice.app Scripts/build_app.sh  # LibreOffice in another location
APP_PATH=~/Desktop/ConvertFiles.app Scripts/build_app.sh        # different output location
```

### 4. Run it

```sh
open build/ConvertFiles.app
```

To keep it, drag `build/ConvertFiles.app` into `/Applications`.

The app is signed only for the Mac that built it. If you copy it to another Mac,
macOS may say it "can't be opened" or "is damaged". Either build it on that Mac, or
remove the download quarantine there: `xattr -dr com.apple.quarantine /Applications/ConvertFiles.app`.
To give it to other people properly, sign and notarize it (see *Distributing* below).

### 5. Run the tests (optional)

```sh
Scripts/test.sh
```

All 27 tests should pass in under a minute. The LibreOffice tests are skipped if
LibreOffice isn't installed. To test the copy embedded in the app instead:

```sh
CONVERTFILES_LIBREOFFICE=build/ConvertFiles.app/Contents/Helpers/LibreOffice.app/Contents/MacOS/soffice Scripts/test.sh
```

### Developing

- `swift run ConvertFiles` starts a debug build without creating an app bundle. It
  uses an installed LibreOffice if there is one; that copy appears in the Dock while
  converting, unlike the embedded one.
- With Xcode, run `open Package.swift`, then choose the `ConvertFiles` scheme and Run.
- Engine code is in `Sources/ConversionEngine` (no UI). The SwiftUI app is in
  `Sources/ConvertFiles`. See *Project structure* below.

### Troubleshooting

| Problem | Fix |
|---|---|
| `xcrun: error: invalid active developer path` | Run `xcode-select --install` |
| `error: LibreOffice not found at /Applications/LibreOffice.app` | Install LibreOffice, set `LIBREOFFICE_APP=…`, or build with `BUNDLE_LIBREOFFICE=0` |
| `no such module 'Testing'` when running `swift test` directly | Use `Scripts/test.sh`; it adds the framework paths the Command Line Tools need |
| Excel/PowerPoint show "Requires LibreOffice" | The app was built without LibreOffice. Rebuild with LibreOffice installed |
| "ConvertFiles is damaged / can't be opened" on another Mac | See step 4 |

### Distributing

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" Scripts/build_app.sh
ditto -c -k --keepParent build/ConvertFiles.app ConvertFiles.zip
xcrun notarytool submit ConvertFiles.zip --keychain-profile <profile> --wait
xcrun stapler staple build/ConvertFiles.app
```

First change `CFBundleIdentifier` in `Resources/Info.plist` (currently
`com.example.convertfiles`). The embedded LibreOffice is re-signed with the same
identity, so it notarizes along with the app. Before distributing a build that
includes LibreOffice, check The Document Foundation's trademark policy.

## Dependencies and licensing

- **Apple frameworks only** inside the app: SwiftUI, AppKit, PDFKit, Core Graphics,
  ImageIO, Vision (OCR), WebKit (HTML), Compression (ZIP), QuickLookThumbnailing.
  DOCX, XLSX, and PPTX files are written by the app's own Office Open XML writers.
  No third-party Swift packages.
- **LibreOffice is built in.** Release builds embed a trimmed copy of LibreOffice
  (free, Mozilla Public License 2.0) at `Contents/Helpers/LibreOffice.app`. It handles
  Excel→PDF, PowerPoint→PDF, and full-fidelity Word→PDF. `Scripts/bundle_libreoffice.sh`
  does the following:
  - copies the installed `/Applications/LibreOffice.app` (or `$LIBREOFFICE_APP`);
  - removes parts that headless PDF export doesn't use (help, gallery, dictionaries,
    templates, wizards, PDF import, Java, Python, and extra icon themes), which takes it
    from 808 MB to 482 MB;
  - sets `LSUIElement` so it never appears in the Dock, and removes its document types
    so Finder doesn't list it under "Open With";
  - re-signs it with the hardened runtime and `Scripts/libreoffice.entitlements`;
  - copies its licence and notice files to `Contents/Resources/Acknowledgements/LibreOffice`
    (viewable from Settings).

  No LibreOffice source code is modified. MPL 2.0 allows redistribution; the bundled
  README points to the matching source download. Each run is a separate background
  process, offline, with a temporary profile. Runs happen one at a time and time out
  after 5 minutes.
- **Development builds** (`swift run`, or `BUNDLE_LIBREOFFICE=0`) don't include
  LibreOffice. They use an installed copy if one exists, which does show in the Dock
  while converting. Without one, Excel and PowerPoint show *Requires LibreOffice*, and
  Word falls back to the basic built-in engine and says so.
- **Not sandboxed:** launching LibreOffice as a separate process isn't possible from
  the App Sandbox, so the app is meant for Developer ID distribution, not the Mac
  App Store.

## Privacy

- Files are processed locally. Working files live in a private temporary folder
  (`0700`). They are deleted after each conversion, at launch (in case of a crash),
  and when the app quits.
- History (Application Support/ConvertFiles/history.json) stores only names,
  formats, dates, status, and paths, never file contents. It can be turned off or
  cleared.
- The internet is used only when you turn on "Load images and styles from the
  internet" for an HTML conversion.

## Project structure

```
Package.swift
Sources/ConversionEngine/            UI-free engine (library)
  Core/                              errors, PDF loading and text-layer check, page ranges,
                                     rendering, temp workspace, naming
  ConversionEngine/                  formats, 18 ConversionKinds, options, Converter protocol
                                     + registry, ConversionManager, ConversionExportService
  PDFConverters/                     page content analysis, OCR, layout analysis (paragraphs,
                                     headings, tables), image extraction, PDF→image/Word/
                                     Excel/PowerPoint/HTML/TXT
  DocumentConverters/                LibreOffice engine, Word/Excel/PowerPoint/TXT/RTF→PDF,
                                     HTML→PDF (WebKit)
  ImageConverters/                   images→PDF
  Writers/                           ZIP (DEFLATE + CRC-32), DOCX, XLSX, PPTX writers
Sources/ConvertFiles/                SwiftUI app (MVVM)
  App/                               entry point, menus, app delegate (Open With, quit guard)
  Models/                            AppState, AppSettings, HistoryStore, format styling
  ViewModels/ConversionSession.swift upload → configure → convert → export state machine
  Views/                             Root/sidebar, Home, Category, Workspace, Options,
                                     Recent Conversions, Settings
  DesignSystem/                      Theme tokens and shared components
  Utilities/                         file intake, open panels, formatting
Tests/ConversionEngineTests/         Swift Testing suites
Resources/Info.plist                 bundle info and document types
Scripts/                             build_app.sh, bundle_libreoffice.sh, libreoffice.entitlements,
                                     test.sh, make_icon.swift (renders DesignSystem/AppIconArtwork.swift)
```

## Tests

`Scripts/test.sh` runs 27 tests in 5 suites, covering:

- **Formats and plumbing:** validation, page ranges, ZIP output, never-overwrite
  export, and text-layer detection.
- **PDF to images:** formats, resolution, page ranges, rotation, and locked or
  damaged files.
- **PDF to documents:** Word, Excel, PowerPoint, HTML, and TXT from a fixture with
  a heading, paragraphs, a table, and a photo. These tests check the generated XML,
  reopen the files in LibreOffice to prove they're valid, and include scanned-page
  OCR and large-document runs.
- **To PDF:** images (combined, separate, multi-page TIFF), TXT, RTF, Word (both
  engines), Excel, PowerPoint, HTML, and damaged Office files.

LibreOffice tests are skipped automatically when LibreOffice isn't installed. To
test the embedded copy, run
`CONVERTFILES_LIBREOFFICE=build/ConvertFiles.app/Contents/Helpers/LibreOffice.app/Contents/MacOS/soffice Scripts/test.sh`.

**Why Swift Testing instead of XCTest:** XCTest ships only with full Xcode. This
project builds with the Command Line Tools, which include Swift Testing.
`Scripts/test.sh` adds the framework paths the Command Line Tools need. With Xcode,
plain `swift test` works.

## Known limitations

- PDF→Word, Excel, PowerPoint, and HTML rebuild structure from the positions of text
  on the page. Simple documents convert well. Multi-column layouts can come out as
  tables, and complex designs may need touch-ups.
- PDFs don't record tables, so tables are detected from aligned text. Ruled tables
  with merged cells are approximated.
- Embedded JPEG images are extracted unchanged. Other image types (CMYK, indexed,
  masked) are cropped from a 150 dpi render of the page.
- OCR accuracy depends on scan quality. Recognized text doesn't keep the original
  fonts.
- Markdown files are converted as plain text (no Markdown rendering).
- HTML→PDF blocks remote images and styles unless you allow them for that conversion.
- The build is Apple silicon (arm64) only. A universal binary needs full Xcode.
- One conversion batch runs at a time.
- The embedded LibreOffice makes the app about 490 MB. Updating LibreOffice means
  installing the new version on the build Mac and rebuilding.
