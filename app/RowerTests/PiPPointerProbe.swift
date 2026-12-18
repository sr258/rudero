#if os(iOS) && DEBUG
import CoreGraphics
import RowerKit
import SwiftUI
@testable import Rower

/// Test helper: counts the pixels of a rendered PiP frame that differ from the background in the
/// level pointer's rectangle (S11a).
enum PiPPointerProbe {
    /// The pointer's rectangle in points (regular variant): the label's x-range left of the track at the
    /// right edge, `pointerCenterY` ± 8 pt, derived from the layout constants.
    static func pointerRect(_ level: PiPLevel) -> CGRect {
        let size = PiPContentView.size()
        let right = size.width - PiPContentView.levelTrailing - PiPContentView.pointerTrailing
        let left = size.width - PiPContentView.levelTrailing - PiPContentView.levelColumnWidth
        let center = PiPContentView.margin + level.pointerCenterY(trackHeight: PiPContentView.trackHeight)
        let half = PiPLevel.pointerHeight / 2
        return CGRect(x: left, y: center - half, width: right - left, height: 2 * half)
    }

    /// Pixels in `rect` (points, from the top) that differ from the PiP background by more than 0.25 in
    /// any channel. `nil` when the rectangle lies outside the image.
    static func differingPixels(in image: CGImage, rect: CGRect, scale: CGFloat, scheme: ColorScheme) -> Int? {
        let pixels = Pixels(image)
        let xs = Int(rect.minX * scale)..<Int(rect.maxX * scale)
        let ys = Int(rect.minY * scale)..<Int(rect.maxY * scale)
        guard xs.lowerBound >= 0, ys.lowerBound >= 0, xs.upperBound <= pixels.width,
              ys.upperBound <= pixels.height else { return nil }
        let background: Double = scheme == .dark ? 0.07 : 1
        var count = 0
        for y in ys {
            for x in xs where pixels.differs(x: x, y: y, from: background) { count += 1 }
        }
        return count
    }

    /// The pointer pixels of a regular-variant frame; `nil` without a level.
    static func pointerPixels(in image: CGImage, level: PiPLevel?, scale: CGFloat, scheme: ColorScheme) -> Int? {
        guard let level else { return nil }
        return differingPixels(in: image, rect: pointerRect(level), scale: scale, scheme: scheme)
    }
}

/// RGBA copy of a rendered image.
private struct Pixels {
    let width: Int
    let height: Int
    private var data: [UInt8]

    init(_ image: CGImage) {
        width = image.width
        height = image.height
        data = [UInt8](repeating: 0, count: width * height * 4)
        data.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// `y` from the top. True if any channel differs from the grey background by more than 0.25.
    func differs(x: Int, y: Int, from background: Double) -> Bool {
        let i = (y * width + x) * 4
        return (0..<3).contains { abs(Double(data[i + $0]) / 255 - background) > 0.25 }
    }
}
#endif
