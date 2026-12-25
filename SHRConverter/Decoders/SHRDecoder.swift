import Foundation
import CoreGraphics
import ImageIO
import AppKit

// MARK: - SHRDecoder - Main Entry Point

class SHRDecoder {
    
    static func decode(data: Data, filename: String? = nil) -> (image: CGImage?, type: AppleIIImageType) {
        let size = data.count
        let fileExtension = ImageHelpers.fileExtension(of: filename)

        // Modern image formats (PNG, JPEG, GIF, etc.)
        let modernFormats = ["png", "jpg", "jpeg", "gif", "tiff", "tif", "heic", "heif", "webp"]
        if modernFormats.contains(fileExtension) {
            return ModernImageDecoder.decode(data: data, format: fileExtension)
        }

        // Several platforms share extensions (.pic, .pi3, .gr5, .bin), so an extension
        // match is only a hint: if that platform's decoder rejects the file we fall
        // through to the next candidate and finally to magic/size detection.
        let isAtariScreenSize = (7680...7800).contains(size)   // 40 bytes x 192 lines + optional palette
        let isDegasSize = (size == 32034 || size == 32066)

        // MSX formats by extension
        // SC* = Screen, SR* = Screen Raw, GE* = Graphics Editor, GR* = Graphics
        // Note: gr7 and gr8 are Atari 8-bit modes, not MSX - handled by Atari8bitDecoder.
        // gr5 is used by both; Atari-sized files go to the Atari decoder below.
        let msxExtensions = ["sc1", "sc2", "sr2", "sc5", "sr5", "sc7", "sr7", "sc8", "sr8",
                             "ge1", "ge2", "ge5", "ge7", "ge8", "gr5"]
        if msxExtensions.contains(fileExtension) && !(fileExtension == "gr5" && isAtariScreenSize) {
            let result = MSXDecoder.decode(data: data, filename: filename)
            if result.image != nil { return result }
        }

        // BBC Micro formats by extension
        let bbcExtensions = ["bbc", "bbm0", "bbm1", "bbm2", "bbm4", "bbm5", "mode0", "mode1", "mode2", "mode4", "mode5"]
        if bbcExtensions.contains(fileExtension) {
            let result = BBCMicroDecoder.decode(data: data, filename: filename)
            if result.image != nil { return result }
        }

        // Atari ST Degas formats by extension (.PI1, .PI2, .PI3)
        // .PI3 is also a CoCo 3 extension, so for .PI3 only Degas-sized files are taken here.
        let degasExtensions = ["pi1", "pi2", "pi3"]
        if degasExtensions.contains(fileExtension) && (isDegasSize || fileExtension != "pi3") {
            let result = AtariSTDecoder.decodeDegas(data: data)
            if result.image != nil { return result }
        }

        // Atari ST NEOchrome
        if fileExtension == "neo" {
            let result = AtariSTDecoder.decodeNEOchrome(data: data)
            if result.image != nil { return result }
        }

        // Atari ST Art Director, GFA Artist, Doodle and Palette Master (checked before the
        // CoCo 3 size range, which would otherwise take most of them)
        let atariSTResult = AtariSTDecoder.decodeExtraFormats(data: data, fileExtension: fileExtension)
        if atariSTResult.image != nil { return atariSTResult }

        // ZX Spectrum screen saved without its colors (6144 bytes, the size of a CoCo PMODE screen)
        if fileExtension == "scr" && size == 6144 {
            return RetroDecoder.decodeZXSpectrum(data: data)
        }

        // TRS-80/CoCo formats by extension
        let trs80Extensions = ["max", "cm3", "pi3", "mg3", "pic", "pix", "bin"]
        if trs80Extensions.contains(fileExtension) {
            let result = TRS80Decoder.decode(data: data, filename: filename)
            if result.image != nil { return result }
        }

        // Atari 8-bit (400/800/XL/XE) formats by extension
        // .pic is shared with other platforms, so only Atari-sized .pic files are taken here.
        let atari8bitExtensions = ["gr8", "gr9", "gr10", "gr15", "gr7", "gr11", "gr1", "gr2", "gr3", "gr4", "gr5", "gr6", "mic", "pic"]
        if atari8bitExtensions.contains(fileExtension) && (fileExtension != "pic" || isAtariScreenSize) {
            let result = Atari8bitDecoder.decode(data: data, filename: filename)
            if result.image != nil { return result }
        }

        // Plus/4 Botticelli / Multi Botticelli (BitPast 4.7.2+): 10050 bytes at $7800. Checked before the
        // C64 formats, which share the size (Vidcom 64 at $5800, Picasso 64 at $1800).
        if Plus4Decoder.isBotticelli(data) {
            let result = Plus4Decoder.decodeBotticelli(data: data)
            if result.image != nil { return result }
        }

        // VIC-20 viewer PRG (BitPast 4.7.2+): loads at $1001, 10 SYS 4109
        if VIC20Decoder.isViewerPRG(data) {
            let result = VIC20Decoder.decode(data: data, filename: filename)
            if result.image != nil { return result }
        }

        // More C64 formats (Doodle, Hi-Eddi, Vidcom, Blazing Paddles, packed Koala...): by extension,
        // or by size and load address for files from C64 disks
        if let c64Format = C64Decoder.extraFormatName(data: data, fileExtension: fileExtension, filename: filename),
           let image = C64Decoder.decodeExtraFormat(c64Format, data: data) {
            return (image, .C64(format: c64Format))
        }

        // Magic byte detection
        if size >= 8 {
            if data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47 {
                return ModernImageDecoder.decode(data: data, format: "png")
            }
            if data[0] == 0xFF && data[1] == 0xD8 {
                return ModernImageDecoder.decode(data: data, format: "jpeg")
            }
            if data[0] == 0x47 && data[1] == 0x49 && data[2] == 0x46 {
                return ModernImageDecoder.decode(data: data, format: "gif")
            }
        }
        
        // BMP format
        if size >= 14 && data[0] == 0x42 && data[1] == 0x4D {
            return PCImageDecoder.decodeBMP(data: data)
        }
        
        // PCX format: manufacturer 0x0A, known version, RLE flag 0/1, 1/2/4/8 bits per plane.
        // The first byte alone is not enough - plenty of raw screen dumps start with 0x0A.
        if size >= 128 && data[0] == 0x0A &&
           [0, 2, 3, 4, 5].contains(data[1]) && data[2] <= 1 && [1, 2, 4, 8].contains(data[3]) {
            let result = PCImageDecoder.decodePCX(data: data)
            if result.image != nil { return result }
        }
        
        // Apple IIgs PNT detection - check ProDOS file type first
        if let filename = filename?.lowercased() {
            // ProDOS type $C0 (PNT) with different auxtypes
            if filename.contains("#c00000") {
                // Paintworks Packed Picture. Some programs save a plain packed SHR screen ($C0/$0001
                // layout) under aux $0000. A Paintworks file starts with a palette, whose high bytes
                // are $0R; if it does not, try the packed screen first, as the Paintworks decoder
                // can turn any data into a (wrong) picture.
                let looksLikePaintworks = data.count >= 0x222 && (0..<16).allSatisfy { data[$0 * 2 + 1] & 0xF0 == 0 }
                if !looksLikePaintworks {
                    let packed = PackedSHRDecoder.decodePNT0001(data: data)
                    if packed.image != nil { return packed }
                }
                let paintworks = PackedSHRDecoder.decodePNT0000(data: data)
                if paintworks.image != nil { return paintworks }
                let packed = PackedSHRDecoder.decodePNT0001(data: data)
                if packed.image != nil { return packed }
                return paintworks
            }
            if filename.contains("#c00001") {
                // Packed Super Hi-Res - uses PackBytes
                return PackedSHRDecoder.decodePNT0001(data: data)
            }
            if filename.contains("#c00002") {
                // Apple Preferred Format (APF)
                return PackedSHRDecoder.decodePNT0002(data: data)
            }
            if filename.contains("#c00003") {
                // Packed QuickDraw II PICT
                return PackedSHRDecoder.decodePNT0002(data: data)  // Try APF decoder
            }
            
            // ProDOS type $C0 (PNT) auxtype $8005 - DreamGrafix LZW compressed
            if filename.contains("#c08005") {
                return DreamGrafixDecoder.decodeDreamGrafixPacked(data: data)
            }

            // ProDOS type $C1 (PIC) with different auxtypes
            if filename.contains("#c10000") {
                // Unpacked Super Hi-Res Screen
                if data.count >= 32000 {
                    return (AppleIIDecoder.decodeSHR(data: data, is3200Color: false), .SHR(mode: "Standard", width: 320, height: 200))
                }
            }
            if filename.contains("#c10002") {
                // SHR 3200 Color
                if data.count >= 38400 {
                    return (AppleIIDecoder.decodeSHR(data: data, is3200Color: true), .SHR(mode: "3200", width: 320, height: 200))
                }
            }
            // ProDOS type $C2 (ANI) - PaintWorks animation: the file starts with a complete
            // 32768-byte SHR screen (first frame), followed by the animation deltas
            if filename.count >= 7 && filename.suffix(7).hasPrefix("#c2") && data.count >= 32768 {
                return (AppleIIDecoder.decodeSHR(data: data, is3200Color: false), .SHR(mode: "Standard", width: 320, height: 200))
            }

            // ProDOS type $C1 (PIC) auxtype $8003 - DreamGrafix unpacked
            if filename.contains("#c18003") {
                return DreamGrafixDecoder.decodeDreamGrafixUnpacked(data: data)
            }

            // ProDOS type $CA (ICN): Finder icon files
            // (also as .icn files without type info, recognized by their header id $0001)
            if (filename.count >= 7 && filename.suffix(7).hasPrefix("#ca"))
                || (fileExtension == "icn" && size > 0x1A + 0x5E && data[4] == 0x01 && data[5] == 0x00) {
                return AppleIIgsIconDecoder.decode(data: data)
            }

            // ProDOS type $08 (FOT) packed with PackBytes: Apple's packed Hi-Res ($4000) and Double
            // Hi-Res ($4001); some files carry aux $0000 instead. Unpacked sizes tell them apart.
            let isRawScreenSize = (8184...8200).contains(data.count) || data.count == 16384
            if filename.count >= 7 && filename.suffix(7).hasPrefix("#08") && !isRawScreenSize,
               let packed = decodePackedFOT(data: data) {
                return packed
            }

            // The same files outside a ProDOS disk have no type tag: ".fot" says the type; untagged
            // .dat/.bin/extension-less files (what "Export Files" writes) are taken only if they are a
            // PackBytes stream that ends exactly at the end of the file and unpacks to a whole screen.
            let hasTypeTag = filename.range(of: "#[0-9a-f]{6}$", options: .regularExpression) != nil
            if !hasTypeTag && !isRawScreenSize && size > 2 {
                if fileExtension == "fot" {
                    if let packed = decodePackedFOT(data: data) { return packed }
                } else if ["dat", "bin", ""].contains(fileExtension),
                          let screenSize = PackedSHRDecoder.packBytesOutputSize(data: data), screenSize == 8192 || screenSize == 16384,
                          let packed = decodePackedFOT(data: data) {
                    return packed
                }
            }
            
            // Fallback for .pnt extension without type info
            if filename.hasSuffix(".pnt") {
                if let result = PackedSHRDecoder.detectAndDecodePNT(data: data) {
                    return result
                }
            }
        }

        // .3201 extension: Compressed 3200-Color Image
        // Layout: +$00/4: "APP\0", +$04/6400: palettes (200×16×2), +$1904/xx: PackBytes pixel data
        if let name = filename?.lowercased(), name.contains(".3201") {
            if let image = decode3201Format(data: data) {
                return (image, .SHR(mode: "3200 Packed", width: 320, height: 200))
            }
        }

        // APF by signature
        if let result = PackedSHRDecoder.tryDecodeAPF(data: data) {
            return result
        }

        // DreamGrafix by signature (DreamWorld footer)
        if DreamGrafixDecoder.isDreamGrafixFormat(data) {
            // Try packed first (more common), then unpacked
            let packedResult = DreamGrafixDecoder.decodeDreamGrafixPacked(data: data)
            if packedResult.image != nil {
                return packedResult
            }
            let unpackedResult = DreamGrafixDecoder.decodeDreamGrafixUnpacked(data: data)
            if unpackedResult.image != nil {
                return unpackedResult
            }
        }

        // IFF format (Amiga)
        if size >= 12 {
            if let headerString = String(data: data.subdata(in: 0..<4), encoding: .ascii), headerString == "FORM" {
                return AmigaIFFDecoder.decode(data: data)
            }
        }
        
        // Plus/4 HiRes: 10000-10001 bytes (raw, with slight D64 variation)
        if size == 10000 || size == 10001 {
            return Plus4Decoder.decode(data: data, filename: filename)
        }

        // C64 Koala formats: 10003-10010 bytes
        // Plus/4 Multicolor: 10002 (raw), 10003 (D64 padded), 10004 (with load addr)
        // Size 10002 could be either, but we already handled it above for Plus/4
        // Sizes 10003-10004 need heuristic to distinguish from Koala
        if size >= 10002 && size <= 10010 {
            // Heuristic: Check first two bytes to distinguish formats
            // C64 Koala: First 2 bytes are load address (e.g., 0x00 0x60 for $6000)
            // Plus/4 MC: First 2 bytes are background colors (0-127 each)
            let byte0 = data[0]
            let byte1 = data[1]

            // C64 Koala files typically load at $6000 (0x00 0x60), $5800 (0x00 0x58),
            // or $4000 (0x00 0x40). Check for these specific patterns.
            let looksLikeC64LoadAddr = (byte0 == 0x00 &&
                                        (byte1 == 0x60 || byte1 == 0x58 || byte1 == 0x40))

            // Plus/4 colors must both be 0-127 (valid TED palette indices)
            let looksLikePlus4Colors = (byte0 < 128 && byte1 < 128)

            // For sizes that overlap (10002-10004), prefer Plus/4 if colors valid and not C64 addr
            if size >= 10002 && size <= 10004 && looksLikePlus4Colors && !looksLikeC64LoadAddr {
                // Try Plus/4 first
                let plus4Result = Plus4Decoder.decode(data: data, filename: filename)
                if plus4Result.image != nil {
                    return plus4Result
                }
            }

            // Sizes 10005-10010 are definitely Koala
            if size >= 10005 {
                return C64Decoder.decodeKoala(data: data)
            }

            // Try Koala
            let koalaResult = C64Decoder.decodeKoala(data: data)
            if koalaResult.image != nil {
                return koalaResult
            }

            // If Koala failed and size is 10002-10004, try Plus/4 as fallback
            if size >= 10002 && size <= 10004 {
                let plus4Result = Plus4Decoder.decode(data: data, filename: filename)
                if plus4Result.image != nil {
                    return plus4Result
                }
            }

            // Return Koala result even if nil to preserve type info
            return koalaResult
        }

        // CoCo PMODE picture as a Disk BASIC LOADM file (BitPast 4.7.2+ writes these for $0E00).
        // Checked before the size table, whose VIC-20 range takes 3082 bytes.
        if size == 3082 || size == 6154, TRS80Decoder.loadmBlockLength(data) != nil {
            let result = TRS80Decoder.decode(data: data, filename: filename)
            if result.image != nil { return result }
        }

        switch size {
        case 10018:
            return C64Decoder.decodeArtStudio(data: data)
        case 9009:
            return C64Decoder.decodeHires(data: data)
        case 9002:
            return C64Decoder.decodeArtStudioHires(data: data)
        case 6912:
            return RetroDecoder.decodeZXSpectrum(data: data)
        case 3060...3500:
            // VIC-20 graphics (176×184, screen + color + charset)
            let vic20Result = VIC20Decoder.decode(data: data, filename: filename)
            if vic20Result.image != nil {
                return vic20Result
            }
        case 16384:
            return handleSize16384(data: data, fileExtension: fileExtension)
        case 16512:
            // Amstrad CPC screen with 128-byte AMSDOS header
            return RetroDecoder.decodeAmstradCPC(data: data)
        case 54272...54279:
            // MSX Screen 8 (256x212, 8bpp) - may have BSAVE header
            return MSXDecoder.decodeScreen8(data: data)
        case 30375 where data[0] == 0xFE:
            // MSX Screen 5 BSAVE of VRAM $0000-$769F: bitmap, then the palette at $7680
            return MSXDecoder.decodeScreen5(data: data)
        case 27136...27143:
            // MSX Screen 5 (256x212, 4bpp) - may have BSAVE header
            return MSXDecoder.decodeScreen5(data: data)
        case 14336...14343:
            // MSX Screen 2 (256x192) - may have BSAVE header
            return MSXDecoder.decodeScreen2(data: data)
        case 20480, 20736:
            // BBC Micro MODE 0/1/2 (20KB)
            return BBCMicroDecoder.decode(data: data, filename: filename)
        case 10240, 10496:
            // BBC Micro MODE 4/5 (10KB)
            return BBCMicroDecoder.decode(data: data, filename: filename)
        case 7680:
            // Atari 8-bit graphics (40 bytes × 192 lines)
            // GR.8 (320x192 2-color), GR.9 (80x192 16-shade), GR.15 (160x192 4-color)
            return Atari8bitDecoder.decode(data: data, filename: filename)
        case 1024:
            // TRS-80 Model I/III block graphics
            return TRS80Decoder.decodeBlockGraphics(data: data)
        case 6144:
            // CoCo PMODE 3/4 (128x192 4-color or 256x192 2-color)
            // Auto-detect mode based on content analysis
            return TRS80Decoder.decode(data: data, filename: filename)
        case 32000:
            // CoCo 3 320x200 16-color mode
            return TRS80Decoder.decodeCoCo3_320(data: data)
        case 32128:
            // Atari ST NEOchrome (128-byte header + 32000 bytes), whatever the extension
            let neoResult = AtariSTDecoder.decodeNEOchrome(data: data)
            if neoResult.image != nil {
                return neoResult
            }
        default:
            break
        }
        
        // MacPaint
        if fileExtension == "mac" || fileExtension == "pntg" {
            if size >= 512 {
                return RetroDecoder.decodeMacPaint(data: data)
            }
        }
        
        // Degas (Atari ST)
        if size >= 34 {
            let resolutionWord = ImageHelpers.readBigEndianUInt16(data: data, offset: 0)
            let isDegas = (resolutionWord <= 2) && (size == 32034 || size == 32066)
            if isDegas {
                return AtariSTDecoder.decodeDegas(data: data)
            }
        }
        
        // Apple II formats by size
        return decodeAppleIIBySize(data: data, size: size)
    }
    
