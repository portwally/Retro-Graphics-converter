# Changelog

## Version 4.6.2 - 2026-12-25

### New Formats

Files written by BitPast 4.7.2 and later:

- **Plus/4 Botticelli and Multi Botticelli**: 10,050-byte pictures that load at $7800, also from D64/D71/D81 disks
- **VIC-20 Viewer Programs**: the `.prg` files that load at $1001 and show their picture when run, in HiRes and LowRes, also from disks
- **CoCo LOADM Pictures**: PMODE 1 and 3 pictures saved as Disk BASIC files show the CoCo's real green, yellow, blue and red. Raw screen dumps keep their previous colors
- **MSX Screen 5 with Palette**: BSAVE files of $0000-$769F open with the palette stored at $7680

### Fixes

- **Plus/4 Colors**: red and blue were swapped in all Plus/4 pictures
- **CoCo PMODE 3 or 4**: the two modes have the same file size and are told apart by their contents; this is now more reliable
- **CoCo 3 320x200 or 640x200**: most 32,000-byte 320x200 pictures and many 640x200 ones opened in the wrong mode; the detection is new
- **CoCo 3 Brown**: the default palette's brown is now the GIME's color 36, as in BitPast
- **Palette Edits Keep Other Changes**: editing or resetting colors after a crop, rotation, flip, invert or adjustment redrew the whole original picture and lost those changes. They are now kept, and palette edits can be undone (one drag in the color panel is one step)
- **Crop Selection**: every drag starts a new selection. The selection stays on the same pixels when zooming, is cleared when another picture is chosen, and always matches the cropped area
- **Movie Crossfade**: crossfade and zoom transitions no longer get darker halfway
- **Dropping Folders**: a folder dropped on the window is now scanned like an opened one
- **Import Messages**: opening disk images no longer ends with "Loaded 0 image(s)", and unreadable files and disk images are named
- **Export Errors**: pictures that could not be exported are listed with the reason, also for screensavers and movies. A failed upscale is no longer saved at 1x
- **Disk Catalog Import**: selected files that are not marked as pictures but can be decoded are now imported, files that are not pictures are named, and progress is shown
- **Long Folder Scans**: reading files can be stopped with a Stop button (or Esc); what was found so far is kept. Files over 100 MB inside a folder are skipped
- **Movie Export**: an existing movie is only replaced once the new one is finished
- **Screensaver Export**: exporting again under the same name moves the pictures that are no longer part of it to the Trash
- **ZX Spectrum Screens without Colors**: `.scr` files with only the 6,144 pixel bytes were drawn as noise by the CoCo decoder; they now open in black and white
- **Help**: `.trd` and `.img` added to the list of disk images

## Version 4.6.1 - 2026-12-10

### Interface

- **Import Panel**: the empty Image Browser now shows an icon, "Drag Images Here" and an Open Images button, as in BitPast

### Fixes

- **C64 Pictures Imported from Disks**: importing from a D64/D71/D81 catalog passed each file to the decoder with a ProDOS file-type tag (`NAME#020000`), which hid the extension and turned off C64 detection by size and load address. Most of the new C64 formats did not import (11 of the 59 pictures on the C64 test disk), and Centauri Logo pictures came out as garbled Hi-Res. The tag is now only added for ProDOS and DOS 3.3 files

## Version 4.6 - 2026-10-31

More pictures from Apple IIgs and Commodore 64 disks, and correct colors for 640-mode pictures.

### New Formats and Pictures

- **Large APF Pictures**: Apple Preferred Format pictures larger than the screen - up to 2048 lines, such as 640x480 and 800x600 3200-color pictures - now open; they were rejected above 400 lines. Palette editing works on them too
- **Packed SHR under the PaintWorks Type**: packed Super Hi-Res screens saved with type $C0/$0000 (the PaintWorks type) but stored as plain PackBytes now open; 55 such pictures on real game disks were shown as unsupported
- **Packed Hi-Res and Double Hi-Res (FOT $08)**: Apple's PackBytes-compressed Hi-Res and Double Hi-Res files now open
- **Apple IIgs Finder Icons**: icon files (ProDOS type $CA) open as a sheet of all their icons, large and small, in the Finder's 640-mode colors. The colors can be edited in the palette editor
- **More C64 Formats**: Doodle, Hi-Eddi, Hires-Editor, Hi-Pic Creator, Run Paint, Vidcom 64, Picasso 64, Dolphin Ed, Blazing Paddles, Wigmore Artist 64, Image System, Saracen Paint, CDU-Paint, Micro Illustrator, Drazpaint, Star Painter and plain 8,002-byte hires bitmaps now open, as do packed Koala (GG), packed Doodle (JJ), packed Drazpaint and Amica Paint pictures. Files on C64 disks have no extension, so they are recognized by size and load address (and GG/JJ names). Palette editing works for all of them
- **C64 FLI and Interlace**: FLI, FLI Designer, FLI Graph, FLI Editor, FLI Profi, AFLI, Hires FLI Designer, CFLI, Flash FLI, Big FLI, Flip, Hires Manager, Gunpaint, Funpaint, Pixel Perfect, Drazlace, True Paint, ECI, Hires Interlace, Interlace Hires Editor, Hireslace Editor, Cheese and Image System hires pictures now open, packed versions included. Interlaced pictures show both frames blended, as on a real C64. FLI pictures are 296 pixels wide, as the leftmost 24 pixels are lost to the FLI bug

