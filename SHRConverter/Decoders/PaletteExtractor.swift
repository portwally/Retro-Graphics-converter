import Foundation
import AppKit

// MARK: - Palette Extractor

/// Extracts palette information from raw image data for display in the UI
struct PaletteExtractor {

    // MARK: - Main Extraction Function

    static func extractPalette(from data: Data, type: AppleIIImageType, filename: String = "") -> PaletteInfo? {
        switch type {
        case .SHR(let mode, _, _):
            if mode == AppleIIgsIconDecoder.modeName {
                // Finder icons: one fixed 16-color palette (the 640-mode colors)
                return PaletteInfo(singlePalette: AppleIIgsIconDecoder.palette.map { PaletteColor(from: $0) },
                                   platformName: "Apple IIgs")
            } else if mode.contains("APF") {
                // Apple Preferred Format keeps its colors in its own blocks, whatever the file size
                return extractAPFPalette(from: data, is3200: mode.contains("3200"))
            } else if mode.contains("DreamGrafix") {
                return extractDreamGrafixPalette(from: data, mode: mode)
            } else if mode.contains("3200") {
                // Check for 3201 compressed format first
                if let palette = extract3201Palette(from: data) {
                    return palette
                }
                // Try standard 3200-color extraction
                if let palette = extract3200ColorPalette(from: data) {
                    return palette
                }
                // Fall back to APF 3200 extraction
                if let palette = extractAPFPalette(from: data, is3200: true) {
                    return palette
                }
                // Try DreamGrafix extraction
                if let palette = extractDreamGrafixPalette(from: data, mode: mode) {
                    return palette
                }
                return nil
            } else if mode.contains("DreamGrafix") {
                return extractDreamGrafixPalette(from: data, mode: mode)
            } else if mode.contains("Paintworks") {
                // Paintworks format - palette at offset 0x00-0x1F
                return extractPaintworksPalette(from: data)
            } else if mode.contains("Packed") || mode.contains("816") {
                // Packed SHR (including 816/Paint) - decompress first, then extract palette
                return extractPackedSHRPalette(from: data)
            } else {
                // Standard SHR - try standard extraction first
                if let palette = extractStandardSHRPalette(from: data) {
                    return palette
                }
                // Fall back to APF extraction for packed formats
                return extractAPFPalette(from: data, is3200: false)
            }

        case .HGR:
            return createHGRPalette()

        case .DHGR:
            return createDHGRPalette()

        case .C64:
            return createC64Palette()

        case .Plus4(let mode, _):
            return createPlus4Palette(mode: mode, data: data)

        case .VIC20(_, _):
            return createVIC20Palette()

        case .IFF(_, _, _):
            return extractIFFPalette(from: data)

        case .DEGAS(let resolution, _):
            return extractDegasPalette(from: data, resolution: resolution)

        case .NEOchrome:
            return extractNEOchromePalette(from: data)

        case .AtariSTPicture:
            let ext = ImageHelpers.fileExtension(of: filename)
            guard let colors = AtariSTDecoder.extraFormatPalette(data: data, fileExtension: ext) else { return nil }
            return PaletteInfo(singlePalette: colors.map { PaletteColor(r: $0.r, g: $0.g, b: $0.b) }, platformName: "Atari ST")

        case .ZXSpectrum:
            return createZXSpectrumPalette()

        case .AmstradCPC(let mode, _):
            // Prefer the inks the decoder actually used for this file (embedded or firmware defaults)
            if let inks = RetroDecoder.amstradCPCColors(data: data), !inks.isEmpty {
                return PaletteInfo(singlePalette: inks.map { PaletteColor(r: $0.r, g: $0.g, b: $0.b) }, platformName: "Amstrad CPC")
            }
            return createAmstradCPCPalette(mode: mode)

        case .PCX(_, _, let bpp):
            return extractPCXPalette(from: data, bitsPerPixel: bpp)

        case .BMP(_, _, let bpp):
            return extractBMPPalette(from: data, bitsPerPixel: bpp)

        case .MacPaint:
            return createMacPaintPalette()

        case .MSX(let mode, _):
            return createMSXPalette(mode: mode, data: data)

        case .BBCMicro(let mode, _):
            return createBBCMicroPalette(mode: mode, data: data)

        case .TRS80(let model, let resolution):
            return createTRS80Palette(model: model, resolution: resolution, data: data)

        case .Atari8bit(let mode, _):
            return createAtari8bitPalette(mode: mode, data: data)

        case .ModernImage:
            return nil  // Modern images don't have indexed palettes

        case .Unknown:
            return nil
        }
    }

    // MARK: - Apple IIgs SHR Palettes

    /// Extract standard SHR palette (16 palettes, each with 16 colors)
    private static func extractStandardSHRPalette(from data: Data) -> PaletteInfo? {
        let paletteOffset = 32256
        let scbOffset = 32000

        guard data.count >= paletteOffset + 512 else { return nil }

        var palettes: [[PaletteColor]] = []

        // Read 16 palettes
        for i in 0..<16 {
            let pOffset = paletteOffset + (i * 32)
            if pOffset + 32 <= data.count {
                let palette = readAppleIIgsPalette(from: data, offset: pOffset, reverseOrder: false)
                palettes.append(palette)
            }
        }

        // Read SCB mapping (which palette each scanline uses)
        var scbMapping: [Int] = []
        for y in 0..<200 {
            if scbOffset + y < data.count {
                let scb = data[scbOffset + y]
                scbMapping.append(Int(scb & 0x0F))
            } else {
                scbMapping.append(0)
            }
        }

        return PaletteInfo(
            type: .multiPalette,
            palettes: palettes,
            colorsPerPalette: 16,
            platformName: "Apple IIgs",
            scbMapping: scbMapping
        )
    }

    /// Extract palette from packed SHR format (PNT $0001)
    /// Decompresses the data first, then extracts palette from decompressed data
    private static func extractPackedSHRPalette(from data: Data) -> PaletteInfo? {
        // Decompress the packed data
        let decompressedData = PackedSHRDecoder.unpackBytes(data: data, maxOutputSize: 65536)

        // Need at least standard SHR size with palette
        guard decompressedData.count >= 32768 else {
            // Try with less data - some packed files may have partial palette
            if decompressedData.count >= 32512 {
                // Has at least some palette data
                return extractStandardSHRPalette(from: decompressedData)
            }
            return nil
        }

        // Extract palette from decompressed data
        if let palette = extractStandardSHRPalette(from: decompressedData) {
            // Update platform name to indicate packed source
            return PaletteInfo(
                type: palette.type,
                palettes: palette.palettes,
                colorsPerPalette: palette.colorsPerPalette,
                platformName: "Apple IIgs Packed",
                scbMapping: palette.scbMapping
            )
        }

        return nil
    }

    /// Extract palette from Paintworks format (PNT $0000)
    /// Paintworks stores a single 16-color palette at offset 0x00-0x1F
    private static func extractPaintworksPalette(from data: Data) -> PaletteInfo? {
        // Paintworks needs at least 32 bytes for palette
        guard data.count >= 32 else { return nil }

        // Read Super Hi-Res Palette (offset +$00 to +$1F)
        // Format: 2 bytes per color, 16 colors
        // Low byte: GB (green in high nibble, blue in low nibble)
        // High byte: 0R (red in low nibble)
        var colors: [PaletteColor] = []
        for i in 0..<16 {
            let low = data[i * 2]
            let high = data[i * 2 + 1]
            let red = UInt8((high & 0x0F) * 17)
            let green = UInt8(((low >> 4) & 0x0F) * 17)
            let blue = UInt8((low & 0x0F) * 17)
            colors.append(PaletteColor(r: red, g: green, b: blue))
        }

        return PaletteInfo(
            singlePalette: colors,
            platformName: "Apple IIgs Paintworks"
        )
    }

    /// Extract 3200-color mode palette (200 palettes, one per scanline)
    private static func extract3200ColorPalette(from data: Data) -> PaletteInfo? {
        let brooksPaletteOffset = 32000

        guard data.count >= brooksPaletteOffset + (200 * 32) else { return nil }

        var palettes: [[PaletteColor]] = []

        // Read 200 palettes (one per scanline)
        for y in 0..<200 {
            let pOffset = brooksPaletteOffset + (y * 32)
            if pOffset + 32 <= data.count {
                let palette = readAppleIIgsPalette(from: data, offset: pOffset, reverseOrder: true)
                palettes.append(palette)
            }
        }

        return PaletteInfo(
            type: .perScanline,
            palettes: palettes,
            colorsPerPalette: 16,
            platformName: "Apple IIgs 3200"
        )
    }

