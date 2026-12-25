import Foundation
import CoreGraphics

// MARK: - TRS-80 Graphics Decoder

class TRS80Decoder {

    // MARK: - TRS-80 Model I/III Block Graphics
    // The original TRS-80 used "semigraphics" - each character cell could display
    // a 2x3 grid of blocks, giving effective resolution of 128x48

    static func decodeBlockGraphics(data: Data) -> (image: CGImage?, type: AppleIIImageType) {
        // Screen memory: 1024 bytes (64 columns x 16 rows)
        // Each byte with high bit set is a graphics character
        // Bits 0-5 represent the 2x3 block pattern

        let charWidth = 64
        let charHeight = 16
        let blockWidth = 2
        let blockHeight = 3
        let width = charWidth * blockWidth   // 128
        let height = charHeight * blockHeight // 48

        guard data.count >= 1024 else {
            return (nil, .Unknown)
        }

        var rgbaBuffer = [UInt8](repeating: 0, count: width * height * 4)

        // TRS-80 phosphor green color
        let greenOn: (r: UInt8, g: UInt8, b: UInt8) = (0x33, 0xFF, 0x33)
        let greenOff: (r: UInt8, g: UInt8, b: UInt8) = (0x00, 0x20, 0x00)

        for charRow in 0..<charHeight {
            for charCol in 0..<charWidth {
                let offset = charRow * charWidth + charCol
                let byte = data[offset]

                // Check if this is a graphics character (bit 7 set, bits 6 = 1 for graphics)
                // Graphics characters are 0x80-0xBF (128-191)
                let isGraphics = (byte & 0x80) != 0

                if isGraphics {
                    // Extract the 6 block bits (arranged as 2 columns x 3 rows)
                    // Bit 0: top-left, Bit 1: top-right
                    // Bit 2: mid-left, Bit 3: mid-right
                    // Bit 4: bot-left, Bit 5: bot-right
                    let blocks = byte & 0x3F

                    for blockRow in 0..<3 {
                        for blockCol in 0..<2 {
                            let bitIndex = blockRow * 2 + blockCol
                            let isOn = (blocks >> bitIndex) & 1 == 1

                            let x = charCol * blockWidth + blockCol
                            let y = charRow * blockHeight + blockRow
                            let bufferIdx = (y * width + x) * 4

                            let rgb = isOn ? greenOn : greenOff
                            rgbaBuffer[bufferIdx] = rgb.r
                            rgbaBuffer[bufferIdx + 1] = rgb.g
                            rgbaBuffer[bufferIdx + 2] = rgb.b
                            rgbaBuffer[bufferIdx + 3] = 255
                        }
                    }
                } else {
                    // Non-graphics character - render as off
                    for blockRow in 0..<3 {
                        for blockCol in 0..<2 {
                            let x = charCol * blockWidth + blockCol
                            let y = charRow * blockHeight + blockRow
                            let bufferIdx = (y * width + x) * 4

                            rgbaBuffer[bufferIdx] = greenOff.r
                            rgbaBuffer[bufferIdx + 1] = greenOff.g
                            rgbaBuffer[bufferIdx + 2] = greenOff.b
                            rgbaBuffer[bufferIdx + 3] = 255
                        }
                    }
                }
            }
        }

        guard let cgImage = ImageHelpers.createCGImage(from: rgbaBuffer, width: width, height: height) else {
            return (nil, .Unknown)
        }

        return (cgImage, .TRS80(model: "Model I/III", resolution: "128x48"))
    }

    // MARK: - CoCo 1/2 Color Palette (MC6847 VDG)
    // Color Set 0 for PMODE 3 - matches BitPast output format
    // Index 0 = background (black), indices 1-3 = foreground colors