### Fixes

- **640-Mode Colors**: 640-mode Apple Preferred Format pictures (about 360 on the test disks) were drawn with only the first 4 palette colors; each of the 4 pixels in a byte now uses its own quarter of the palette, as on the IIgs
- **640-Mode Screens**: 32 KB Super Hi-Res screens whose lines are set to 640 mode were drawn as 320 mode and came out garbled; they are now drawn 640 pixels wide, also when packed and in the palette editor
- **Packed Screens Saved as PaintWorks**: a packed screen saved with the PaintWorks type is no longer drawn as noise; the PaintWorks palette header is checked first
- **Centauri Logo Editor**: .cle pictures were shown as Apple II Hi-Res; fixed
- **Packed Hi-Res and Double Hi-Res Outside a Disk**: packed (PackBytes) Hi-Res and Double Hi-Res files opened only straight from a disk image, where the ProDOS type is known; saved as files (`.fot`, or the `.dat` that Export Files writes) they did not open. `.fot` files now open, and so do untagged `.dat`, `.bin` and extension-less files that are a complete PackBytes stream unpacking to exactly one screen

## Version 4.5 - 2026-10-11

A stability and correctness release following a full code audit. The disk readers and decoders were
checked against 3,368 real Apple II disk images, public sample files for the other platforms, and tens of thousands of generated test files.

### Crash and Hang Fixes

- **Atari ST Disks**: Fixed a divide-by-zero when a disk's boot sector reports zero sectors per track
- **DreamGrafix**: Fixed a crash on malformed LZW data (two clear codes in a row)
- **Amiga IFF**: Files with invalid bitplane counts no longer crash or try to allocate gigabytes of memory
- **Corrupt Disks**: Subdirectories that point back at a parent folder (ProDOS, ADF, Atari ST, MSX) no longer cause endless recursion
- **Drag & Drop**: Fixed a race when dropping several files at once that could crash or lose files
- **Movie Export**: Export now stops with an error instead of hanging forever when the video writer fails
- **VIC-20**: Fixed unsafe memory handling when creating the image

### Disk Images

- **Apple II Disks Misdetected as CoCo**: About one in nine Apple II disks (.dsk, .do, .po) opened as a "CoCo RS-DOS" disk full of garbage files. Apple II volumes are now checked before the formats that can only be recognized by heuristics
- **DiskCopy 4.2**: Apple DiskCopy 4.2 images are now supported
- **ZX Spectrum TR-DOS**: Files were read from the wrong place on standard .trd images (the reader assumed 32 sectors per track instead of 16). The track layout is now detected per disk; images cut off after the last used track are accepted
- **BBC Micro DFS**: .ssd/.dsd images shorter than a full disk are now accepted (most are); double-sided .dsd images show the files of both sides; files in other DFS directories keep their directory letter; start sector and file length are read from the correct catalog bits; I/O processor load addresses are shown as $FFxxxx, as BBC tools show them
- **Other Platforms' Disks**: On Atari, MSX, CPC, BBC, CoCo and Spectrum disks, files are no longer listed as Apple II or other foreign picture formats just because of their size
- **Commodore D71 and D81**: 1571 and 1581 disk images are now read, as are 40-track D64 images and 80-track D71 images (previously only standard D64 worked)
- **CoCo RS-DOS Disks**: Real RS-DOS disks now read correctly - directory entries were read one byte off (wrong names, BASIC programs hidden) and files past the directory track came from the wrong place. Double-sided disks show both sides; disks from older BitPast versions still open
- **Commodore Directories**: The last file of every directory sector (files 8, 16, 24 ...) was missing from D64, D71 and D81 catalogs; file and disk names are now read as PETSCII, so hidden control codes (Koala Painter names start with one) no longer show up as odd characters
- **ProDOS Subdirectories on DOS-Ordered Disks**: Folders on ProDOS volumes stored in DOS sector order (.dsk, .do) are now listed; they were skipped before
- **DOS 3.3 Filenames**: Names containing spaces are no longer cut off at the first space ("GRID SCRUNCH" was shown as "GRID")
- **DOS 3.3 Catalog**: The catalog is validated and read from the sector the disk's VTOC points to
- **Type Column**: The catalog browser now shows the correct file type for every disk format. Previously the ProDOS type table was applied to all disks, so DOS 3.3 binaries appeared as "TXT", C64 programs as "PCD", and files on Atari, MSX, CPC, BBC, CoCo, Amiga and TR-DOS disks as "NON"
- **Several Disks at Once**: When more than one disk image is opened together, their catalog browsers now open one after another instead of only the last one appearing
- **Export Files**: Exporting raw files from a catalog keeps subfolders, no longer overwrites same-named files, picks sensible extensions per disk format, and reports failures instead of stopping silently

### Format Detection