    /// Extract 3201 format palette (compressed 3200-color)
    /// Layout: +$00/4: "APP\0" (high-ASCII), +$04/6400: palettes (200×16×2), +$1904/xx: PackBytes pixels
    private static func extract3201Palette(from data: Data) -> PaletteInfo? {
        // Check minimum size: 4 (header) + 6400 (palettes)
        guard data.count > 6404 else { return nil }

        // Verify "APP\0" header (high-ASCII: 0xC1, 0xD0, 0xD0, 0x00)
        let hasAppHeader = (data[0] == 0xC1 && data[1] == 0xD0 && data[2] == 0xD0 && data[3] == 0x00)
        guard hasAppHeader else { return nil }

        let paletteOffset = 4

        // Parse 200 palettes (one per scanline, 16 colors each, 2 bytes per color)
        // Note: Colors are stored in reverse order (color 0 in file = color 15 in use)
        var palettes: [[PaletteColor]] = []
        for line in 0..<200 {
            var linePalette = [PaletteColor](repeating: PaletteColor(r: 0, g: 0, b: 0), count: 16)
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
                linePalette[15 - color] = PaletteColor(r: r, g: g, b: b)
            }
            palettes.append(linePalette)
        }

        return PaletteInfo(
            type: .perScanline,
            palettes: palettes,
            colorsPerPalette: 16,
            platformName: "Apple IIgs 3201"
        )
    }

    /// Extract DreamGrafix palette
    private static func extractDreamGrafixPalette(from data: Data, mode: String) -> PaletteInfo? {
        // DreamGrafix footer at end of file (17 bytes)
        guard data.count >= 17 else { return nil }

        let footerOffset = data.count - 17

        // Verify "DreamWorld" signature
        guard data[footerOffset + 6] == 10 else { return nil }  // String length = 10
        let signatureData = data.subdata(in: (footerOffset + 7)..<(footerOffset + 17))
        guard String(data: signatureData, encoding: .ascii) == "DreamWorld" else { return nil }

        // Get color mode from footer
        let colorMode = UInt16(data[footerOffset]) | (UInt16(data[footerOffset + 1]) << 8)
        let is3200Color = colorMode == 1

        // Try to decompress LZW data to get palettes
        let compressedData = data.subdata(in: 0..<(data.count - 17))
        guard let decompressedData = LZWDecompressor.decompressDreamGrafixLZW(data: compressedData) else {
            // If decompression fails, try as unpacked data
            return extractDreamGrafixPaletteFromUnpacked(data: compressedData, is3200Color: is3200Color)
        }

        return extractDreamGrafixPaletteFromUnpacked(data: decompressedData, is3200Color: is3200Color)
    }

    /// Extract palette from decompressed/unpacked DreamGrafix data
    private static func extractDreamGrafixPaletteFromUnpacked(data: Data, is3200Color: Bool) -> PaletteInfo? {
        if is3200Color {
            // 3200-color: 32000 pixels + 6400 bytes palette (200 lines × 16 colors × 2 bytes)
            let paletteOffset = 32000
            guard data.count >= paletteOffset + 6400 else { return nil }

            var palettes: [[PaletteColor]] = []
            for line in 0..<200 {
                var colors: [PaletteColor] = []
                for colorIdx in 0..<16 {
                    let offset = paletteOffset + (line * 32) + (colorIdx * 2)
                    guard offset + 1 < data.count else {
                        colors.append(PaletteColor(r: 0, g: 0, b: 0))
                        continue
                    }
                    let low = data[offset]
                    let high = data[offset + 1]
                    let r = UInt8((high & 0x0F) * 17)
                    let g = UInt8(((low >> 4) & 0x0F) * 17)
                    let b = UInt8((low & 0x0F) * 17)
                    colors.append(PaletteColor(r: r, g: g, b: b))
                }
                palettes.append(colors)
            }

            return PaletteInfo(
                type: .perScanline,
                palettes: palettes,
                colorsPerPalette: 16,
                platformName: "DreamGrafix 3200"
            )
        } else {
            // 256-color: 32000 pixels + 256 SCB + 512 bytes palette (16 palettes × 16 colors × 2 bytes)
            let scbOffset = 32000
            let paletteOffset = scbOffset + 256
            guard data.count >= paletteOffset + 512 else { return nil }

            var palettes: [[PaletteColor]] = []
            for paletteIdx in 0..<16 {
                var colors: [PaletteColor] = []
                for colorIdx in 0..<16 {
                    let offset = paletteOffset + (paletteIdx * 32) + (colorIdx * 2)
                    guard offset + 1 < data.count else {
                        colors.append(PaletteColor(r: 0, g: 0, b: 0))
                        continue
                    }
                    let low = data[offset]
                    let high = data[offset + 1]
                    let r = UInt8((high & 0x0F) * 17)
                    let g = UInt8(((low >> 4) & 0x0F) * 17)
                    let b = UInt8((low & 0x0F) * 17)
                    colors.append(PaletteColor(r: r, g: g, b: b))
                }
                palettes.append(colors)
            }

            // Read SCB mapping
            var scbMapping: [Int] = []
            for y in 0..<200 {
                if scbOffset + y < data.count {
                    let scb = data[scbOffset + y]
                    scbMapping.append(Int(scb & 0x0F))
                } else {
                    scbMapping.append(0)
                }
            }

            return PaletteInfo(
                type: .multiPalette,
                palettes: palettes,
                colorsPerPalette: 16,
                platformName: "DreamGrafix",
                scbMapping: scbMapping
            )
        }
    }

    /// Extract palette from Apple Preferred Format (APF) data
    private static func extractAPFPalette(from data: Data, is3200: Bool) -> PaletteInfo? {
        // 3200-color files: the per-scan-line palettes are in MULTIPAL, which usually comes after MAIN
        if is3200, let multipal = extractAPFBlockPalette(from: data, wantedBlock: "MULTIPAL") {
            return multipal
        }
        return extractAPFBlockPalette(from: data, wantedBlock: "MAIN")
    }

    private static func extractAPFBlockPalette(from data: Data, wantedBlock: String) -> PaletteInfo? {
        // Parse APF blocks to find the requested block
        var pos = 0

        while pos + 5 <= data.count {
            let blockLength = Int(data[pos]) |
                            (Int(data[pos + 1]) << 8) |
                            (Int(data[pos + 2]) << 16) |
                            (Int(data[pos + 3]) << 24)

            guard blockLength >= 5 && pos + blockLength <= data.count else { break }

            let nameLength = Int(data[pos + 4])
            guard nameLength > 0 && nameLength <= 20 && pos + 5 + nameLength <= data.count else { break }

            let nameData = data[(pos + 5)..<(pos + 5 + nameLength)]
            guard let blockName = String(data: nameData, encoding: .ascii) else { break }

            let dataOffset = pos + 5 + nameLength
            let dataLength = blockLength - 5 - nameLength

            if blockName == "MAIN" && wantedBlock == "MAIN" && dataLength > 6 {
                // Parse MAIN block to extract color tables
                let blockData = data.subdata(in: dataOffset..<(dataOffset + dataLength))
                return parseAPFMainBlockPalette(from: blockData, is3200: false)
            }

            if blockName == "MULTIPAL" && wantedBlock == "MULTIPAL" && dataLength > 2 {
                // Parse MULTIPAL block for 3200-color mode
                let blockData = data.subdata(in: dataOffset..<(dataOffset + dataLength))
                return parseMultipalBlock(from: blockData)
            }

            pos += blockLength
        }

        return nil
    }

    /// Parse palette from APF MAIN block
    private static func parseAPFMainBlockPalette(from data: Data, is3200: Bool) -> PaletteInfo? {
        var pos = 0

        guard pos + 6 <= data.count else { return nil }

        // Skip masterMode and pixelsPerScanLine
        pos += 4
        let numColorTables = Int(data[pos]) | (Int(data[pos + 1]) << 8)
        pos += 2

        guard numColorTables > 0 && numColorTables <= 16 else { return nil }

        // Read color tables (each is 32 bytes = 16 colors x 2 bytes)
        var palettes: [[PaletteColor]] = []
        for _ in 0..<numColorTables {
            guard pos + 32 <= data.count else { break }
            let palette = readAPFColorTable(from: data, at: pos)
            palettes.append(palette)
            pos += 32
        }

        guard !palettes.isEmpty else { return nil }

        // Read numScanLines to create SCB mapping
        guard pos + 2 <= data.count else {
            return PaletteInfo(
                type: .multiPalette,
                palettes: palettes,
                colorsPerPalette: 16,
                platformName: "Apple IIgs APF"
            )
        }

        let numScanLines = Int(data[pos]) | (Int(data[pos + 1]) << 8)
        pos += 2

        // Read scan line directory to get SCB mapping
        var scbMapping: [Int] = []
        for _ in 0..<numScanLines {
            guard pos + 4 <= data.count else { break }
            // Skip packedBytes (2 bytes), read mode (2 bytes)
            pos += 2
            let mode = UInt16(data[pos]) | (UInt16(data[pos + 1]) << 8)
            let paletteIndex = Int(mode & 0x0F)
            scbMapping.append(min(paletteIndex, palettes.count - 1))
            pos += 2
        }

        return PaletteInfo(
            type: .multiPalette,
            palettes: palettes,
            colorsPerPalette: 16,
            platformName: "Apple IIgs APF",
            scbMapping: scbMapping.isEmpty ? nil : scbMapping
        )
    }

    /// Parse MULTIPAL block for 3200-color mode
    private static func parseMultipalBlock(from data: Data) -> PaletteInfo? {
        // MULTIPAL has one palette per scan line (200 on a standard screen, more on larger APF pictures), 32 bytes each
        // Block layout: 2-byte palette count, then 32 bytes per palette (same as PackedSHRDecoder)
        guard data.count >= 2 else { return nil }
        let numScanLines = Int(data[0]) | (Int(data[1]) << 8)
        guard numScanLines > 0 && numScanLines <= PackedSHRDecoder.maxAPFScanLines else { return nil }
        var palettes: [[PaletteColor]] = []

        for y in 0..<numScanLines {
            let offset = 2 + y * 32
            guard offset + 32 <= data.count else { break }
            let palette = readAPFColorTable(from: data, at: offset)
            palettes.append(palette)
        }

        guard palettes.count == numScanLines else { return nil }

        return PaletteInfo(
            type: .perScanline,
            palettes: palettes,
            colorsPerPalette: 16,
            platformName: "Apple IIgs APF 3200"
        )
    }

    /// Read color table from APF format (same as IIgs palette format)
    private static func readAPFColorTable(from data: Data, at offset: Int) -> [PaletteColor] {
        var colors: [PaletteColor] = []

        for i in 0..<16 {
            guard offset + (i * 2) + 1 < data.count else {
                colors.append(PaletteColor(r: 0, g: 0, b: 0))
                continue
            }

            let byte1 = data[offset + (i * 2)]
            let byte2 = data[offset + (i * 2) + 1]

            // IIgs format: byte1 = 0G0B, byte2 = 000R (4-bit values)
            let red4   = (byte2 & 0x0F)
            let green4 = (byte1 & 0xF0) >> 4
            let blue4  = (byte1 & 0x0F)

            colors.append(PaletteColor(
                r: red4 * 17,
                g: green4 * 17,
                b: blue4 * 17
            ))
        }
        return colors
    }

    /// Read Apple IIgs palette (16 colors, 2 bytes each in $0RGB format)
    private static func readAppleIIgsPalette(from data: Data, offset: Int, reverseOrder: Bool) -> [PaletteColor] {
        var colors = [PaletteColor](repeating: PaletteColor(r: 0, g: 0, b: 0), count: 16)

        for i in 0..<16 {
            let colorIdx = reverseOrder ? (15 - i) : i
            guard offset + (i * 2) + 1 < data.count else { continue }

            let byte1 = data[offset + (i * 2)]
            let byte2 = data[offset + (i * 2) + 1]

            let red4   = (byte2 & 0x0F)
            let green4 = (byte1 & 0xF0) >> 4
            let blue4  = (byte1 & 0x0F)

            colors[colorIdx] = PaletteColor(
                r: red4 * 17,
                g: green4 * 17,
                b: blue4 * 17
            )
        }
        return colors
    }

    // MARK: - Apple II Fixed Palettes

    /// Create HGR palette (6 colors)
    private static func createHGRPalette() -> PaletteInfo {
        let colors: [PaletteColor] = [
            PaletteColor(r: 0, g: 0, b: 0),       // Black
            PaletteColor(r: 255, g: 255, b: 255), // White
            PaletteColor(r: 32, g: 192, b: 32),   // Green
            PaletteColor(r: 160, g: 32, b: 240),  // Purple
            PaletteColor(r: 255, g: 100, b: 0),   // Orange
            PaletteColor(r: 60, g: 60, b: 255)    // Blue
        ]
        return PaletteInfo(singlePalette: colors, platformName: "Apple II HGR")
    }

    /// Create DHGR palette (16 colors)
    private static func createDHGRPalette() -> PaletteInfo {
        let colors: [PaletteColor] = [
            PaletteColor(r: 0, g: 0, b: 0),           // 0: Black
            PaletteColor(r: 134, g: 18, b: 192),      // 1: Magenta
            PaletteColor(r: 0, g: 101, b: 43),        // 2: Dark Green
            PaletteColor(r: 48, g: 48, b: 255),       // 3: Blue
            PaletteColor(r: 165, g: 95, b: 0),        // 4: Brown
            PaletteColor(r: 172, g: 172, b: 172),     // 5: Light Gray
            PaletteColor(r: 0, g: 226, b: 0),         // 6: Light Green
            PaletteColor(r: 0, g: 255, b: 146),       // 7: Aqua
            PaletteColor(r: 224, g: 0, b: 39),        // 8: Red
            PaletteColor(r: 223, g: 17, b: 212),      // 9: Pink
            PaletteColor(r: 81, g: 81, b: 81),        // 10: Dark Gray
            PaletteColor(r: 78, g: 158, b: 255),      // 11: Light Blue
            PaletteColor(r: 255, g: 39, b: 0),        // 12: Orange
            PaletteColor(r: 255, g: 150, b: 153),     // 13: Light Pink
            PaletteColor(r: 255, g: 253, b: 0),       // 14: Yellow
            PaletteColor(r: 255, g: 255, b: 255)      // 15: White
        ]
        return PaletteInfo(singlePalette: colors, platformName: "Apple II DHGR")
    }

    // MARK: - Commodore 64 Palette

    private static func createC64Palette() -> PaletteInfo {
        let colors: [PaletteColor] = [
            PaletteColor(r: 0x00, g: 0x00, b: 0x00),  // 0: Black
            PaletteColor(r: 0xFF, g: 0xFF, b: 0xFF),  // 1: White
            PaletteColor(r: 0x68, g: 0x37, b: 0x2B),  // 2: Red
            PaletteColor(r: 0x70, g: 0xA4, b: 0xB2),  // 3: Cyan
            PaletteColor(r: 0x6F, g: 0x3D, b: 0x86),  // 4: Purple
            PaletteColor(r: 0x58, g: 0x8D, b: 0x43),  // 5: Green
            PaletteColor(r: 0x35, g: 0x28, b: 0x79),  // 6: Blue
            PaletteColor(r: 0xB8, g: 0xC7, b: 0x6F),  // 7: Yellow
            PaletteColor(r: 0x6F, g: 0x4F, b: 0x25),  // 8: Orange
            PaletteColor(r: 0x43, g: 0x39, b: 0x00),  // 9: Brown
            PaletteColor(r: 0x9A, g: 0x67, b: 0x59),  // 10: Light Red
            PaletteColor(r: 0x44, g: 0x44, b: 0x44),  // 11: Dark Grey
            PaletteColor(r: 0x6C, g: 0x6C, b: 0x6C),  // 12: Grey
            PaletteColor(r: 0x9A, g: 0xD2, b: 0x84),  // 13: Light Green
            PaletteColor(r: 0x6C, g: 0x5E, b: 0xB5),  // 14: Light Blue
            PaletteColor(r: 0x95, g: 0x95, b: 0x95)   // 15: Light Grey
        ]
        return PaletteInfo(singlePalette: colors, platformName: "Commodore 64")
    }

    // MARK: - Commodore Plus/4 Palette

    private static func createPlus4Palette(mode: String, data: Data) -> PaletteInfo {
        // Plus/4 has 128 colors (16 hues × 8 luminance levels)
        // For display, we show a representative subset or the colors used in the image
        var usedColors: Set<Int> = []

        // Botticelli / Multi Botticelli files have their own layout
        if Plus4Decoder.isBotticelli(data) {
            usedColors = Plus4Decoder.botticelliColours(data)
        }

        // Try to extract colors actually used in the image
        let isMulticolor = mode == "Multicolor"
        var offset = 0
        if data.count == 10002 || data.count == 10004 {
            offset = isMulticolor ? 0 : (data.count == 10002 ? 2 : 0)
        }
        if data.count == 10004 {
            offset = 2
        }

        if isMulticolor && data.count >= 2 + offset {
            // Get global background colors
            let bg1 = Int(data[offset])
            let bg2 = Int(data[offset + 1])
            usedColors.insert(bg1 % 128)
            usedColors.insert(bg2 % 128)
        }

        let nibbleOffset = isMulticolor ? offset + 2 : offset
        let screenOffset = nibbleOffset + 1000

        // Extract colors from nibble/screen RAM
        if !Plus4Decoder.isBotticelli(data) && data.count >= screenOffset + 1000 {
            for i in 0..<1000 {
                let nibbleByte = data[nibbleOffset + i]
                let screenByte = data[screenOffset + i]

                if isMulticolor {
                    let c1Luma = Int(nibbleByte & 0x0F)
                    let c2Luma = Int((nibbleByte >> 4) & 0x0F)
                    let c1Hue = Int((screenByte >> 4) & 0x0F)
                    let c2Hue = Int(screenByte & 0x0F)
                    usedColors.insert((c1Luma * 16 + c1Hue) % 128)
                    usedColors.insert((c2Luma * 16 + c2Hue) % 128)
                } else {
                    let fgLuma = Int(nibbleByte & 0x0F)
                    let bgLuma = Int((nibbleByte >> 4) & 0x0F)
                    let fgHue = Int((screenByte >> 4) & 0x0F)
                    let bgHue = Int(screenByte & 0x0F)
                    usedColors.insert((fgLuma * 16 + fgHue) % 128)
                    usedColors.insert((bgLuma * 16 + bgHue) % 128)
                }
            }
        }

        // Create palette from used colors
        var colors: [PaletteColor] = []
        let sortedColors = usedColors.sorted()

        for colorIndex in sortedColors {
            let rgb = Plus4Decoder.plus4Palette[colorIndex]
            colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
        }

        // If no colors found or too few, show luminance 4 row (medium brightness)
        if colors.count < 4 {
            colors = []
            for hue in 0..<16 {
                let rgb = Plus4Decoder.plus4Palette[4 * 16 + hue]  // Luminance 4
                colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
            }
        }

        return PaletteInfo(singlePalette: colors, platformName: "Commodore Plus/4")
    }

    // MARK: - Amiga IFF Palette

    private static func extractIFFPalette(from data: Data) -> PaletteInfo? {
        // Parse IFF chunks to find CMAP and detect HAM/EHB mode
        var offset = 12  // Skip FORM header
        var colors: [PaletteColor] = []
        var isHAM = false
        var isEHB = false
        var numPlanes = 0

        while offset + 8 < data.count {
            let chunkType = String(data: data[offset..<offset+4], encoding: .ascii) ?? ""
            let chunkSize = Int(ImageHelpers.readBigEndianUInt32(data: data, offset: offset + 4))

            switch chunkType {
            case "BMHD":
                // Get number of bitplanes
                if chunkSize >= 9 && offset + 8 + 8 < data.count {
                    numPlanes = Int(data[offset + 8 + 8])
                }

            case "CAMG":
                // Amiga viewport mode flags
                if chunkSize >= 4 {
                    let camgFlags = ImageHelpers.readBigEndianUInt32(data: data, offset: offset + 8)
                    isHAM = (camgFlags & 0x0800) != 0
                    isEHB = (camgFlags & 0x0080) != 0
                }

            case "CMAP":
                let numColors = chunkSize / 3
                for i in 0..<numColors {
                    let colorOffset = offset + 8 + (i * 3)
                    if colorOffset + 2 < data.count {
                        colors.append(PaletteColor(
                            r: data[colorOffset],
                            g: data[colorOffset + 1],
                            b: data[colorOffset + 2]
                        ))
                    }
                }

            default:
                break
            }

            offset += 8 + chunkSize
            if chunkSize % 2 != 0 { offset += 1 }  // Padding
        }

        guard !colors.isEmpty else { return nil }

        // For HAM mode, extract actual colors from the decoded image
        if isHAM {
            let hamType = numPlanes == 8 ? "HAM8" : "HAM6"
            let maxColors = numPlanes == 8 ? "262144" : "4096"
            let platformName = "Amiga \(hamType) (\(maxColors) colors)"

            // Decode the image to extract actual colors
            let (cgImage, _) = AmigaIFFDecoder.decode(data: data)
            if let image = cgImage {
                let extractedColors = extractColorsFromImage(image, maxColors: 256)
                if !extractedColors.isEmpty {
                    return PaletteInfo(
                        fixedPalette: extractedColors,
                        platformName: platformName
                    )
                }
            }

            // Fallback to base palette if extraction fails
            return PaletteInfo(
                fixedPalette: colors,
                platformName: platformName + " (base palette)"
            )
        }

        // Extra-Half-Brite: only the first 32 colors are real; 32-63 are derived from them
        if isEHB && numPlanes == 6 && colors.count > 32 {
            colors = Array(colors.prefix(32))
        }

        // Determine platform name based on mode
        let platformName: String
        if isEHB {
            platformName = "Amiga EHB"
        } else {
            platformName = "Amiga"
        }

        return PaletteInfo(
            singlePalette: colors,
            platformName: platformName
        )
    }

    /// Extract unique colors from a CGImage (for HAM and other generated palettes)
    private static func extractColorsFromImage(_ image: CGImage, maxColors: Int) -> [PaletteColor] {
        let width = image.width
        let height = image.height

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return []
        }

        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let data = context.data else { return [] }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)

        // Count color occurrences
        var colorCounts: [UInt32: Int] = [:]
        for i in 0..<(width * height) {
            let offset = i * 4
            let r = pixels[offset]
            let g = pixels[offset + 1]
            let b = pixels[offset + 2]
            let colorKey = UInt32(r) << 16 | UInt32(g) << 8 | UInt32(b)
            colorCounts[colorKey, default: 0] += 1
        }

        // Sort by frequency and take top colors
        let sortedColors = colorCounts.sorted { $0.value > $1.value }
        let topColors = sortedColors.prefix(maxColors)

        return topColors.map { (colorKey, _) in
            let r = UInt8((colorKey >> 16) & 0xFF)
            let g = UInt8((colorKey >> 8) & 0xFF)
            let b = UInt8(colorKey & 0xFF)
            return PaletteColor(r: r, g: g, b: b)
        }
    }

    // MARK: - Atari ST Degas Palette

    private static func extractDegasPalette(from data: Data, resolution: String) -> PaletteInfo? {
        guard data.count >= 34 else { return nil }

        let numColors: Int
        switch resolution {
        case "Low": numColors = 16
        case "Medium": numColors = 4
        case "High": numColors = 2
        default: numColors = 16
        }

        var colors: [PaletteColor] = []

        for i in 0..<numColors {
            let colorWord = ImageHelpers.readBigEndianUInt16(data: data, offset: 2 + (i * 2))

            // Atari ST 3-bit RGB
            let r3 = (colorWord >> 8) & 0x07
            let g3 = (colorWord >> 4) & 0x07
            let b3 = colorWord & 0x07

            colors.append(PaletteColor(
                r: UInt8((Int(r3) * 255) / 7),
                g: UInt8((Int(g3) * 255) / 7),
                b: UInt8((Int(b3) * 255) / 7)
            ))
        }

        if numColors == 2 {
            // High resolution: black and white (see AtariSTDecoder.monochromeColors)
            let mono = AtariSTDecoder.monochromeColors(firstPaletteWord: ImageHelpers.readBigEndianUInt16(data: data, offset: 2))
            colors = mono.map { PaletteColor(r: $0.r, g: $0.g, b: $0.b) }
        }

        return PaletteInfo(
            singlePalette: colors,
            platformName: "Atari ST"
        )
    }

    // MARK: - NEOchrome Palette

    private static func extractNEOchromePalette(from data: Data) -> PaletteInfo? {
        // NEOchrome: palette at offset 4 (16 colors, 2 bytes each)
        guard data.count >= 36 else { return nil }

        // Get resolution to determine number of colors
        let resolution = Int(ImageHelpers.readBigEndianUInt16(data: data, offset: 2))
        let numColors: Int
        switch resolution {
        case 0: numColors = 16
        case 1: numColors = 4
        case 2: numColors = 2
        default: numColors = 16
        }

        var colors: [PaletteColor] = []

        for i in 0..<numColors {
            let colorWord = ImageHelpers.readBigEndianUInt16(data: data, offset: 4 + (i * 2))

            // Atari ST 3-bit RGB
            let r3 = (colorWord >> 8) & 0x07
            let g3 = (colorWord >> 4) & 0x07
            let b3 = colorWord & 0x07

            colors.append(PaletteColor(
                r: UInt8((Int(r3) * 255) / 7),
                g: UInt8((Int(g3) * 255) / 7),
                b: UInt8((Int(b3) * 255) / 7)
            ))
        }

        if numColors == 2 {
            // High resolution: black and white (see AtariSTDecoder.monochromeColors)
            let mono = AtariSTDecoder.monochromeColors(firstPaletteWord: ImageHelpers.readBigEndianUInt16(data: data, offset: 4))
            colors = mono.map { PaletteColor(r: $0.r, g: $0.g, b: $0.b) }
        }

        return PaletteInfo(
            singlePalette: colors,
            platformName: "Atari ST"
        )
    }

    // MARK: - ZX Spectrum Palette

    private static func createZXSpectrumPalette() -> PaletteInfo {
        // 8 colors in normal and bright variants - the exact values the decoder draws with
        let colors = RetroDecoder.zxSpectrumPalette.map { PaletteColor(r: $0.r, g: $0.g, b: $0.b) }
        return PaletteInfo(singlePalette: colors, platformName: "ZX Spectrum")
    }

    // MARK: - Amstrad CPC Palette

    private static func createAmstradCPCPalette(mode: Int) -> PaletteInfo {
        // Amstrad CPC has a 27-color hardware palette, but we'll return the commonly used colors
        let colors: [PaletteColor]

        switch mode {
        case 0: // 16 colors
            colors = createCPCMode0Palette()
        case 1: // 4 colors
            colors = createCPCMode1Palette()
        case 2: // 2 colors
            colors = [
                PaletteColor(r: 0, g: 0, b: 0),
                PaletteColor(r: 255, g: 255, b: 255)
            ]
        default:
            colors = createCPCMode0Palette()
        }

        return PaletteInfo(singlePalette: colors, platformName: "Amstrad CPC")
    }

    private static func createCPCMode0Palette() -> [PaletteColor] {
        return [
            PaletteColor(r: 0, g: 0, b: 0),       // Black
            PaletteColor(r: 0, g: 0, b: 128),     // Blue
            PaletteColor(r: 0, g: 0, b: 255),     // Bright Blue
            PaletteColor(r: 128, g: 0, b: 0),     // Red
            PaletteColor(r: 128, g: 0, b: 128),   // Magenta
            PaletteColor(r: 128, g: 0, b: 255),   // Mauve
            PaletteColor(r: 255, g: 0, b: 0),     // Bright Red
            PaletteColor(r: 255, g: 0, b: 128),   // Purple
            PaletteColor(r: 255, g: 0, b: 255),   // Bright Magenta
            PaletteColor(r: 0, g: 128, b: 0),     // Green
            PaletteColor(r: 0, g: 128, b: 128),   // Cyan
            PaletteColor(r: 0, g: 128, b: 255),   // Sky Blue
            PaletteColor(r: 128, g: 128, b: 0),   // Yellow
            PaletteColor(r: 128, g: 128, b: 128), // White
            PaletteColor(r: 128, g: 128, b: 255), // Pastel Blue
            PaletteColor(r: 255, g: 128, b: 0)    // Orange
        ]
    }

    private static func createCPCMode1Palette() -> [PaletteColor] {
        return [
            PaletteColor(r: 0, g: 0, b: 128),     // Blue
            PaletteColor(r: 255, g: 255, b: 0),   // Yellow
            PaletteColor(r: 0, g: 255, b: 255),   // Cyan
            PaletteColor(r: 255, g: 0, b: 0)      // Red
        ]
    }

    // MARK: - PCX Palette

    private static func extractPCXPalette(from data: Data, bitsPerPixel: Int) -> PaletteInfo? {
        guard data.count >= 128, data[0] == 0x0A else { return nil }
        guard bitsPerPixel <= 8 else { return nil }  // more than 256 colors: no palette to show or edit

        // Read header info
        let headerBitsPerPixel = Int(data[3])
        let xMin = Int(data[4]) | (Int(data[5]) << 8)
        let xMax = Int(data[8]) | (Int(data[9]) << 8)
        let width = xMax - xMin + 1
        let numPlanes = Int(data[65])
        let bytesPerLine = Int(data[66]) | (Int(data[67]) << 8)

        // Detect CGA header mismatch (header says 1bpp but bytesPerLine indicates 2bpp)
        let calculatedBitsPerPixel = width > 0 ? (bytesPerLine * 8) / width : headerBitsPerPixel
        let isCGA4Color = headerBitsPerPixel == 1 && numPlanes == 1 && calculatedBitsPerPixel == 2

        // Read header palette (16 colors at offset 16-63)
        var headerPalette: [PaletteColor] = []
        for i in 0..<16 {
            let offset = 16 + i * 3
            if offset + 2 < data.count {
                headerPalette.append(PaletteColor(
                    r: data[offset],
                    g: data[offset + 1],
                    b: data[offset + 2]
                ))
            }
        }

        // CGA 4-color mode (2bpp, 1 plane)
        if isCGA4Color {
            let cgaPalette: [PaletteColor]
            if !headerPalette.isEmpty && headerPalette.count >= 4 {
                cgaPalette = Array(headerPalette.prefix(4))
            } else {
                // Default CGA palette 1 (cyan, magenta, white)
                cgaPalette = [
                    PaletteColor(r: 0, g: 0, b: 0),
                    PaletteColor(r: 0, g: 170, b: 170),
                    PaletteColor(r: 170, g: 0, b: 170),
                    PaletteColor(r: 170, g: 170, b: 170)
                ]
            }
            return PaletteInfo(singlePalette: cgaPalette, platformName: "PCX CGA")
        }

        // EGA 16-color planar mode (1bpp, 4 planes)
        if headerBitsPerPixel == 1 && numPlanes == 4 {
            let egaPalette = !headerPalette.isEmpty ? headerPalette : createEGAPalette()
            return PaletteInfo(singlePalette: egaPalette, platformName: "PCX EGA 16-color")
        }

        // EGA 64-color planar mode (2bpp, 4 planes)
        if headerBitsPerPixel == 2 && numPlanes == 4 {
            let ega64Palette = createEGA64Palette()
            return PaletteInfo(singlePalette: ega64Palette, platformName: "PCX EGA 64-color")
        }

        // 4-bit single plane (16 colors)
        if headerBitsPerPixel == 4 && numPlanes == 1 {
            let egaPalette = !headerPalette.isEmpty ? headerPalette : createEGAPalette()
            return PaletteInfo(singlePalette: egaPalette, platformName: "PCX 16-color")
        }

        // Monochrome (1bpp, 1 plane)
        if headerBitsPerPixel == 1 && numPlanes == 1 {
            let monoPalette: [PaletteColor]
            if headerPalette.count >= 2 {
                monoPalette = Array(headerPalette.prefix(2))
            } else {
                monoPalette = [
                    PaletteColor(r: 0, g: 0, b: 0),
                    PaletteColor(r: 255, g: 255, b: 255)
                ]
            }
            return PaletteInfo(singlePalette: monoPalette, platformName: "PCX Monochrome")
        }

        // VGA 256-color mode (8bpp, 1 plane) - palette at end of file
        if headerBitsPerPixel == 8 && numPlanes == 1 && data.count > 769 {
            let markerOffset = data.count - 769
            if data[markerOffset] == 0x0C {
                var colors: [PaletteColor] = []
                for i in 0..<256 {
                    let offset = markerOffset + 1 + (i * 3)
                    if offset + 2 < data.count {
                        colors.append(PaletteColor(
                            r: data[offset],
                            g: data[offset + 1],
                            b: data[offset + 2]
                        ))
                    }
                }
                return PaletteInfo(singlePalette: colors, platformName: "PCX VGA")
            }
        }

        // Fallback: use header palette if available
        if !headerPalette.isEmpty {
            return PaletteInfo(singlePalette: headerPalette, platformName: "PCX")
        }

        return nil
    }

    // MARK: - PCX Palette Helpers

    private static func createEGAPalette() -> [PaletteColor] {
        return [
            PaletteColor(r: 0, g: 0, b: 0),       // 0: Black
            PaletteColor(r: 0, g: 0, b: 170),     // 1: Blue
            PaletteColor(r: 0, g: 170, b: 0),     // 2: Green
            PaletteColor(r: 0, g: 170, b: 170),   // 3: Cyan
            PaletteColor(r: 170, g: 0, b: 0),     // 4: Red
            PaletteColor(r: 170, g: 0, b: 170),   // 5: Magenta
            PaletteColor(r: 170, g: 85, b: 0),    // 6: Brown
            PaletteColor(r: 170, g: 170, b: 170), // 7: Light Gray
            PaletteColor(r: 85, g: 85, b: 85),    // 8: Dark Gray
            PaletteColor(r: 85, g: 85, b: 255),   // 9: Light Blue
            PaletteColor(r: 85, g: 255, b: 85),   // 10: Light Green
            PaletteColor(r: 85, g: 255, b: 255),  // 11: Light Cyan
            PaletteColor(r: 255, g: 85, b: 85),   // 12: Light Red
            PaletteColor(r: 255, g: 85, b: 255),  // 13: Light Magenta
            PaletteColor(r: 255, g: 255, b: 85),  // 14: Yellow
            PaletteColor(r: 255, g: 255, b: 255)  // 15: White
        ]
    }

    private static func createEGA64Palette() -> [PaletteColor] {
        var palette: [PaletteColor] = []
        for i in 0..<64 {
            // EGA 64-color: RrGgBb format (2 bits each)
            let r = ((i >> 5) & 1) * 170 + ((i >> 2) & 1) * 85
            let g = ((i >> 4) & 1) * 170 + ((i >> 1) & 1) * 85
            let b = ((i >> 3) & 1) * 170 + (i & 1) * 85
            palette.append(PaletteColor(r: UInt8(r), g: UInt8(g), b: UInt8(b)))
        }
        return palette
    }

    // MARK: - BMP Palette

    private static func extractBMPPalette(from data: Data, bitsPerPixel: Int) -> PaletteInfo? {
        guard bitsPerPixel <= 8, data.count > 54 else { return nil }

        // Read DIB header size to find correct palette offset
        let dibHeaderSize = Int(data[14]) | (Int(data[15]) << 8) | (Int(data[16]) << 16) | (Int(data[17]) << 24)
        let paletteOffset = 14 + dibHeaderSize

        // Check if file specifies number of colors used (at offset 46 for BITMAPINFOHEADER)
        var numColors = 1 << bitsPerPixel
        if dibHeaderSize >= 40 && data.count > 50 {
            let colorsUsed = Int(data[46]) | (Int(data[47]) << 8) | (Int(data[48]) << 16) | (Int(data[49]) << 24)
            if colorsUsed > 0 && colorsUsed < numColors {
                numColors = colorsUsed
            }
        }

        guard paletteOffset + (numColors * 4) <= data.count else { return nil }

        var colors: [PaletteColor] = []

        for i in 0..<numColors {
            let offset = paletteOffset + (i * 4)  // BGRA format (4 bytes per color)
            if offset + 3 < data.count {
                colors.append(PaletteColor(
                    r: data[offset + 2],  // R
                    g: data[offset + 1],  // G
                    b: data[offset]       // B
                ))
            }
        }

        return PaletteInfo(singlePalette: colors, platformName: "BMP")
    }

    // MARK: - MacPaint Palette

    private static func createMacPaintPalette() -> PaletteInfo {
        let colors = [
            PaletteColor(r: 255, g: 255, b: 255),  // White
            PaletteColor(r: 0, g: 0, b: 0)         // Black
        ]
        return PaletteInfo(singlePalette: colors, platformName: "MacPaint")
    }

    // MARK: - MSX Palette (TMS9918 for MSX1, V9938 for MSX2)

    private static func createMSXPalette(mode: Int, data: Data) -> PaletteInfo {
        // Screen 5 / 7: the palette the decoder actually found in (or defaulted for) this file
        if mode == 5, let layout = MSXDecoder.screen5Layout(data: data) {
            return PaletteInfo(singlePalette: layout.palette.map { PaletteColor(r: $0.r, g: $0.g, b: $0.b) }, platformName: "MSX2 Screen 5")
        }
        if mode == 7, let layout = MSXDecoder.screen7Layout(data: data) {
            return PaletteInfo(singlePalette: layout.palette.map { PaletteColor(r: $0.r, g: $0.g, b: $0.b) }, platformName: "MSX2 Screen 7")
        }
        // Screen 8 encodes RGB directly in each pixel; there is no palette to edit
        if mode == 8 {
            var colors: [PaletteColor] = []
            for i in 0..<256 {
                colors.append(PaletteColor(r: UInt8(((i >> 2) & 0x07) * 255 / 7), g: UInt8(((i >> 5) & 0x07) * 255 / 7), b: UInt8((i & 0x03) * 255 / 3)))
            }
            return PaletteInfo(fixedPalette: colors, platformName: "MSX2 Screen 8")
        }

        // For MSX2 modes (Screen 5, 7, 8), try to extract embedded palette
        if mode >= 5 {
            // Try multiple palette locations (same logic as MSXDecoder)
            if let extractedPalette = extractMSX2EmbeddedPalette(from: data) {
                return PaletteInfo(singlePalette: extractedPalette, platformName: "MSX2 Screen \(mode)")
            }

            // Try alternative locations (after header, after image data)
            if let altPalette = extractMSX2AlternativePalette(from: data) {
                return PaletteInfo(singlePalette: altPalette, platformName: "MSX2 Screen \(mode)")
            }
        }

        // Default TMS9918 palette for MSX1 modes (Screen 1, 2) or fallback
        let colors: [PaletteColor] = [
            PaletteColor(r: 0x00, g: 0x00, b: 0x00),  // 0: Transparent (rendered as black)
            PaletteColor(r: 0x00, g: 0x00, b: 0x00),  // 1: Black
            PaletteColor(r: 0x21, g: 0xC8, b: 0x42),  // 2: Medium Green
            PaletteColor(r: 0x5E, g: 0xDC, b: 0x78),  // 3: Light Green
            PaletteColor(r: 0x54, g: 0x55, b: 0xED),  // 4: Dark Blue
            PaletteColor(r: 0x7D, g: 0x76, b: 0xFC),  // 5: Light Blue
            PaletteColor(r: 0xD4, g: 0x52, b: 0x4D),  // 6: Dark Red
            PaletteColor(r: 0x42, g: 0xEB, b: 0xF5),  // 7: Cyan
            PaletteColor(r: 0xFC, g: 0x55, b: 0x54),  // 8: Medium Red
            PaletteColor(r: 0xFF, g: 0x79, b: 0x78),  // 9: Light Red
            PaletteColor(r: 0xD4, g: 0xC1, b: 0x54),  // 10: Dark Yellow
            PaletteColor(r: 0xE6, g: 0xCE, b: 0x80),  // 11: Light Yellow
            PaletteColor(r: 0x21, g: 0xB0, b: 0x3B),  // 12: Dark Green
            PaletteColor(r: 0xC9, g: 0x5B, b: 0xBA),  // 13: Magenta
            PaletteColor(r: 0xCC, g: 0xCC, b: 0xCC),  // 14: Gray
            PaletteColor(r: 0xFF, g: 0xFF, b: 0xFF)   // 15: White
        ]
        return PaletteInfo(singlePalette: colors, platformName: "MSX Screen \(mode)")
    }

    // Extract MSX2 palette from VRAM location 0x7680
    private static func extractMSX2EmbeddedPalette(from data: Data) -> [PaletteColor]? {
        let vramPaletteOffset = 0x7680  // MSX2 VRAM palette location

        // Determine file offset based on whether BSAVE header is present
        var paletteFileOffset = vramPaletteOffset
        if data.count >= 7 && data[0] == 0xFE {
            paletteFileOffset = 7 + vramPaletteOffset
        }

        // Check if file is large enough to contain palette at VRAM location
        // Need paletteFileOffset + 32 bytes for 16 colors × 2 bytes each
        guard data.count >= paletteFileOffset + 32 else { return nil }

        var colors: [PaletteColor] = []
        var hasNonBlack = 0
        var total = 0

        for i in 0..<16 {
            let byteOffset = paletteFileOffset + i * 2
            guard byteOffset + 1 < data.count else {
                // Fill with black if out of bounds
                colors.append(PaletteColor(r: 0, g: 0, b: 0))
                continue
            }
            let byte1 = data[byteOffset]
            let byte2 = data[byteOffset + 1]

            // MSX2 VDP palette format: byte1 = 0RRR0BBB, byte2 = 00000GGG
            let r3 = (byte1 >> 4) & 0x07
            let b3 = byte1 & 0x07
            let g3 = byte2 & 0x07

            // Scale 3-bit values (0-7) to 8-bit (0-255)
            let r = UInt8((Int(r3) * 255) / 7)
            let g = UInt8((Int(g3) * 255) / 7)
            let b = UInt8((Int(b3) * 255) / 7)

            colors.append(PaletteColor(r: r, g: g, b: b))

            total += Int(r) + Int(g) + Int(b)
            if r > 0 || g > 0 || b > 0 {
                hasNonBlack += 1
            }
        }

        // Validate palette - should have at least one non-black color and some variation
        // Use relaxed validation since we've verified file structure is correct
        guard hasNonBlack >= 1 && total > 50 else { return nil }

        return colors
    }

    // Try alternative MSX2 palette locations (after header or after image data)
    private static func extractMSX2AlternativePalette(from data: Data) -> [PaletteColor]? {
        let imageDataSize = 27136  // Screen 5: 256x212 at 4bpp

        // Check for BSAVE header
        let hasBSaveHeader = data.count >= 7 && data[0] == 0xFE
        let headerOffset = hasBSaveHeader ? 7 : 0

        // Try palette right after header (before image data)
        if data.count >= headerOffset + 32 + imageDataSize {
            if let palette = tryExtractMSX2PaletteAt(data: data, offset: headerOffset) {
                return palette
            }
        }

        // Try palette right after image data
        let afterImageOffset = headerOffset + imageDataSize
        if data.count >= afterImageOffset + 32 {
            if let palette = tryExtractMSX2PaletteAt(data: data, offset: afterImageOffset) {
                return palette
            }
        }

        return nil
    }

    // Helper to extract and validate MSX2 palette at a specific offset
    private static func tryExtractMSX2PaletteAt(data: Data, offset: Int) -> [PaletteColor]? {
        guard data.count >= offset + 32 else { return nil }

        var colors: [PaletteColor] = []
        var hasNonBlack = 0
        var total = 0

        for i in 0..<16 {
            let byteOffset = offset + i * 2
            guard byteOffset + 1 < data.count else {
                colors.append(PaletteColor(r: 0, g: 0, b: 0))
                continue
            }
            let byte1 = data[byteOffset]
            let byte2 = data[byteOffset + 1]

            // MSX2 VDP palette format: byte1 = 0RRR0BBB, byte2 = 00000GGG
            let r3 = (byte1 >> 4) & 0x07
            let b3 = byte1 & 0x07
            let g3 = byte2 & 0x07

            let r = UInt8((Int(r3) * 255) / 7)
            let g = UInt8((Int(g3) * 255) / 7)
            let b = UInt8((Int(b3) * 255) / 7)

            colors.append(PaletteColor(r: r, g: g, b: b))

            total += Int(r) + Int(g) + Int(b)
            if r > 0 || g > 0 || b > 0 {
                hasNonBlack += 1
            }
        }

        // Validate - need at least one non-black color
        guard hasNonBlack >= 1 && total > 50 else { return nil }

        return colors
    }

    // MARK: - BBC Micro Palette

    private static func createBBCMicroPalette(mode: Int, data: Data) -> PaletteInfo {
        let fullPalette: [PaletteColor] = [
            PaletteColor(r: 0x00, g: 0x00, b: 0x00),  // 0: Black
            PaletteColor(r: 0xFF, g: 0x00, b: 0x00),  // 1: Red
            PaletteColor(r: 0x00, g: 0xFF, b: 0x00),  // 2: Green
            PaletteColor(r: 0xFF, g: 0xFF, b: 0x00),  // 3: Yellow
            PaletteColor(r: 0x00, g: 0x00, b: 0xFF),  // 4: Blue
            PaletteColor(r: 0xFF, g: 0x00, b: 0xFF),  // 5: Magenta
            PaletteColor(r: 0x00, g: 0xFF, b: 0xFF),  // 6: Cyan
            PaletteColor(r: 0xFF, g: 0xFF, b: 0xFF)   // 7: White
        ]

        // Check for embedded palette from BitPast
        // Format: screen data (20480 or 10240) + mode byte + palette indices
        let embeddedPalette = extractBBCMicroEmbeddedPalette(from: data, mode: mode, fullPalette: fullPalette)
        if let embedded = embeddedPalette {
            return PaletteInfo(singlePalette: embedded, platformName: "BBC Micro MODE \(mode)")
        }

        // Default palettes for each mode
        let colors: [PaletteColor]
        switch mode {
        case 0, 4:  // 2 colors
            colors = [fullPalette[0], fullPalette[7]]
        case 1, 5:  // 4 colors
            colors = [fullPalette[0], fullPalette[1], fullPalette[3], fullPalette[7]]
        case 2:     // 16 logical colors (8 physical + flash)
            colors = fullPalette + fullPalette  // Duplicate for flash colors
        default:
            colors = fullPalette
        }

        return PaletteInfo(singlePalette: colors, platformName: "BBC Micro MODE \(mode)")
    }

    private static func extractBBCMicroEmbeddedPalette(from data: Data, mode: Int, fullPalette: [PaletteColor]) -> [PaletteColor]? {
        let size = data.count

        // Expected sizes with embedded palette:
        // Mode 0: 20480 + 1 + 2 = 20483
        // Mode 1: 20480 + 1 + 4 = 20485
        // Mode 2: 20480 + 1 + 8 = 20489
        // Mode 4: 10240 + 1 + 2 = 10243
        // Mode 5: 10240 + 1 + 4 = 10245

        let possibleSizes: [(screenSize: Int, paletteCount: Int, expectedMode: Int)] = [
            (20480, 2, 0),   // Mode 0
            (20480, 4, 1),   // Mode 1
            (20480, 8, 2),   // Mode 2
            (10240, 2, 4),   // Mode 4
            (10240, 4, 5),   // Mode 5
        ]

        for (screenSize, paletteCount, expectedMode) in possibleSizes {
            let expectedTotalSize = screenSize + 1 + paletteCount
            if size == expectedTotalSize {
                let modeByte = Int(data[screenSize])

                // Verify mode byte matches expected mode
                if modeByte == expectedMode {
                    var colors: [PaletteColor] = []
                    for i in 0..<paletteCount {
                        let paletteIndex = Int(data[screenSize + 1 + i])
                        // Validate palette index is in range (0-7)
                        if paletteIndex >= 0 && paletteIndex < 8 {
                            colors.append(fullPalette[paletteIndex])
                        } else {
                            return nil  // Invalid palette index
                        }
                    }
                    return colors
                }
            }
        }

        return nil
    }

    // MARK: - TRS-80 / CoCo Palette

    private static func createTRS80Palette(model: String, resolution: String, data: Data) -> PaletteInfo {
        if model.contains("CoCo 3") {
            // Check for embedded palette in CoCo 3 files
            // Some formats include 16 GIME register values at start or end of file
            if let embeddedPalette = extractCoCo3EmbeddedPalette(from: data) {
                // For 4-color mode (640x200), only show first 4 colors
                if resolution.contains("4 colors") {
                    return PaletteInfo(singlePalette: Array(embeddedPalette.prefix(4)), platformName: "TRS-80 \(model)")
                }
                return PaletteInfo(singlePalette: embeddedPalette, platformName: "TRS-80 \(model)")
            }

            // Default: CoCo 3 GIME palette - calculated from GIME indices
            // Must match exactly: TRS80Decoder.coco3Palette and BitPast's coco3Fixed16
            // GIME RGB222: index = R*16 + G*4 + B, each channel scaled by 85 (0→0, 1→85, 2→170, 3→255)
            let gimeIndices = [0, 63, 48, 12, 3, 15, 51, 60, 21, 42, 32, 8, 2, 52, 36, 7]
            var colors: [PaletteColor] = []

            // For 4-color mode (640x200), only use first 4 colors
            let numColors = resolution.contains("4 colors") ? 4 : 16
            for idx in gimeIndices.prefix(numColors) {
                let r = UInt8(((idx >> 4) & 0x03) * 85)
                let g = UInt8(((idx >> 2) & 0x03) * 85)
                let b = UInt8((idx & 0x03) * 85)
                colors.append(PaletteColor(r: r, g: g, b: b))
            }
            return PaletteInfo(singlePalette: colors, platformName: "TRS-80 \(model)")

        } else if model.contains("CoCo") {
            // CoCo 1/2 - determine mode from resolution string
            if resolution.contains("2 colors") {
                // PMODE 4: 2-color mode (Black + Green)
                let colors: [PaletteColor] = [
                    PaletteColor(r: 0x00, g: 0x00, b: 0x00),  // 0: Black
                    PaletteColor(r: 0x00, g: 0xFF, b: 0x00)   // 1: Green
                ]
                return PaletteInfo(singlePalette: colors, platformName: "TRS-80 CoCo PMODE 4")

            } else if TRS80Decoder.loadmBlockLength(data) != nil {
                // LOADM file: the MC6847's colour set 0 (green, yellow, blue, red)
                let colors = TRS80Decoder.pmode4ColourHardware.map { PaletteColor(r: $0.r, g: $0.g, b: $0.b) }
                return PaletteInfo(singlePalette: colors, platformName: "TRS-80 CoCo PMODE 3")
            } else {
                // PMODE 3: 4-color mode (Black, Green, Yellow, Blue)
                // Matches TRS80Decoder.cocoPalette (Color Set 0)
                let colors: [PaletteColor] = [
                    PaletteColor(r: 0x00, g: 0x00, b: 0x00),  // 0: Black (background)
                    PaletteColor(r: 0x00, g: 0xFF, b: 0x00),  // 1: Green
                    PaletteColor(r: 0xFF, g: 0xFF, b: 0x00),  // 2: Yellow
                    PaletteColor(r: 0x00, g: 0x00, b: 0xFF)   // 3: Blue
                ]
                return PaletteInfo(singlePalette: colors, platformName: "TRS-80 CoCo PMODE 3")
            }
        } else {
            // Model I/III - green phosphor
            let colors: [PaletteColor] = [
                PaletteColor(r: 0x00, g: 0x20, b: 0x00),  // Off (dark green)
                PaletteColor(r: 0x33, g: 0xFF, b: 0x33)   // On (bright green)
            ]
            return PaletteInfo(singlePalette: colors, platformName: "TRS-80 \(model)")
        }
    }

    // MARK: - Atari 8-bit Palette

    private static func createAtari8bitPalette(mode: String, data: Data) -> PaletteInfo {
        var colors: [PaletteColor] = []
        let bitmapSize = 7680

        switch mode {
        case "GR.8":
            // 2-color hi-res mode
            // Check for embedded palette from BitPast (2 colors after bitmap)
            if let embedded = extractAtariEmbeddedPalette(data: data, bitmapSize: bitmapSize, numColors: 2) {
                for palIdx in embedded {
                    let rgb = Atari8bitDecoder.atariPalette[palIdx % 128]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            } else {
                // Default: black and light gray
                let bg = Atari8bitDecoder.atariPalette[0]
                let fg = Atari8bitDecoder.atariPalette[7]
                colors.append(PaletteColor(r: bg.r, g: bg.g, b: bg.b))
                colors.append(PaletteColor(r: fg.r, g: fg.g, b: fg.b))
            }

        case "GR.9":
            // 16 shades - check for embedded hue
            if let embedded = extractAtariEmbeddedPalette(data: data, bitmapSize: bitmapSize, numColors: 1) {
                let hue = embedded[0] / 8
                for lum in 0..<8 {
                    let rgb = Atari8bitDecoder.atariPalette[hue * 8 + lum]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            } else {
                // Default: 16 shades of gray (hue 0)
                for lum in 0..<8 {
                    let rgb = Atari8bitDecoder.atariPalette[lum]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            }

        case "GR.11":
            // 16 hues - check for embedded luminance
            if let embedded = extractAtariEmbeddedPalette(data: data, bitmapSize: bitmapSize, numColors: 1) {
                let lumIndex = embedded[0] % 8
                for hue in 0..<16 {
                    let rgb = Atari8bitDecoder.atariPalette[hue * 8 + lumIndex]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            } else {
                // Default: 16 hues at luminance 6
                for hue in 0..<16 {
                    let rgb = Atari8bitDecoder.atariPalette[hue * 8 + 6]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            }

        case "GR.10":
            // 9-color GTIA mode - check for embedded palette
            if let embedded = extractAtariEmbeddedPalette(data: data, bitmapSize: bitmapSize, numColors: 9) {
                for palIdx in embedded {
                    let rgb = Atari8bitDecoder.atariPalette[palIdx % 128]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            } else {
                // Default 9-color palette (grayscale progression)
                for lum in 0..<8 {
                    let rgb = Atari8bitDecoder.atariPalette[lum]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
                // 9th color
                let rgb = Atari8bitDecoder.atariPalette[7]
                colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
            }

        case "GR.15", "GR.7", "MIC":
            // 4-color mode - check for embedded palette
            if let embedded = extractAtariEmbeddedPalette(data: data, bitmapSize: bitmapSize, numColors: 4) {
                for palIdx in embedded {
                    let rgb = Atari8bitDecoder.atariPalette[palIdx % 128]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            } else {
                // Default 4-color palette
                let defaultPalette = Atari8bitDecoder.defaultGR15Palette
                for colorIdx in defaultPalette {
                    let rgb = Atari8bitDecoder.atariPalette[colorIdx % 128]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            }

        default:
            // For unknown modes, check for 4-color embedded palette
            if let embedded = extractAtariEmbeddedPalette(data: data, bitmapSize: bitmapSize, numColors: 4) {
                for palIdx in embedded {
                    let rgb = Atari8bitDecoder.atariPalette[palIdx % 128]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            } else {
                let defaultPalette = Atari8bitDecoder.defaultGR15Palette
                for colorIdx in defaultPalette {
                    let rgb = Atari8bitDecoder.atariPalette[colorIdx % 128]
                    colors.append(PaletteColor(r: rgb.r, g: rgb.g, b: rgb.b))
                }
            }
        }

        return PaletteInfo(singlePalette: colors, platformName: "Atari 8-bit \(mode)")
    }

    /// Extract embedded Atari palette from BitPast files
    /// BitPast appends Atari color registers after the 7680-byte bitmap
    /// Register format: HHHHLLLL where H=hue(4 bits), L=luminance*2(4 bits)
    private static func extractAtariEmbeddedPalette(data: Data, bitmapSize: Int, numColors: Int) -> [Int]? {
        let paletteOffset = bitmapSize
        guard data.count >= paletteOffset + numColors else {
            return nil
        }

        var palette: [Int] = []
        for i in 0..<numColors {
            let register = data[paletteOffset + i]
            // Convert Atari register to palette index
            // Register: HHHHLLLL (hue in high nibble, lum*2 in low nibble)
            let hue = Int(register >> 4) & 0x0F
            let lum = Int(register >> 1) & 0x07
            let paletteIndex = hue * 8 + lum
            palette.append(paletteIndex)
        }

        return palette
    }

    // MARK: - VIC-20 Palette

    private static func createVIC20Palette() -> PaletteInfo {
        let colors: [PaletteColor] = [
            PaletteColor(r: 0x00, g: 0x00, b: 0x00),  // 0: Black
            PaletteColor(r: 0xFF, g: 0xFF, b: 0xFF),  // 1: White
            PaletteColor(r: 0xF0, g: 0x00, b: 0x00),  // 2: Red
            PaletteColor(r: 0x00, g: 0xF0, b: 0xF0),  // 3: Cyan
            PaletteColor(r: 0x60, g: 0x00, b: 0x60),  // 4: Purple
            PaletteColor(r: 0x00, g: 0xA0, b: 0x00),  // 5: Green
            PaletteColor(r: 0x00, g: 0x00, b: 0xF0),  // 6: Blue
            PaletteColor(r: 0xD0, g: 0xD0, b: 0x00),  // 7: Yellow
            PaletteColor(r: 0xC0, g: 0xA0, b: 0x00),  // 8: Orange
            PaletteColor(r: 0xFF, g: 0xA0, b: 0x00),  // 9: Light Orange
            PaletteColor(r: 0xF0, g: 0x80, b: 0x80),  // 10: Light Red (Pink)
            PaletteColor(r: 0x00, g: 0xFF, b: 0xFF),  // 11: Light Cyan
            PaletteColor(r: 0xFF, g: 0x00, b: 0xFF),  // 12: Light Purple (Magenta)
            PaletteColor(r: 0x00, g: 0xFF, b: 0x00),  // 13: Light Green
            PaletteColor(r: 0x00, g: 0xA0, b: 0xFF),  // 14: Light Blue
            PaletteColor(r: 0xFF, g: 0xFF, b: 0x00)   // 15: Light Yellow
        ]
        return PaletteInfo(singlePalette: colors, platformName: "Commodore VIC-20")
    }

    // MARK: - CoCo 3 Embedded Palette

    /// Extract embedded palette from CoCo 3 files
    /// Some formats include 16 GIME register values (6-bit indices into 64-color palette)
    private static func extractCoCo3EmbeddedPalette(from data: Data) -> [PaletteColor]? {
        // Check for 32016-byte file (16 bytes palette + 32000 bytes pixels)
        guard data.count == 32016 else { return nil }

        // Try palette at START of file
        var paletteOffset = 0
        var validAtStart = true
        for i in 0..<16 {
            if data[i] > 63 {
                validAtStart = false
                break
            }
        }

        if validAtStart {
            paletteOffset = 0
        } else {
            // Try palette at END of file
            paletteOffset = 32000
            var validAtEnd = true
            for i in 0..<16 {
                if data[paletteOffset + i] > 63 {
                    validAtEnd = false
                    break
                }
            }
            guard validAtEnd else { return nil }
        }

        // Build palette from GIME indices
        var colors: [PaletteColor] = []
        for i in 0..<16 {
            let gimeIndex = Int(data[paletteOffset + i])
            // GIME RGB222: index = R*16 + G*4 + B
            let r = UInt8(((gimeIndex >> 4) & 0x03) * 85)
            let g = UInt8(((gimeIndex >> 2) & 0x03) * 85)
            let b = UInt8((gimeIndex & 0x03) * 85)
            colors.append(PaletteColor(r: r, g: g, b: b))
        }

        return colors
    }
}