    static let cocoPalette: [(r: UInt8, g: UInt8, b: UInt8)] = [
        (0x00, 0x00, 0x00),  // 0: Black (background)
        (0x00, 0xFF, 0x00),  // 1: Green
        (0xFF, 0xFF, 0x00),  // 2: Yellow
        (0x00, 0x00, 0xFF),  // 3: Blue
        (0xFF, 0x00, 0x00),  // 4: Red
        (0xFF, 0xFF, 0xFF),  // 5: Buff (White)
        (0x00, 0xFF, 0xFF),  // 6: Cyan
        (0xFF, 0x00, 0xFF),  // 7: Magenta
        (0xFF, 0x80, 0x00),  // 8: Orange
        (0x00, 0x80, 0x00),  // 9: Dark Green
        (0x00, 0x00, 0x80),  // 10: Dark Blue
        (0x80, 0x00, 0x00),  // 11: Dark Red
        (0x80, 0x80, 0x80),  // 12: Gray
        (0x00, 0x80, 0x80),  // 13: Dark Cyan
        (0x80, 0x00, 0x80),  // 14: Dark Magenta
        (0x80, 0x40, 0x00)   // 15: Brown
    ]

    /// The four colours of PMODE 1 and 3 for codes 00, 01, 10, 11.
    /// On the MC6847 (colour set 0) they are green, yellow, blue and red: BitPast 4.7.2+ writes its
    /// LOADM files that way. Raw screen dumps keep the older black, green, yellow, blue reading
    /// that earlier BitPast versions used.
    static let pmode4ColourHardware: [(r: UInt8, g: UInt8, b: UInt8)] = [
        (0x00, 0xFF, 0x00), (0xFF, 0xFF, 0x00), (0x00, 0x00, 0xFF), (0xFF, 0x00, 0x00)
    ]
    static let pmode4ColourLegacy: [(r: UInt8, g: UInt8, b: UInt8)] = Array(cocoPalette.prefix(4))

    /// Length of the single picture block of a Disk BASIC LOADM file (00, length, address, data,
    /// then FF 00 00 exec), or nil
    static func loadmBlockLength(_ data: Data) -> Int? {
        guard data.count >= 10, data[data.startIndex] == 0x00 else { return nil }
        let length = (Int(data[data.startIndex + 1]) << 8) | Int(data[data.startIndex + 2])
        guard [1024, 3072, 6144, 32000].contains(length),
              data.count >= 5 + length, data.count <= 5 + length + 16 else { return nil }
        return length
    }

    // MARK: - CoCo 3 Color Palette (GIME RGB222)
    // GIME uses 6-bit RGB (2 bits per channel): values 0, 85, 170, 255
    // Full 64-color GIME palette for direct index mapping

    static let gime64Palette: [(r: UInt8, g: UInt8, b: UInt8)] = {
        var palette: [(r: UInt8, g: UInt8, b: UInt8)] = []
        for i in 0..<64 {
            // RGB222 format: RRGGBB (2 bits each)
            let r = UInt8(((i >> 4) & 0x03) * 85)  // 0, 85, 170, 255
            let g = UInt8(((i >> 2) & 0x03) * 85)
            let b = UInt8((i & 0x03) * 85)
            palette.append((r, g, b))
        }
        return palette
    }()

    // CoCo 3 fixed 16-color palette - compatible with BitPast and emulators
    // Uses specific GIME indices for standard color mapping
    // GIME RGB222: index = R*16 + G*4 + B where R,G,B are 0-3
    static let coco3Palette: [(r: UInt8, g: UInt8, b: UInt8)] = [
        gime64Palette[0],   // 0: Black (R0G0B0)
        gime64Palette[63],  // 1: White (R3G3B3)
        gime64Palette[48],  // 2: Red (R3G0B0)
        gime64Palette[12],  // 3: Green (R0G3B0)
        gime64Palette[3],   // 4: Blue (R0G0B3)
        gime64Palette[15],  // 5: Cyan (R0G3B3)
        gime64Palette[51],  // 6: Magenta (R3G0B3)
        gime64Palette[60],  // 7: Yellow (R3G3B0)
        gime64Palette[21],  // 8: Dark Gray (R1G1B1)
        gime64Palette[42],  // 9: Light Gray (R2G2B2)
        gime64Palette[32],  // 10: Dark Red (R2G0B0)
        gime64Palette[8],   // 11: Dark Green (R0G2B0)
        gime64Palette[2],   // 12: Dark Blue (R0G0B2)
        gime64Palette[52],  // 13: Orange (R3G1B0)
        gime64Palette[36],  // 14: Brown (R2G1B0), as BitPast 4.7.2+
        gime64Palette[7]    // 15: Sky Blue (R0G1B3)
    ]