- **Atari ST .PI3**: Degas high-resolution files were decoded as CoCo 3 pictures; now recognized correctly
- **Atari ST .ART and .DOO**: Art Director, GFA Artist, Palette Master and Doodle pictures are now supported; they were decoded as garbled CoCo 3 or MacPaint pictures
- **NEOchrome**: .NEO files were decoded as CoCo 3 pictures; now recognized by extension and by size
- **.BIN and .PIC Files**: A file with one of these extensions that is not a TRS-80/CoCo picture is now passed on to the other decoders (an HGR picture named PIC.BIN used to be rejected)
- **CoCo 3 Detection**: Only files with the exact CoCo 3 layout (whole 160-byte lines, optionally with a palette) are taken as CoCo 3 by size; a 32,768-byte Apple IIgs picture named .PIC or .BIN now opens as SHR, and a 32,000-byte .PIC as an Atari ST Doodle picture, as in RECOIL
- **Files Without Extension**: A name without a dot is no longer treated as its own extension
- **Atari 8-bit**: .PIC, .GR5 and .GR10 files with embedded palettes are now recognized
- **Fewer False Positives**: Unknown files of 38,400 bytes or more are no longer shown as SHR 3200 pictures (music and data files on real disks were listed as images); PCX, Paintworks and extension-less MacPaint detection now check the file header
- **IIgs Animations**: PaintWorks animation files ($C2) now show their first frame

### Decoders

- **BMP**: Top-down and 32-bit files now load correctly; compressed and 16-bit variants are decoded by the system
- **Amiga IFF**: Color maps shorter than the image's color depth are kept instead of being replaced by grayscale; Extra-Half-Brite images get their half-bright colors (also when the file stores 64 palette entries, whose upper half the Amiga ignores); images with a mask plane are no longer garbled
- **C64 Advanced Art Studio**: 10,018-byte pictures were decoded with the Koala layout and came out corrupted; fixed
- **MSX Screen 8**: Red and green were swapped; fixed
- **Atari ST High Resolution**: Degas .PI3 and NEOchrome high-res pictures are shown in black and white, as on the ST
- **MacPaint**: Files with a MacBinary header are now decoded correctly
- **MSX Screen 7**: Now decoded at its real 512x212 resolution
- **MSX**: Raw screen dumps whose first byte happens to be $FE are no longer rejected
- **TRS-80 CoCo**: Added PMODE 1 (128x96, 4 colors); pictures saved from Disk BASIC with a file header (e.g. CoCoMax .MAX) are now recognized; 640x200 CoCo 3 pictures imported from a disk are no longer shown as 320x200
- **MacPaint**: PackBits no-op bytes are handled correctly

### Palette Editing

- **Apple Preferred Format**: Palette editing now works for APF pictures, the most common Apple IIgs format. Before, edits had no effect or drew garbage
- **816/Paint and DreamGrafix**: 256-color pictures are unpacked before re-rendering
- **More Platforms**: Palette edits now take effect for Amstrad CPC, Atari 8-bit, BBC Micro, Plus/4, VIC-20, TRS-80/CoCo, C64 hi-res, NEOchrome and MSX Screen 1/7. If a color is not used in the picture, the status bar says so
- **Accurate Palettes**: ZX Spectrum colors no longer shift after an edit; Amstrad CPC shows the inks actually used by the file; MSX Screen 5/7 show the palette found in the file
- **Scanline Tracking**: The palette shown while moving the mouse over a multi-palette SHR picture now follows all 200 lines (it only tracked the top 16)
- **Palette Editor**: Reset and Paste are applied in one step (Reset on a 3200-color picture used to re-render the image 3,200 times); the editor opens on the palette of the line under the mouse; the color panel follows Reset and Paste instead of keeping the last picked color; the palette list scrolls to the line the editor opens on; DreamGrafix pictures are redrawn by their decoder after an edit, at their real size

### Keyboard Shortcuts

- **File**: Cmd+O Import, Cmd+E Export
- **Selection**: Cmd+A Select All Images, Delete (or Cmd+Delete) removes the selected images; the next image then becomes the current one
- **View**: Cmd +, Cmd -, Cmd 0 for Zoom In, Zoom Out and Fit to Window
- **Navigation**: Arrow keys for previous/next image, Home and End for first/last
- The same commands are available in the File, Image and View menus
- In text fields, Cmd+A and Cmd+Delete edit the text as usual instead of selecting or removing images

### User Interface

- **Browser Filter**: The "Atari ST" filter and the "Modern" filter for .jpg files now work; added filters for Atari 8-bit, BBC Micro, MSX, Plus/4, VIC-20 and TRS-80/CoCo
- **Export**: Images that share a name no longer overwrite each other or existing files (" 2", " 3" is appended); a single message is shown when original data is unavailable
- **Upscale, Rotate, Flip**: Now work for indexed-color and 16-bit images (PNG/GIF sources)
- **Undo**: A batch transform is one undo step; the menu item is now "Undo"
- **Selection**: Changing the filter removes hidden images from the selection, so Delete and Export only act on visible images
- **Adjustments**: The brightness/contrast preview is cleared when the popover is closed without applying
- **Thumbnails**: Keep the picture's aspect ratio
- **Histogram**: Drawn as bars, so pictures with only a few colors show clearly (they were thin spikes, invisible at black and white)
- **Empty Browser**: Shows a hint to drag and drop pictures or disk images, or that the filter hides all pictures
- **Info Bar**: Shows the picture's real size, also after a crop or rotate (it showed the format's nominal size)
- **Movie Export Sheet**: Fits on small screens
- **Toolbar Labels**: The zoom labels are no longer cut off ("Zo...") and the Fit button shows its label; the zoom buttons are labelled Out / In with full tooltips
- **Single Window**: The app now uses one window, so Undo and Recent Folders no longer act on several windows at once
- **Help**: Updated to match the app