    private static func handleSize16384(data: Data, fileExtension: String) -> (image: CGImage?, type: AppleIIImageType) {
        if fileExtension == "scr" {
            return RetroDecoder.decodeAmstradCPC(data: data)
        } else if fileExtension == "2mg" || fileExtension == "po" || fileExtension == "dsk" {
            return (AppleIIDecoder.decodeDHGR(data: data), .DHGR)
        }
        
        // Heuristics
        var cpcScore = 0
        var dhgrScore = 0
        
        for blockIdx in 0..<8 {
            let blockStart = blockIdx * 2048
            if blockStart + 100 < data.count {
                let blockData = data[blockStart..<(blockStart + 100)]
                if Set(blockData).count > 50 {
                    cpcScore += 1
                } else {
                    dhgrScore += 1
                }
            }
        }
        
        let firstKB = data.prefix(1024)
        if firstKB.filter({ $0 == 0 }).count > 512 {
            dhgrScore += 3
        }
        
        if cpcScore > dhgrScore + 2 {
            return RetroDecoder.decodeAmstradCPC(data: data)
        } else {
            return (AppleIIDecoder.decodeDHGR(data: data), .DHGR)
        }
    }
    
    /// Apple's PackBytes-packed Hi-Res or Double Hi-Res screen (ProDOS type $08), told apart by the unpacked size
    private static func decodePackedFOT(data: Data) -> (image: CGImage?, type: AppleIIImageType)? {
        let unpacked = PackedSHRDecoder.unpackBytes(data: data, maxOutputSize: 16384 + 64)
        if (8184...8200).contains(unpacked.count) {
            var screen = unpacked.prefix(8192)
            if screen.count < 8192 { screen.append(contentsOf: repeatElement(UInt8(0), count: 8192 - screen.count)) }
            if let image = AppleIIDecoder.decodeHGR(data: Data(screen)) { return (image, .HGR) }
        } else if unpacked.count == 16384, let image = AppleIIDecoder.decodeDHGR(data: unpacked) {
            return (image, .DHGR)
        }
        return nil
    }