    // MARK: - CoCo PMODE 3 Decoder (128x192, 4 colors)
    // Common format: 6144 bytes
    // Output: 256x192 to correct aspect ratio (CoCo pixels were ~2:1 wide)

    static func decodePMode3(data: Data, hardwareColours: Bool = false) -> (image: CGImage?, type: AppleIIImageType) {
        let outputWidth = 256  // Double horizontal for correct aspect ratio (source is 128)
        let height = 192
        let bytesPerLine = 32  // 128 pixels * 2 bits / 8 = 32 bytes
        let expectedSize = bytesPerLine * height  // 6144 bytes

        guard data.count >= expectedSize else {
            return (nil, .Unknown)
        }

        var rgbaBuffer = [UInt8](repeating: 0, count: outputWidth * height * 4)

        let colours = hardwareColours ? pmode4ColourHardware : pmode4ColourLegacy

        for y in 0..<height {
            for byteX in 0..<bytesPerLine {
                let offset = y * bytesPerLine + byteX
                guard offset < data.count else { continue }

                let byte = data[offset]

                // 4 pixels per byte, 2 bits each
                for pixel in 0..<4 {
                    let shift = (3 - pixel) * 2
                    let colorIndex = Int((byte >> shift) & 0x03)

                    let sourceX = byteX * 4 + pixel
                    let outputX = sourceX * 2  // Double each pixel horizontally

                    let rgb = colours[colorIndex]

                    // Write doubled pixel (2 pixels wide)
                    for dx in 0..<2 {
                        let bufferIdx = (y * outputWidth + outputX + dx) * 4
                        rgbaBuffer[bufferIdx] = rgb.r
                        rgbaBuffer[bufferIdx + 1] = rgb.g
                        rgbaBuffer[bufferIdx + 2] = rgb.b
                        rgbaBuffer[bufferIdx + 3] = 255
                    }
                }
            }
        }

        guard let cgImage = ImageHelpers.createCGImage(from: rgbaBuffer, width: outputWidth, height: height) else {
            return (nil, .Unknown)
        }

        return (cgImage, .TRS80(model: "CoCo", resolution: "128x192, 4 colors"))
    }

    // MARK: - CoCo PMODE 1 Decoder (128x96, 4 colors)
    // 3072 bytes: same pixel encoding as PMODE 3 at half the vertical resolution.
    // Output: 256x192 (each pixel doubled in both directions) to match PMODE 3 output.

    static func decodePMode1(data: Data, hardwareColours: Bool = false) -> (image: CGImage?, type: AppleIIImageType) {
        let outputWidth = 256
        let outputHeight = 192
        let sourceHeight = 96
        let bytesPerLine = 32

        guard data.count >= bytesPerLine * sourceHeight else {
            return (nil, .Unknown)
        }

        var rgbaBuffer = [UInt8](repeating: 0, count: outputWidth * outputHeight * 4)

        for y in 0..<sourceHeight {
            for byteX in 0..<bytesPerLine {
                let byte = data[y * bytesPerLine + byteX]

                for pixel in 0..<4 {
                    let shift = (3 - pixel) * 2
                    let rgb = (hardwareColours ? pmode4ColourHardware : pmode4ColourLegacy)[Int((byte >> shift) & 0x03)]
                    let outputX = (byteX * 4 + pixel) * 2

                    for dy in 0..<2 {
                        for dx in 0..<2 {
                            let bufferIdx = ((y * 2 + dy) * outputWidth + outputX + dx) * 4
                            rgbaBuffer[bufferIdx] = rgb.r
                            rgbaBuffer[bufferIdx + 1] = rgb.g
                            rgbaBuffer[bufferIdx + 2] = rgb.b
                            rgbaBuffer[bufferIdx + 3] = 255
                        }
                    }
                }
            }
        }

        guard let cgImage = ImageHelpers.createCGImage(from: rgbaBuffer, width: outputWidth, height: outputHeight) else {
            return (nil, .Unknown)
        }

        return (cgImage, .TRS80(model: "CoCo", resolution: "128x96, 4 colors"))
    }