### App Store (Sandboxed) Version

- **Recent Folders**: Folders are remembered with their access permission, so they open again after the app is restarted (they could not be read before)
- **Export Files and Screensavers**: Writing to the Downloads and Pictures folders is now allowed; both failed in the App Store version
- **Import Folders**: A folder can now be chosen in the Import panel (the Open button stayed disabled)
- **Status Messages**: Results and errors are shown at the right of the status bar; they were never displayed
- **Exported Disk Files**: The export folder no longer carries the disk name's padding spaces, and Commodore files always get their .prg/.seq extension, also when the name contains a dot

### Code Quality

- Removed about 1,650 lines of unused code, including `ImageCropView.swift` and the legacy disk-reading path
- Palette re-rendering for IFF, APF, MSX and MacPaint now uses the same code as decoding, so the two cannot drift apart

---

## Version 4.3.1 - 2026-03-07

### Code Quality Improvements

- **Shared LZW Decompressor**: Extracted the DreamGrafix LZW decompression algorithm (GIF-style variable-width, 9-12 bits) into a single shared utility class `LZWDecompressor`. Previously the same ~110-line implementation was duplicated across three files (`DreamGrafixDecoder.swift`, `PaletteRenderer.swift`, `PaletteExtractor.swift`). All three now call `LZWDecompressor.decompressDreamGrafixLZW(data:)`.
- **Translated German Comments to English**: Standardized all source code comments to English for consistency and accessibility. Translated 11 German comments across `ImageTypes.swift`, `DiskCatalog.swift`, `DiskImageReader.swift`, and `ContentView.swift`.

### Files Added

- `SHRConverter/Utilities/LZWDecompressor.swift` - Shared LZW decompression utility for DreamGrafix format

### Files Modified

- `SHRConverter/Decoders/DreamGrafixDecoder.swift` - Removed private `decompressLZW12()`, now uses shared `LZWDecompressor`
- `SHRConverter/Decoders/PaletteRenderer.swift` - Removed private `decompressDreamGrafixLZW()`, now uses shared `LZWDecompressor`
- `SHRConverter/Decoders/PaletteExtractor.swift` - Removed private `decompressDreamGrafixLZW()`, now uses shared `LZWDecompressor`
- `SHRConverter/Models/ImageTypes.swift` - Translated German comment to English
- `SHRConverter/Models/DiskCatalog.swift` - Translated German comments to English
- `SHRConverter/Decoders/DiskImageReader.swift` - Translated German comment to English
- `SHRConverter/Views/ContentView.swift` - Translated German comments to English

---

## Version 4.3 - 2026-02-01

### ZX Spectrum TR-DOS Support

- **TR-DOS Disk Images**: Added full support for ZX Spectrum TR-DOS disk images (.trd files)
- **Beta Disk Interface**: Reads the most common ZX Spectrum disk format used by the Beta Disk Interface
- **Directory Parsing**: Parses TR-DOS directory structure (sectors 0-7) with up to 128 files
- **Double-Sided Disks**: Supports 80-track double-sided disks (640KB) with linear sector addressing
- **Auto-detect Screens**: Automatically identifies ZX Spectrum screen files (6912 bytes, .scr extension)
- **BitPast Compatibility**: Fully compatible with TR-DOS disks created by BitPast

### Commodore VIC-20 Support

- **VIC-20 Graphics Formats**: Added full support for Commodore VIC-20 computer graphics formats:
  - **HiRes Mode** (176×184, 2 colors per 8×8 cell): High-resolution bitmap mode with 22×23 character cells
  - **Multicolor Mode** (88×184, 4 colors per 4×8 cell): Multicolor mode with double-wide pixels
- **16-Color Palette**: Uses authentic VIC-20 VIC chip palette with 8 base colors + 8 light variants
- **PRG File Support**: Decodes PRG files containing BASIC stub, viewer code, screen/color RAM, and custom charset
- **Auto-detect Mode**: Automatically distinguishes HiRes from Multicolor based on color RAM data
- **BitPast Compatibility**: Imports VIC-20 graphics files exported from BitPast

### TRS-80 CoCo 3 Improvements

- **Embedded Palette Support**: Added detection of embedded GIME palettes in CoCo 3 320x200 16-color files
  - Supports 32016-byte files with 16-byte GIME palette at the start (palette + pixels)
  - Supports 32016-byte files with 16-byte GIME palette at the end (pixels + palette)
  - Validates palette bytes are valid GIME indices (0-63)
- **640x200 4-Color Mode**: Added auto-detection for CoCo 3 640x200 4-color mode vs 320x200 16-color mode
  - Uses content heuristics (nibble patterns, pixel correlation) to distinguish modes with same file size
  - Fixed palette mapping to match BitPast (Black, White, Red, Green)
