import AppKit
import CoreGraphics

enum EnterpriseDBlueprintProcessor {
    private static let inkThreshold: UInt8 = 245
    private static let padding = 16

    /// Trims footer emblem/copyright and exterior whitespace so the hull drawing is centered in the panel.
    static func displayImage(from url: URL) -> NSImage? {
        guard let source = NSImage(contentsOf: url),
              let cgImage = source.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cropped = cropHullDrawing(from: cgImage) else {
            return NSImage(contentsOf: url)
        }
        let size = NSSize(width: cropped.width, height: cropped.height)
        let image = NSImage(cgImage: cropped, size: size)
        image.size = size
        return image
    }

    private static func cropHullDrawing(from image: CGImage) -> CGImage? {
        guard let bytes = pixelBytes(from: image) else { return nil }

        let width = image.width
        let height = image.height
        let bytesPerRow = image.bytesPerRow
        let bytesPerPixel = image.bitsPerPixel / 8
        guard bytesPerPixel >= 3 else { return nil }

        var minX = width
        var minY = height
        var maxX = 0
        var maxY = 0

        for y in 0..<height {
            for x in 0..<width where isInk(atX: x, y: y, bytes: bytes, bytesPerRow: bytesPerRow, bytesPerPixel: bytesPerPixel) {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }

        guard minX < maxX, minY < maxY else { return nil }

        let footerTop = footerBoundaryRow(
            width: width,
            height: height,
            bytes: bytes,
            bytesPerRow: bytesPerRow,
            bytesPerPixel: bytesPerPixel,
            hullMaxY: maxY
        )
        maxY = min(maxY, footerTop)

        minX = max(0, minX - padding)
        minY = max(0, minY - padding)
        maxX = min(width - 1, maxX + padding)
        maxY = min(height - 1, maxY + padding)

        let cropRect = CGRect(
            x: minX,
            y: minY,
            width: maxX - minX + 1,
            height: maxY - minY + 1
        )
        return image.cropping(to: cropRect)
    }

    /// Footer emblem and copyright sit in a separate band below the hull drawing.
    private static func footerBoundaryRow(
        width: Int,
        height: Int,
        bytes: [UInt8],
        bytesPerRow: Int,
        bytesPerPixel: Int,
        hullMaxY: Int
    ) -> Int {
        let substantialInk = width / 18
        let sparseInk = width / 80
        let gapRowsRequired = 90
        var lastHullRow = 0
        var sparseStreak = 0

        for y in 0...hullMaxY {
            let count = inkCount(
                row: y,
                width: width,
                bytes: bytes,
                bytesPerRow: bytesPerRow,
                bytesPerPixel: bytesPerPixel
            )

            if count > substantialInk {
                lastHullRow = y
                sparseStreak = 0
            } else if count < sparseInk {
                sparseStreak += 1
                if sparseStreak >= gapRowsRequired, lastHullRow > height / 8 {
                    return min(hullMaxY, lastHullRow + padding)
                }
            } else {
                sparseStreak = 0
            }
        }

        return min(hullMaxY, lastHullRow + padding)
    }

    private static func inkCount(
        row y: Int,
        width: Int,
        bytes: [UInt8],
        bytesPerRow: Int,
        bytesPerPixel: Int
    ) -> Int {
        var count = 0
        for x in 0..<width where isInk(atX: x, y: y, bytes: bytes, bytesPerRow: bytesPerRow, bytesPerPixel: bytesPerPixel) {
            count += 1
        }
        return count
    }

    private static func pixelBytes(from image: CGImage) -> [UInt8]? {
        guard let data = image.dataProvider?.data as Data? else { return nil }
        return [UInt8](data)
    }

    private static func isInk(
        atX x: Int,
        y: Int,
        bytes: [UInt8],
        bytesPerRow: Int,
        bytesPerPixel: Int
    ) -> Bool {
        let offset = y * bytesPerRow + x * bytesPerPixel
        guard offset + 2 < bytes.count else { return false }
        let red = bytes[offset]
        let green = bytes[offset + 1]
        let blue = bytes[offset + 2]
        return red < inkThreshold || green < inkThreshold || blue < inkThreshold
    }
}