    // MARK: - CoCo PMODE 4 Decoder (256x192, 2 colors with artifacts)
    // Common format: 6144 bytes

    static func decodePMode4(data: Data) -> (image: CGImage?, type: AppleIIImageType) {
        let width = 256
        let height = 192
        let bytesPerLine = 32  // 256 pixels / 8 = 32 bytes
        let expectedSize = bytesPerLine * height  // 6144 bytes

        guard data.count >= expectedSize else {
            return (nil, .Unknown)
        }

        var rgbaBuffer = [UInt8](repeating: 0, count: width * height * 4)

        // Simple 2-color mode (green on black or white on black)
        let colorOn: (r: UInt8, g: UInt8, b: UInt8) = (0x00, 0xFF, 0x00)
        let colorOff: (r: UInt8, g: UInt8, b: UInt8) = (0x00, 0x00, 0x00)

        for y in 0..<height {
            for byteX in 0..<bytesPerLine {
                let offset = y * bytesPerLine + byteX
                guard offset < data.count else { continue }

                let byte = data[offset]

                // 8 pixels per byte
                for bit in 0..<8 {
                    let pixel = (byte >> (7 - bit)) & 1
                    let x = byteX * 8 + bit
                    let bufferIdx = (y * width + x) * 4

                    let rgb = pixel == 1 ? colorOn : colorOff
                    rgbaBuffer[bufferIdx] = rgb.r
                    rgbaBuffer[bufferIdx + 1] = rgb.g
                    rgbaBuffer[bufferIdx + 2] = rgb.b
                    rgbaBuffer[bufferIdx + 3] = 255
                }
            }
        }

        guard let cgImage = ImageHelpers.createCGImage(from: rgbaBuffer, width: width, height: height) else {
            return (nil, .Unknown)
        }

        return (cgImage, .TRS80(model: "CoCo", resolution: "256x192, 2 colors"))
    }

    // Simulates the NTSC artifact coloring

    /// Size of a raw CoCo 3 320-wide picture: whole 160-byte rows (150 to 200 of them), with or
    /// without a 16-byte palette. Other files in the 24000-33000 byte range (a 32768-byte Apple IIgs
    /// .PIC, for one) are not CoCo 3 pictures.
    static func isCoCo3Size(_ size: Int) -> Bool {
        let pixelBytes = size % 160 == 16 ? size - 16 : size
        return pixelBytes % 160 == 0 && (150...200).contains(pixelBytes / 160)
    }

    // MARK: - CoCo 3 320x200 16-color mode
    // Screen memory: 32000 bytes (4 bits per pixel)
    // Some formats include a 16-byte palette header with GIME register values