- **GIME RGB222 Palette**: Uses correct GIME chip 64-color palette calculation (R×16 + G×4 + B, each channel scaled by 85)
- **BitPast Compatibility**: Palette and rendering verified compatible with BitPast's coco3Fixed16 format for both 16-color and 4-color modes
- **Palette Display**: Info bar now correctly extracts and displays embedded CoCo 3 palettes, showing 4 or 16 colors based on mode

### Bug Fixes

- **D64 File Extraction Off-by-One**: Fixed critical bug in D64 disk image extraction that caused 1-byte misalignment. The last sector's byte count was incorrectly interpreted (byte 1 is the offset to the byte after the last data byte, not the count). This caused VIC-20 and other files loaded from D64 disks to display with visual artifacts (dots, colored lines, corrupted graphics).
- **VIC-20 Multicolor Header Parsing**: Improved color extraction from PRG headers with direct offset checking for BitPast format, ensuring correct color0, color1, and color3 values are read from $900F and $900E register writes.

### Commodore Plus/4 Support

- **Plus/4 Graphics Formats**: Added full support for Commodore Plus/4 computer graphics formats:
  - **HiRes Mode** (320×200, 2 colors per 8×8 cell): High-resolution bitmap mode
  - **Multicolor Mode** (160×200, 4 colors per 4×8 cell): Multicolor bitmap mode with wider pixels
- **128-Color TED Palette**: Uses authentic Plus/4 TED chip palette (16 hues × 8 luminance levels)
- **D64 Disk Image Support**: Import Plus/4 graphics directly from C64/Plus4 D64 disk images
- **BitPast Compatibility**: Imports files exported from BitPast with correct colors
- **Smart Format Detection**: Distinguishes Plus/4 files from C64 Koala format using heuristics on file headers

### Atari 8-bit (400/800/XL/XE) Support

- **Atari 8-bit Graphics Formats**: Added full support for Atari 8-bit computer graphics formats:
  - **GR.8** (320×192, 2 colors): Hi-res monochrome mode
  - **GR.9** (160×192, 8 luminances): GTIA mode with 16 shade values mapped to 8 distinct luminance levels
  - **GR.10** (160×192, 9 colors): GTIA mode with 9 programmable colors
  - **GR.11** (160×192, 16 colors): GTIA mode with 16 hue colors at one luminance
  - **GR.15/GR.7** (160×192, 4 colors): Standard 4-color graphics mode
  - **MIC** (MicroIllustrator): Popular paint program format with embedded palette
- **ATR Disk Image Browser**: Added full support for reading Atari 8-bit ATR disk images (.atr files)
- **Atari DOS 2.0/2.5 Filesystem**: Parses Atari DOS directory structure (sectors 361-368) and extracts files following sector chains
- **Multiple Disk Densities**: Supports single density (90KB), enhanced density (130KB), and double density (180KB) disk images
- **CTIA/GTIA Palette**: Uses authentic 128-color Atari palette (16 hues × 8 luminance levels)
- **Auto-detect Images**: Automatically identifies and displays Atari 8-bit graphics files extracted from ATR disks
- **BitPast Palette Integration**: Reads embedded color register data from BitPast-exported files for accurate color reproduction
- **Correct Aspect Ratio**: GTIA modes (GR.9, GR.10, GR.11) display at 160×192 with 2x horizontal pixel stretching for correct aspect ratio
- **Truncated Extension Detection**: Automatically detects GR.10 files when Atari DOS truncates extension to "GR1"

### BBC Micro Improvements

- **DFS Disk Browser**: Added full support for reading BBC Micro DFS disk images (.ssd and .dsd files)
- **DFS Filesystem**: Parses Acorn DFS directory structure (sectors 0-1) and extracts files
- **Multiple Disk Sizes**: Supports 100KB (40 track SS), 200KB (40 track DS), and 400KB (80 track DS) disk images
- **Load Address Detection**: Displays BBC Micro load addresses for identifying screen memory files
- **Auto-detect Screens**: Automatically identifies MODE 0-5 screen files by size (10KB/20KB) and load address
- **BitPast Palette Integration**: Reads embedded palette data from BitPast-exported files for accurate color reproduction
- **Correct Aspect Ratio**: MODE 2 and MODE 5 now display at 320×256 with proper 2x horizontal pixel stretching
- **Fixed MODE 2 Decoding**: Corrected pixel order (left pixel from odd bits, right pixel from even bits)

---

## Version 4.2 - 2026-01-29

### Amiga HAM Mode Support

- **HAM6/HAM8 Decoding**: Added full support for Amiga Hold-And-Modify (HAM) mode images. HAM6 displays up to 4096 colors, HAM8 displays up to 262144 colors.
- **CAMG Chunk Parsing**: IFF decoder now parses the CAMG chunk to detect HAM and EHB (Extra Half-Brite) viewport modes.
- **HAM Palette Display**: Palette editor now shows the actual colors extracted from the rendered HAM image (up to 256 most frequent colors), sorted by frequency. This provides a useful view of the colors actually used in the image rather than just the base palette.

### Histogram Improvements

- **Accurate Color Count**: Fixed the histogram "Colors" statistic to correctly count unique RGB colors in the image. Previously it counted histogram bins rather than actual unique color combinations.
- **HAM Color Accuracy**: HAM images now show the actual number of unique colors displayed (e.g., hundreds or thousands) rather than just the base palette size.

