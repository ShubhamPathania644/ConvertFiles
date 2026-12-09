<p align="center"><img src="docs/icon.png" width="128" height="128" alt="ConvertFiles logo"></p>

<h1 align="center">ConvertFiles</h1>

A native macOS file converter focused on PDF (SwiftUI, macOS 14+, Apple silicon).
It converts PDFs to images, Word, Excel, PowerPoint, HTML, and text, and turns
images, Office documents, web pages, and text files into PDFs. Everything runs on
your Mac: no uploads, no account, no analytics. Office conversion is built in, using
a bundled LibreOffice that works in the background.

ConvertFiles only converts files. It doesn't edit, merge, split, compress, protect,
annotate, sign, or watermark PDFs.

## Install

Works on any Mac with Apple silicon (M1 or later) running macOS 14 (Sonoma) or newer.

### Option 1: one command (quickest)

Open Terminal (press ⌘ Space, type **Terminal**, press Return), paste this line, and press Return:

```sh
curl -fsSL https://github.com/ShubhamPathania644/ConvertFiles/releases/latest/download/ConvertFiles.zip -o /tmp/ConvertFiles.zip && rm -rf /Applications/ConvertFiles.app && ditto -xk /tmp/ConvertFiles.zip /Applications && rm /tmp/ConvertFiles.zip && open /Applications/ConvertFiles.app
```

This downloads the latest version (about 200 MB, because LibreOffice is included),
puts ConvertFiles.app in your Applications folder (replacing any older copy), and
opens it. Run the same line again later to update.

### Option 2: download manually