    static func decodeCoCo3_320(data: Data) -> (image: CGImage?, type: AppleIIImageType) {
        let width = 320
        let bytesPerLine = 160  // 320 pixels * 4 bits / 8 = 160 bytes (32000 bytes for 320x200 @ 4bpp)

        // Accept files >= 24000 bytes (some CoCo 3 images are 320x150 to 320x200)
        guard data.count >= 24000 else {
            return (nil, .Unknown)
        }

        // Determine if file has embedded palette header
        // Format with palette: 16 bytes palette + 32000 bytes pixel data = 32016 bytes
        // Format without palette: 32000 bytes pixel data
        var pixelDataOffset = 0
        var palette = coco3Palette  // Default palette matching BitPast's coco3Fixed16

        // Check for embedded palette at START of file (32016 bytes = 16 palette + 32000 pixels)
        if data.count == 32016 {
            var validPalette = true
            for i in 0..<16 {
                if data[i] > 63 {
                    validPalette = false
                    break
                }
            }
            if validPalette {
                var embeddedPalette: [(r: UInt8, g: UInt8, b: UInt8)] = []
                for i in 0..<16 {
                    let gimeIndex = Int(data[i])
                    embeddedPalette.append(gime64Palette[gimeIndex])
                }
                palette = embeddedPalette
                pixelDataOffset = 16
            }
        }

        // Check for embedded palette at END of file (32016 bytes = 32000 pixels + 16 palette)
        if pixelDataOffset == 0 && data.count == 32016 {
            let paletteOffset = 32000
            var validPalette = true
            for i in 0..<16 {
                if data[paletteOffset + i] > 63 {
                    validPalette = false
                    break
                }
            }
            if validPalette {
                var embeddedPalette: [(r: UInt8, g: UInt8, b: UInt8)] = []
                for i in 0..<16 {
                    let gimeIndex = Int(data[paletteOffset + i])
                    embeddedPalette.append(gime64Palette[gimeIndex])
                }
                palette = embeddedPalette
                // pixelDataOffset stays 0, but we limit height to 200 rows (32000 bytes)
            }
        }

        // Calculate height from available pixel data (max 200 rows)
        let availablePixelBytes = data.count - pixelDataOffset
        let height = min(200, availablePixelBytes / bytesPerLine)

        var rgbaBuffer = [UInt8](repeating: 0, count: width * height * 4)

        for y in 0..<height {
            for byteX in 0..<bytesPerLine {
                let offset = pixelDataOffset + y * bytesPerLine + byteX
                guard offset < data.count else { continue }

                let byte = data[offset]

                // 2 pixels per byte, 4 bits each (high nibble first)
                let pixel1 = Int((byte >> 4) & 0x0F)
                let pixel2 = Int(byte & 0x0F)

                let x = byteX * 2

                // First pixel
                let bufferIdx1 = (y * width + x) * 4
                let rgb1 = palette[pixel1]
                rgbaBuffer[bufferIdx1] = rgb1.r
                rgbaBuffer[bufferIdx1 + 1] = rgb1.g
                rgbaBuffer[bufferIdx1 + 2] = rgb1.b
                rgbaBuffer[bufferIdx1 + 3] = 255

                // Second pixel
                if x + 1 < width {
                    let bufferIdx2 = (y * width + x + 1) * 4
                    let rgb2 = palette[pixel2]
                    rgbaBuffer[bufferIdx2] = rgb2.r
                    rgbaBuffer[bufferIdx2 + 1] = rgb2.g
                    rgbaBuffer[bufferIdx2 + 2] = rgb2.b
                    rgbaBuffer[bufferIdx2 + 3] = 255
                }
            }
        }

        guard let cgImage = ImageHelpers.createCGImage(from: rgbaBuffer, width: width, height: height) else {
            return (nil, .Unknown)
        }

        return (cgImage, .TRS80(model: "CoCo 3", resolution: "320x\(height), 16 colors"))
    }

    // MARK: - CoCo 3 640x200 4-color mode
    // Screen memory: 32000 bytes (2 bits per pixel)