### PCX Format Improvements

- **EGA 16-Color Planar**: Fixed decoding of EGA 16-color PCX files (1 bit/pixel, 4 planes). Previously showed only 1/4 of the image with wrong colors.
- **EGA 64-Color Planar**: Added support for EGA 64-color mode PCX files (2 bits/pixel, 4 planes) with proper 6-bit RGB palette.
- **CGA 4-Color Mode**: Fixed CGA PCX files that have incorrect headers (claims 1 bit/pixel but bytesPerLine indicates 2 bits/pixel). Now auto-detects this mismatch and decodes correctly.
- **4-Bit Packed Mode**: Added support for 16-color packed PCX files (4 bits/pixel, 1 plane).
- **Monochrome Mode**: Fixed 1-bit monochrome PCX files (1 bit/pixel, 1 plane).
- **Standard EGA/VGA Palettes**: Added proper default EGA 16-color and EGA 64-color palettes when header palette is missing.
- **PCX Palette Editing**: Added full palette editor support for all PCX formats (CGA 4-color, EGA 16-color, EGA 64-color, VGA 256-color, monochrome). Click any color to edit it and see the image update in real-time.

### BBC Micro Improvements

- **New .bbc Extension**: Added support for .bbc file extension commonly used for BBC Micro screen dumps.
- **Smart Mode Detection**: Parser now auto-detects BBC Micro mode from filename (e.g., "picture mode 2.bbc" loads as MODE 2).
- **Fixed Memory Layout**: Corrected decoder to use proper BBC Micro character-cell based screen memory organization (8 bytes per character column).
- **All Modes Supported**: MODE 0 (640x256, 2 colors), MODE 1 (320x256, 4 colors), MODE 2 (160x256, 16 colors), MODE 4 (320x256, 2 colors), MODE 5 (160x256, 4 colors).

### Amiga ADF Disk Image Support

- **ADF Disk Browser**: Added full support for reading Amiga ADF disk images (.adf files).
- **AmigaDOS Filesystem**: Parses AmigaDOS/FFS filesystem structure including root block, directories, and file headers.
- **File Extraction**: Extracts files from ADF disks with support for both OFS (Original File System) and FFS (Fast File System).
- **Directory Support**: Browse nested directories within ADF disk images.
- **Auto-detect IFF Images**: Automatically identifies and displays IFF/ILBM images stored on Amiga disks.
- **DD and HD Disks**: Supports both Double Density (880KB) and High Density (1.76MB) disk images.

### Amstrad CPC Disk Image Support

- **CPC DSK Disk Browser**: Added full support for reading Amstrad CPC disk images (.dsk files in CPCEMU format).
- **Format Detection**: Automatically distinguishes CPC DSK from Apple II DSK by detecting the unique "MV - CPC" or "EXTENDED CPC DSK File" header signatures.
- **Extended Format**: Supports both standard CPCEMU DSK and extended DSK formats with variable sector sizes.
- **CP/M Filesystem**: Parses the CP/M-like directory structure used by AMSDOS.
- **Multi-extent Files**: Correctly handles files spanning multiple directory extents.
- **Auto-detect Images**: Identifies and displays Amstrad CPC graphics files (SCR, etc.) stored on disks.

### Atari ST Disk Image Support

- **ST Disk Browser**: Added full support for reading Atari ST disk images (.st files - raw sector dumps).
- **FAT12 Filesystem**: Parses the FAT12 filesystem structure used by Atari ST floppies, including boot sector BPB, allocation table, and directory entries.
- **Multiple Disk Sizes**: Supports 360KB (SS/DD), 720KB (DS/DD), and 1.44MB (DS/HD) disk images.
- **Directory Support**: Browse nested directories within ST disk images.
- **Auto-detect Images**: Automatically identifies and displays Degas (.PI1/.PI2/.PI3), NEOchrome (.NEO), and IFF/ILBM images stored on disks.

### MSX Disk Image Support

- **MSX Disk Browser**: Added full support for reading MSX disk images (.dsk files with FAT12 filesystem).
- **FAT12 Filesystem**: Parses the FAT12 filesystem structure used by MSX computers, including boot sector BPB, allocation table, and directory entries.
- **Multiple Disk Sizes**: Supports 360KB (SS/DD) and 720KB (DS/DD) disk images.
- **Directory Support**: Browse nested directories within MSX disk images.
- **Auto-detect Images**: Automatically identifies MSX graphics files (SC2, SC5, SC7, SC8, GRP, SR5, SR7, SR8, GE5, GE7, GE8) including BSAVE format.
- **Smart Detection**: Distinguishes MSX disks from Apple II and CPC disks by validating FAT12 structure and media descriptor.

### Bug Fixes

- **MSX Screen 2 Decoding**: Fixed SC2 file decoding which was showing garbled/corrupted images. The issue had two parts:
  1. MSX .dsk disk images were incorrectly identified as Atari ST disks (both use FAT12 with similar parameters). Added detection for "MSX" OEM signature in boot sector to correctly route to MSX disk reader.
  2. The SC2 decoder used wrong table order. BitPast and common MSX tools save SC2 files as PGT+CT+PNT (Pattern Generator + Color Table + Pattern Name Table), but the decoder expected PGT+PNT+CT. Fixed to use correct order for packed format files.