    private static func decodeAppleIIBySize(data: Data, size: Int) -> (image: CGImage?, type: AppleIIImageType) {
        switch size {
        case 32767...32768:
            // Standard SHR: 32KB file (some files are 1 byte short)
            return (AppleIIDecoder.decodeSHR(data: data, is3200Color: false), .SHR(mode: "Standard", width: 320, height: 200))
        case 38400:
            // 3200 color SHR ("Brooks"): 32000 pixels + 200 palettes, exactly 38400 bytes
            return (AppleIIDecoder.decodeSHR(data: data, is3200Color: true), .SHR(mode: "3200", width: 320, height: 200))
        case 8184...8200:
            return (AppleIIDecoder.decodeHGR(data: data), .HGR)
        case 16384:
            return (AppleIIDecoder.decodeDHGR(data: data), .DHGR)
        default:
            // Check for Paintworks signature before trying MacPaint
            // Paintworks files have a palette at offset 0 and patterns at offset 0x22
            if size >= 546 && PackedSHRDecoder.isLikelyPaintworks(data) {
                return PackedSHRDecoder.decodePNT0000(data: data)
            }

            // CoCo 3 graphics (320x150 to 320x200, 16 colors): 160 bytes per line, 150-200 lines,
            // optionally with a 16-byte palette
            if TRS80Decoder.isCoCo3Size(size) {
                let result = TRS80Decoder.decodeCoCo3_320(data: data)
                if result.image != nil {
                    return result
                }
            }

            // Last resort: MacPaint
            // Without a .mac/.pntg extension, require the MacPaint version marker (0, 2 or 3)
            if size >= 20000 && size <= 100000 && ImageHelpers.readBigEndianUInt32(data: data, offset: 0) <= 3 {
                let result = RetroDecoder.decodeMacPaint(data: data)
                if result.image != nil {
                    return result
                }
            }
            return (nil, .Unknown)
        }
    }
    