1. Download [ConvertFiles.zip](https://github.com/ShubhamPathania644/ConvertFiles/releases/latest/download/ConvertFiles.zip), or pick a version on the [Releases](https://github.com/ShubhamPathania644/ConvertFiles/releases) page.
2. Double-click the zip to unpack it, then drag **ConvertFiles.app** into your Applications folder.
3. Open ConvertFiles. The first time, macOS blocks it, because the app isn't signed
   with a paid Apple Developer certificate. To allow it (only needed once), do one of these:
   - Open **System Settings → Privacy & Security**, scroll down, and click
     **Open Anyway** next to ConvertFiles.
   - Or run this in Terminal:
     ```sh
     xattr -dr com.apple.quarantine /Applications/ConvertFiles.app
     ```

   If you used *Open Anyway* and Word, Excel, or PowerPoint conversion later
   fails to start, run the `xattr` command above. It also unblocks the bundled
   LibreOffice.

### After installing

- Drag files onto the window, onto the Dock icon, or use **File → Open Files…** (⌘O).
- Nothing else needs installing: Word, Excel, and PowerPoint conversion use the
  built-in LibreOffice, and text recognition (OCR) uses Apple Vision on your Mac.
- Converted files are saved to your Downloads folder by default. You can change
  this in **Settings → Saving**, or choose a folder for each conversion.

Settings and conversion history are stored separately on each Mac.

## Uninstall

Drag **ConvertFiles.app** from Applications to the Trash. To also remove its settings and history:

```sh
rm -rf ~/Library/Application\ Support/ConvertFiles
defaults delete io.github.shubhampathania644.convertfiles
```

Temporary working files are deleted automatically after each conversion and when the app quits.

## Build from source

If you'd rather not run a downloaded app, build it yourself. A self-built app opens
without the warning. You need:

- the Xcode Command Line Tools: `xcode-select --install`
- LibreOffice, only on the Mac doing the build, because the build copies it into the
  app: download it from [libreoffice.org](https://www.libreoffice.org/download/download-libreoffice/)
  or run `brew install --cask libreoffice`

```sh
git clone https://github.com/ShubhamPathania644/ConvertFiles.git
cd ConvertFiles
Scripts/build_app.sh
cp -R build/ConvertFiles.app /Applications/
```

## Build & run (development)

Only the Xcode Command Line Tools are needed (`xcode-select --install`). LibreOffice is optional.

```sh
Scripts/build_app.sh                          # → build/ConvertFiles.app (LibreOffice embedded)
open build/ConvertFiles.app
BUNDLE_LIBREOFFICE=0 Scripts/build_app.sh     # without LibreOffice (~7 MB; no Excel/PowerPoint → PDF)
swift run ConvertFiles                        # debug run without an app bundle
Scripts/test.sh                               # engine tests (27, Swift Testing)
```

Other build options: `LIBREOFFICE_APP=/path/to/LibreOffice.app` and `APP_PATH=/output/ConvertFiles.app`.
With Xcode installed, `open Package.swift` and run the **ConvertFiles** scheme.

| Problem | Fix |
|---|---|
| `xcrun: error: invalid active developer path` | `xcode-select --install` |
| `error: LibreOffice not found at /Applications/LibreOffice.app` | Install LibreOffice, set `LIBREOFFICE_APP`, or use `BUNDLE_LIBREOFFICE=0` |
| `no such module 'Testing'` from `swift test` | Use `Scripts/test.sh`; it adds the framework paths the Command Line Tools need |

## Conversions

| PDF to other formats | Other formats to PDF |
|---|---|
| **JPG, PNG, TIFF**: one image per page, 72–600 dpi, JPG quality, page ranges | **JPG, PNG, HEIC, TIFF**: one or many images (mixed types allowed), combined or separate; page size, orientation, placement, margins; multi-page TIFF |
| **Word (DOCX)**: headings, paragraphs, fonts, bold/italic/colour, real tables, images, page breaks | **Word** (DOCX, DOC, ODT): full layout via the built-in LibreOffice |
| **Excel (XLSX)**: aligned columns become cells, numbers stay numbers; a sheet per page or one sheet | **Excel** (XLSX, XLS, ODS): optional fit-each-sheet-to-one-page |
| **PowerPoint (PPTX)**: one slide per page with positioned, editable text boxes and images | **PowerPoint** (PPTX, PPT, ODP): one page per slide |
| **HTML**: *Keep layout* (positioned) or *Reflowable* (semantic headings, paragraphs, tables) | **HTML**: paginated with WebKit; remote content blocked unless allowed |
| **TXT**: text in reading order, table cells tab-separated, optional page markers | **TXT / Markdown** (as plain text) and **RTF**: paginated, selectable text |

**Scanned PDFs:** each PDF is labelled *Text PDF*, *Scanned*, or *Partly scanned*.
For Word, Excel, PowerPoint, HTML, and TXT output, scanned pages are read with
on-device OCR, and the result says how many pages used it. If OCR is off and a page
has no text, the result says so, so output is never silently incomplete.

## Screens

| Screen | What it does |
|---|---|
| Home | Drop zone, the two conversion categories with their formats, frequently used conversions, recent conversions |
| PDF to Other Formats | The 8 PDF conversions, with badges showing OCR support |
| Other Formats to PDF | The 10 to-PDF conversions, with badges showing which use LibreOffice |
| Conversion workspace | **Upload** (name, size, format, pages, text/scanned label, remove, reorder, unlock protected PDFs) → **Configure** (only the settings that apply, save location) → **Convert** (progress per file and overall, cancel, keeps running in the background) → **Export** (original → converted names, folder, Open, Show in Finder, Convert More Files) |
| Recent Conversions | File, conversion, date, status, and location; Open, Show in Finder, remove, clear, search. Stored in `~/Library/Application Support/ConvertFiles/history.json` |
| Settings | Appearance, save location and default folder, image resolution and quality, PDF page sizes, OCR and table detection, Word engine, Office engine status, history, privacy, about |

Every conversion runs one batch at a time. If a file fails, the reason is shown on
that file, and the rest of the batch continues.

## Privacy and safety

- Files are converted on your Mac and never uploaded. There's no account, analytics, or tracking.
- Originals are never modified. Converted files never overwrite anything: a name
  clash becomes `Report (2).docx`. Multi-file results (one image per page) go into
  their own folder.
- Working files live in a private temporary folder (permissions `0700`). They're
  deleted after each conversion, when the app quits, and at the next launch after a crash.
- History stores names, formats, dates, status, and paths only, never file contents.
  It can be turned off or cleared.
- The internet is used only if you turn on *Load images and styles from the internet*
  for an HTML conversion. It's off by default.
- The bundled LibreOffice runs offline, as a hidden background process (no Dock icon),
  with a throw-away profile. It never sees your own LibreOffice settings.
- Password-protected PDFs are unlocked only for the conversion. Passwords aren't saved.

## Releasing

```sh
Scripts/release.sh 1.1.0
```

The script:

1. Checks that you're on an up-to-date, clean `main`.
2. Sets the version in `Resources/Info.plist`.
3. Runs the tests.
4. Builds the app with LibreOffice and zips it as `build/ConvertFiles.zip`.
5. Commits the version change, tags `v1.1.0`, and pushes.
6. Publishes a GitHub release marked **Latest**, with `ConvertFiles.zip` attached.

Release notes come from `docs/release-notes/v1.1.0.md` if that file exists;
otherwise GitHub generates them. The install command always fetches
`releases/latest/download/ConvertFiles.zip`, so keep that asset name.

To ship a build without the macOS warning, sign it with a Developer ID
(`SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" Scripts/release.sh 1.1.0`),
then notarize the zip with `xcrun notarytool` before users download it. The embedded
LibreOffice is re-signed with the same identity.

## Dependencies and licensing

- **Apple frameworks:** SwiftUI, AppKit, PDFKit, Core Graphics, ImageIO, Vision,
  WebKit, Compression, and QuickLookThumbnailing. DOCX, XLSX, and PPTX files are
  written by the app's own Office Open XML writers. There are no third-party Swift packages.
- **LibreOffice** (The Document Foundation, Mozilla Public License 2.0) is bundled at
  `Contents/Helpers/LibreOffice.app` by `Scripts/bundle_libreoffice.sh`. It's the official
  macOS release with unused parts removed (help, gallery, dictionaries, templates,
  wizards, PDF import, Java, Python, and extra icon themes; 808 MB → 482 MB). Its
  Info.plist is changed so it stays out of the Dock and Finder's "Open With" menu, and
  it's re-signed. No source code is modified. Its licence files are in
  `Contents/Resources/Acknowledgements/LibreOffice` (Settings → *View LibreOffice License*).
- The app isn't sandboxed, because it launches LibreOffice as a separate process.
  It's meant for direct download, not the Mac App Store.

## Project structure

```
Sources/ConversionEngine/     UI-free engine: formats, converters, PDF analysis, OCR,
                              layout analysis, DOCX/XLSX/PPTX/ZIP writers, LibreOffice runner
Sources/ConvertFiles/         SwiftUI app (MVVM): App, Models, ViewModels, Views, DesignSystem
Tests/ConversionEngineTests/  Swift Testing suites
Resources/Info.plist          bundle info and document types
Scripts/                      build_app.sh, bundle_libreoffice.sh, release.sh, test.sh, make_icon.swift
docs/                         README logo and release notes
```

## Known limitations

- Apple silicon only. An Intel build would need the Intel version of LibreOffice and
  a separate download.
- PDF → Word, Excel, PowerPoint, and HTML rebuild structure from where text sits on
  the page. Simple documents convert well. Multi-column layouts can come out as
  tables, and complex designs may need touch-ups.
- Embedded JPEG images are extracted unchanged. Other image types (CMYK, indexed,
  masked) are cropped from a 150 dpi page render.
- OCR accuracy depends on scan quality, and recognized text doesn't keep the original fonts.
- Markdown converts as plain text.
- Downloaded builds are ad-hoc signed, so macOS asks for permission on first launch
  (see [Install](#install)).