- **Paintworks Palette Display**: Fixed palette extraction for Paintworks format files (from previous session).
- **ADF OFS File Extraction**: Fixed extraction of larger files from OFS (Original File System) formatted ADF disks. The OFS data block chain could be broken on some disks; now uses the data block table with sequence number sorting for reliable extraction.
- **CPC DSK Block Mapping**: Fixed file extraction from CPC DSK images with non-contiguous track numbering. Some CPC disk images only contain even-numbered tracks, which caused the previous block-to-sector mapping to fail. Now uses linear sector addressing to properly handle all track layouts.
- **CPC Image Detection**: Files extracted from CPC DSK disks with .SCR extension are now forced to be identified as Amstrad CPC graphics instead of being misdetected as Apple II DHGR. The CPC decoder also now accepts files with slight size variations (16000-17000 bytes) instead of requiring exactly 16384 bytes.
- **Amstrad CPC Color Compatibility**: Fixed color display for .scr files exported from BitPast. The 27-color hardware palette is now interpreted identically to BitPast, ensuring imported images display with correct colors. Also fixed Mode 0/Mode 1 bit encoding and mode detection from embedded AMSDOS header palettes.

---

## Version 4.1 - 2026-01-25

### Palette Editor Improvements

- **Reset Button**: Added Reset button in palette editor footer to restore all colors to their original values. Button is disabled when no changes have been made.
- **Improved Click Behavior**: Clicking on color swatches in the main palette bar now opens the full palette editor instead of the color picker directly. This provides a more consistent editing experience.
- **BitPast-Style Editor**: Redesigned palette editor with split view layout featuring palette list on left, color grid on right, larger color swatches (50x50), and color index numbers below each swatch.
- **256-Color Support**: Palette editor now properly displays palettes with up to 256 colors using dynamic grid sizing (4x4 for ≤16, 8x8 for ≤64, 16x16 for >64 colors).
- **Single Palette Mode**: For formats with only one palette, the editor now shows just the color grid without the sidebar list.

### New Format Support

- **C64 Art Studio Hi-Res**: Added support for 9002-byte C64 Art Studio Hi-Res format (2-byte load address + 8000-byte bitmap + 1000-byte screen RAM).
- **MSX Graphics Editor Extensions**: Added support for .GE1, .GE2, .GE5, .GE7, .GE8, .GR5, .GR7, .GR8 MSX graphics file extensions.

### Bug Fixes

- **Fixed MSX Palette Editing**: MSX Screen 5, Screen 8, and Screen 2 images now support live palette editing with proper re-rendering.
- **Fixed Paintworks/Packed SHR Palette Editing**: Paintworks and Packed SHR format images now support live palette editing. Previously these compressed formats couldn't re-render with modified palettes.

- **Fixed Packed SHR Palette Display**: Packed SHR format images now correctly show their palettes. The extractor now decompresses the data before reading palette information.
- **Fixed PI3 Format Detection**: Atari ST Degas .PI3 files were incorrectly identified as TRS-80 CoCo images. Added proper Degas extension detection for .PI1, .PI2, .PI3 files.
- **Fixed Palette Display Cutoff**: Added bottom padding to prevent palette text from being cut off by the status bar.
- **Edit Button Visibility**: The Edit button now appears for all formats with palettes (previously only showed for multi-palette formats).

### Documentation

- **GitHub Link**: Fixed the GitHub repository link in the Help menu to point to the correct URL.
- **C64 Disk Formats**: Added documentation for C64 disk image formats (.d64, .d71, .d81) in Help view and README.

---

## Version 4.0 - 2026-01-22

### Major UI Overhaul

Complete redesign of the application interface with a modern, streamlined layout:

- **New Toolbar Layout**: Reorganized toolbar with Import/Export buttons on the left, zoom controls and tools on the right
- **Bottom Info Bar**: File information and palette display moved to a dedicated info bar at the bottom of the window
- **Status Bar**: New status bar showing real-time counts for Imported, Selected, Removed, and Exported images
- **Export Sheet**: New modal export dialog with format checkboxes (PNG, JPEG, TIFF, GIF, HEIC) and scale options (1x, 2x, 4x, 8x)
- **Mutually Exclusive Export Formats**: "Original" format and modern formats are now mutually exclusive - selecting Original automatically deselects modern formats and vice versa
- **Cleaner Preview Area**: Removed redundant status messages from preview panel for a cleaner look
- **Image Browser Default Visibility**: The sidebar now shows by default when the app opens

### Live Palette Editing

Revolutionary new feature allowing real-time palette color modification:

- **Click-to-Edit Colors**: Click any color swatch in the palette to open the macOS color picker
- **Live Preview**: Modified colors instantly update the preview image in real-time
- **All Palettes Editor**: New "Edit [count]" button for 3200-color and multi-palette images opens a sheet showing all palettes with:
  - Scrollable list of all 200 scanlines (3200-color mode) or all palettes
  - Current scanline highlighted with accent color
  - Click any color to edit with the system color picker
  - Hover tooltips showing line number, color index, and hex value