    // MARK: - .3201 Format Decoder (Compressed 3200-Color)
    // Layout: +$00/4: High-ASCII "APP" + $00, +$04/6400: palettes (200×16×2), +$1904/xx: PackBytes pixels

    private static func decode3201Format(data: Data) -> CGImage? {
        // Check minimum size: 4 (header) + 6400 (palettes) + some compressed data
        guard data.count > 6404 else { return nil }

        // Verify "APP\0" header (high-ASCII: 0xC1, 0xD0, 0xD0, 0x00)
        let hasAppHeader = (data[0] == 0xC1 && data[1] == 0xD0 && data[2] == 0xD0 && data[3] == 0x00)
        if !hasAppHeader {
            // Some files may not have the header, try anyway
        }

        let paletteOffset = hasAppHeader ? 4 : 0
        let pixelDataOffset = paletteOffset + 6400

        guard data.count > pixelDataOffset else { return nil }

        // Parse 200 palettes (one per scanline, 16 colors each, 2 bytes per color)
        // Note: Colors are stored in reverse order (color 0 in file = color 15 in use)
        var palettes: [[(r: UInt8, g: UInt8, b: UInt8)]] = []
        for line in 0..<200 {
            var linePalette = [(r: UInt8, g: UInt8, b: UInt8)](repeating: (0, 0, 0), count: 16)
            for color in 0..<16 {
                let offset = paletteOffset + (line * 32) + (color * 2)
                guard offset + 1 < data.count else { break }
                let low = data[offset]
                let high = data[offset + 1]
                // SHR palette format: low byte = GB, high byte = 0R
                let r = UInt8((high & 0x0F) * 17)
                let g = UInt8(((low >> 4) & 0x0F) * 17)
                let b = UInt8((low & 0x0F) * 17)
                // Store in reverse order: file color 0 -> slot 15, file color 1 -> slot 14, etc.
                linePalette[15 - color] = (r: r, g: g, b: b)
            }
            palettes.append(linePalette)
        }

        // Decompress pixel data
        let compressedData = data.subdata(in: pixelDataOffset..<data.count)
        let pixelData = PackedSHRDecoder.unpackBytes(data: compressedData, maxOutputSize: 32000)

        guard pixelData.count >= 32000 else { return nil }

        // Render 320x200 image
        let width = 320
        let height = 200
        let bytesPerLine = 160

        var rgbaBuffer = [UInt8](repeating: 0, count: width * height * 4)

        for y in 0..<height {
            let palette = palettes[y]
            for xByte in 0..<bytesPerLine {
                let dataIndex = y * bytesPerLine + xByte
                guard dataIndex < pixelData.count else { continue }
                let byte = pixelData[dataIndex]

                let x = xByte * 2

                // First pixel (high nibble)
                let colorIdx1 = Int((byte >> 4) & 0x0F)
                if colorIdx1 < palette.count {
                    let color1 = palette[colorIdx1]
                    let bufIdx1 = (y * width + x) * 4
                    rgbaBuffer[bufIdx1] = color1.r
                    rgbaBuffer[bufIdx1 + 1] = color1.g
                    rgbaBuffer[bufIdx1 + 2] = color1.b
                    rgbaBuffer[bufIdx1 + 3] = 255
                }

                // Second pixel (low nibble)
                let colorIdx2 = Int(byte & 0x0F)
                if colorIdx2 < palette.count {
                    let color2 = palette[colorIdx2]
                    let bufIdx2 = (y * width + x + 1) * 4
                    rgbaBuffer[bufIdx2] = color2.r
                    rgbaBuffer[bufIdx2 + 1] = color2.g
                    rgbaBuffer[bufIdx2 + 2] = color2.b
                    rgbaBuffer[bufIdx2 + 3] = 255
                }
            }
        }

        return ImageHelpers.createCGImage(from: rgbaBuffer, width: width, height: height)
    }

    // MARK: - Image Scaling

    static func upscaleCGImage(_ image: CGImage, factor: Int) -> CGImage? {
        guard factor > 1 else { return image }
        let newWidth = image.width * factor
        let newHeight = image.height * factor
        return scaleCGImage(image, to: CGSize(width: newWidth, height: newHeight))
    }
    
    static func scaleCGImage(_ image: CGImage, to newSize: CGSize) -> CGImage? {
        guard let ctx = ImageHelpers.makeBitmapContext(matching: image, width: Int(newSize.width), height: Int(newSize.height)) else { return nil }

        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(origin: .zero, size: newSize))
        return ctx.makeImage()
    }
}