    static func decodeCoCo3_640(data: Data) -> (image: CGImage?, type: AppleIIImageType) {
        let width = 640
        let height = 200
        let bytesPerLine = 160  // 640 pixels * 2 bits / 8 = 160 bytes
        let expectedSize = bytesPerLine * height  // 32000 bytes

        guard data.count >= expectedSize else {
            return (nil, .Unknown)
        }

        var rgbaBuffer = [UInt8](repeating: 0, count: width * height * 4)

        // CoCo 3 640x200 uses first 4 colors from the 16-color palette
        // Must match BitPast: Black, White, Red, Green (indices 0, 1, 2, 3)
        let colorSet = [0, 1, 2, 3]

        for y in 0..<height {
            for byteX in 0..<bytesPerLine {
                let offset = y * bytesPerLine + byteX
                guard offset < data.count else { continue }

                let byte = data[offset]

                // 4 pixels per byte, 2 bits each
                for pixel in 0..<4 {
                    let shift = (3 - pixel) * 2
                    let colorIndex = Int((byte >> shift) & 0x03)
                    let color = colorSet[colorIndex]

                    let x = byteX * 4 + pixel
                    let bufferIdx = (y * width + x) * 4

                    let rgb = coco3Palette[color]
                    rgbaBuffer[bufferIdx] = rgb.r
                    rgbaBuffer[bufferIdx + 1] = rgb.g
                    rgbaBuffer[bufferIdx + 2] = rgb.b
                    rgbaBuffer[bufferIdx + 3] = 255
                }
            }
        }

        guard let cgImage = ImageHelpers.createCGImage(from: rgbaBuffer, width: width, height: height) else {
            return (nil, .Unknown)
        }

        return (cgImage, .TRS80(model: "CoCo 3", resolution: "640x200, 4 colors"))
    }

    // MARK: - Auto-detect PMODE 3 vs PMODE 4

    /// True if 6144 bytes look like PMODE 3 (128x192, 2 bits per pixel) rather than PMODE 4 (256x192, 1 bit).
    ///
    /// Read as single bits, a PMODE 4 picture looks the same at every bit position, so two bits of
    /// one 2-bit pixel (positions 2k, 2k+1) agree as often as two bits across pixels (2k+1, 2k+2).
    /// PMODE 3 breaks that symmetry. Colour set 0's yellow (01) and blue (10) make neighbouring bits
    /// disagree along a row but not down a column, while PMODE 4 dither patterns look alike both
    /// ways. The thresholds were set on 555 BitPast pictures (old and new colour mapping, PMODE 3 in
    /// both colour sets and PMODE 4, every dither), of which 98% come out right; nearly solid
    /// pictures, which could be either, are taken as PMODE 4.
    private static func detectPMode(data: Data) -> Bool {
        let bytesPerRow = 32
        let rows = min(data.count, 6144) / bytesPerRow
        guard rows > 1 else { return false }
        let bytes = [UInt8](data.prefix(rows * bytesPerRow))

        var within = 0, across = 0, vertical = 0, ones = 0
        for row in 0..<rows {
            var previousBit = -1
            for column in 0..<bytesPerRow {
                let byte = Int(bytes[row * bytesPerRow + column])
                ones += byte.nonzeroBitCount
                if row > 0 {
                    vertical += 8 - (byte ^ Int(bytes[(row - 1) * bytesPerRow + column])).nonzeroBitCount
                }
                for bit in 0..<8 {
                    let value = (byte >> (7 - bit)) & 1
                    if previousBit >= 0 && value == previousBit {
                        if bit % 2 == 1 { within += 1 } else { across += 1 }
                    }
                    previousBit = value
                }
            }
        }

        let withinPairs = Double(rows * 128)
        let acrossPairs = Double(rows * 127)
        let verticalPairs = Double((rows - 1) * 256)
        let horizontalAgree = Double(within + across) / (withinPairs + acrossPairs)
        let disagreement = 1 - horizontalAgree
        guard disagreement >= 0.002 else { return false }   // (nearly) solid

        // Agreement beyond what the share of ones would give by chance
        let p = Double(ones) / Double(rows * 256)
        let chance = p * p + (1 - p) * (1 - p)
        let scale = max(1e-9, 1 - chance)
        let horizontal = (horizontalAgree - chance) / scale
        let verticalKappa = (Double(vertical) / verticalPairs - chance) / scale

        let phase = Double(within) / withinPairs - Double(across) / acrossPairs
        return abs(phase) > 0.008 || abs(phase) / disagreement > 0.2
            || (horizontal < 0.1 && verticalKappa - horizontal > 0.3)
    }

    // MARK: - Auto-detect CoCo 3 mode (320x200 16-color vs 640x200 4-color)