- **Per-Format Support**: Palette editing works for:
  - Apple IIgs SHR (standard and 3200-color modes)
  - Apple II HGR (6-color artifact palette)
  - Apple II DHGR (16-color palette)
  - Commodore 64 (16-color palette)
  - Amiga IFF (up to 256 colors)
  - Atari ST Degas (16 colors)
  - PC PCX and BMP (indexed color modes)
  - ZX Spectrum (16-color palette)
- **Output Only**: Palette modifications affect exported images only - original files remain unchanged
- **Fixed Palette Indication**: Non-editable palettes (C64, ZX Spectrum) are clearly marked as "fixed"

### Dynamic Palette Display

Intelligent palette visualization that adapts to the image format:

- **Live Scanline Tracking**: For 3200-color mode images, hovering over the preview image updates the palette display in real-time to show the palette for that scanline
- **Multi-Palette Support**: SHR images with SCB-controlled palettes show the active palette for the current scanline
- **Palette Type Labels**: Clear indication of palette type (Fixed, Single, Multiple, Per-scanline)
- **Color Tooltips**: Hover over any color to see its index and hex value
- **Adaptive Large Palette Layout**: Palettes with 256 colors now display in a compact grid (64 colors per row) without scrolling, using the full horizontal space
- **Help View**: New Help menu option explaining all app features and supported formats

### New Palette System Architecture

Complete palette infrastructure for extraction, display, and re-rendering:

- **PaletteInfo Model**: New data model supporting four palette types:
  - `fixed` - Non-editable system palettes (C64, ZX Spectrum)
  - `single` - Single palette (standard SHR, Degas, IFF)
  - `multiPalette` - Multiple selectable palettes (SHR with 16 palettes)
  - `perScanline` - Per-scanline palettes (3200-color mode with 200 palettes)

- **PaletteExtractor**: Extracts palette data from all supported formats:
  - Standard SHR palettes from SCB and color table areas
  - 3200-color palettes (200 scanlines x 16 colors)
  - 3201 compressed format palettes
  - DreamGrafix palettes (256-color and 3200-color modes)
  - APF (Apple Preferred Format) embedded palettes
  - Paintworks format palettes
  - Fixed palettes for HGR, DHGR, C64, ZX Spectrum

- **PaletteRenderer**: Re-renders images with modified palettes:
  - Format-aware rendering for accurate color reproduction
  - Proper handling of different 3200-color format layouts (standard, 3201, DreamGrafix)
  - HGR artifact color rendering with custom palette
  - DHGR 16-color rendering with palette support

### Format Support Improvements

- **3201 Compressed Format**: Full support for compressed 3200-color images with "APP\0" header
- **DreamGrafix Formats**: Complete support for both 256-color and 3200-color DreamGrafix images with LZW decompression
- **APF Format**: Improved Apple Preferred Format palette extraction from MAIN blocks

### Bug Fixes

- **Fixed BMP palette extraction**: BMP files with 256-color palettes were only showing 16 colors. The palette offset was incorrectly hardcoded to 54 bytes. Now correctly calculates the offset as `14 + DIB header size` and respects the `colorsUsed` field from the BMP header.

- **Fixed 3200-color image distortion when editing palette**: Different 3200-color format variants (standard, 3201/Packed, DreamGrafix) have different data layouts. The renderer now properly detects the format and extracts pixel data from the correct location.

- **Fixed colors changing immediately when clicking palette**: Opening the color picker caused immediate color changes due to color space conversion. Fixed by using consistent sRGB color space and adding change tolerance detection.

- **Fixed HGR palette modification not working**: Implemented proper HGR renderer that uses the 6-color artifact palette (Black, White, Green, Violet, Orange, Blue) with correct bit pattern and high-bit logic.

- **Fixed 3201 palette color order**: Colors in 3201 files are stored in reverse order. Fixed palette parsing to correctly reverse color indices.

### Files Added

- `SHRConverter/Models/PaletteInfo.swift` - Palette data model with color, type, and palette info structures
- `SHRConverter/Decoders/PaletteExtractor.swift` - Palette extraction for all supported formats
- `SHRConverter/Decoders/PaletteRenderer.swift` - Image re-rendering with modified palettes
- `SHRConverter/Views/ToolbarView.swift` - New toolbar component with zoom controls
- `SHRConverter/Views/PaletteView.swift` - Palette display with color editing and All Palettes sheet
- `SHRConverter/Views/InfoBarView.swift` - Bottom info bar combining file info and palette
- `SHRConverter/Views/StatusBarView.swift` - Status counter bar
- `SHRConverter/Views/ExportSheet.swift` - Export dialog with format and scale options
- `SHRConverter/Views/HelpView.swift` - Help documentation view with feature descriptions

### Files Modified

- `SHRConverter/Views/ContentView.swift` - Major restructure for new layout, palette editing integration, status tracking, scanline tracking overlay for 3200-color mode
- `SHRConverter/Models/DiskCatalog.swift` - Added paletteInfo and modifiedPalette to ImageItem
- `SHRConverter/Decoders/SHRDecoder.swift` - 3201 format support, DreamGrafix detection improvements
- `SHRConverter/Decoders/DreamGrafixDecoder.swift` - Enhanced 3200-color mode handling
- `SHRConverter/SHRConverterApp.swift` - Added Help menu with HelpView

---

## Previous Versions

For changes prior to version 4.0, please refer to the git history.