    /// True if 32000 bytes look like 640x200 (2 bits per pixel) rather than 320x200 (4 bits).
    ///
    /// In 640x200 the two halves of a nibble are neighbouring pixels, so over the whole picture
    /// both halves hold the four values equally often. In 320x200 they are the high and low bits
    /// of a color number, and the colors a picture uses hardly ever balance out that way.
    /// The threshold was set on 3,320 files from BitPast's converter (166 pictures, both modes,
    /// every dither), of which 98% come out right in either mode. A picture in one of the colors
    /// 0, 5, 10 or 15 only could be either and is taken as 640x200.
    private static func detectCoCo3Mode(data: Data) -> Bool {
        var high = [Int](repeating: 0, count: 4)
        var low = [Int](repeating: 0, count: 4)
        for byte in data.prefix(32000) {
            high[Int(byte >> 6)] += 1
            low[Int(byte >> 4) & 3] += 1
            high[Int(byte >> 2) & 3] += 1
            low[Int(byte) & 3] += 1
        }
        let total = high.reduce(0, +)
        guard total > 0 else { return false }
        // Share of pixels that would have to change for both halves to match
        let difference = zip(high, low).reduce(0) { $0 + abs($1.0 - $1.1) } / 2
        return Double(difference) / Double(total) <= 0.045
    }

    // MARK: - Auto-detect TRS-80 format

    static func decode(data: Data, filename: String? = nil, hardwareColours: Bool = false) -> (image: CGImage?, type: AppleIIImageType) {
        // Files saved from Disk BASIC carry a 5-byte preamble (00, length, load address) and a
        // 5-byte postamble; the picture is the block in between. Such files show the MC6847's own
        // four colours in PMODE 1/3 (BitPast 4.7.2+ writes them so).
        if let blockLength = loadmBlockLength(data) {
            let start = data.startIndex + 5
            return decode(data: data.subdata(in: start..<(start + blockLength)), filename: filename, hardwareColours: true)
        }

        let dataSize = data.count

        // Try to determine format by file extension
        let ext = ImageHelpers.fileExtension(of: filename)

        if (ext == "bin" || ext == "cas") && dataSize == 1024 {
            return decodeBlockGraphics(data: data)
        } else if (ext == "max" || ext == "pic" || ext == "pix") && dataSize == 6144 {
            // CoCo PMODE graphics - auto-detect mode
            if detectPMode(data: data) {
                return decodePMode3(data: data, hardwareColours: hardwareColours)
            } else {
                return decodePMode4(data: data)
            }
        } else if (ext == "cm3" || ext == "pi3" || ext == "mg3") && dataSize >= 24000 {
            // CoCo 3 graphics - check for 640x200 vs 320x200
            if dataSize == 32000 && detectCoCo3Mode(data: data) {
                return decodeCoCo3_640(data: data)
            }
            return decodeCoCo3_320(data: data)
        }

        // Auto-detect by size
        if dataSize == 1024 {
            // TRS-80 Model I/III block graphics
            return decodeBlockGraphics(data: data)
        } else if dataSize == 6144 {
            // CoCo PMODE 3 or PMODE 4 - both are 6144 bytes
            // Auto-detect based on content analysis
            if detectPMode(data: data) {
                return decodePMode3(data: data, hardwareColours: hardwareColours)
            } else {
                return decodePMode4(data: data)
            }
        } else if dataSize == 3072 {
            // CoCo PMODE 1 (128x96, 4 colors). PMODE 2 (128x192, 2 colors) has the same
            // size and cannot be told apart; PMODE 1 is assumed, as PMODE 3 is for 6144 bytes.
            return decodePMode1(data: data, hardwareColours: hardwareColours)
        } else if isCoCo3Size(dataSize) {
            // CoCo 3 modes - check for 640x200 vs 320x200
            if dataSize == 32000 && detectCoCo3Mode(data: data) {
                return decodeCoCo3_640(data: data)
            }
            return decodeCoCo3_320(data: data)
        }

        return (nil, .Unknown)
    }
}
