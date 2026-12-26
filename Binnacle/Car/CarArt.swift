import UIKit

/// Draws the pictures wrapped around the car and its surroundings.
enum CarArt {
    static let tyreBlack = UIColor(white: 0.035, alpha: 1)

    /// Always RGBA8. UIKit's own renderer may hand back a compact grey format, and SceneKit aborts on those.
    static func image(width: Int, height: Int, draw: (CGContext) -> Void) -> UIImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        // Origin at the top left, as in UIKit.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        draw(context)
        return UIImage(cgImage: context.makeImage()!)
    }

    /// Photo-studio reflections: a bright overhead softbox, two strip lights, a darker floor.
    static func studio(night: Bool) -> UIImage {
        image(width: 1024, height: 512) { context in
            let greys = night ? [0.62, 0.40, 0.24, 0.10] : [0.98, 0.80, 0.62, 0.40]
            let gradient = CGGradient(
                colorsSpace: nil,
                colors: greys.map { UIColor(white: $0, alpha: 1).cgColor } as CFArray,
                locations: [0, 0.45, 0.52, 1]
            )!
            context.drawLinearGradient(gradient, start: .zero, end: .init(x: 0, y: 512), options: [])

            context.setShadow(offset: .zero, blur: 26, color: UIColor.white.cgColor)
            context.setFillColor(UIColor.white.cgColor)
            context.fill(.init(x: 0, y: 26, width: 1024, height: night ? 40 : 66))
            for x in [150.0, 660] { context.fill(.init(x: x, y: 150, width: 210, height: night ? 14 : 26)) }
        }
    }

    /// The soft shadow under the car: a wide ambient pool with a darker contact patch.
    static func shadow() -> UIImage {
        image(width: 256, height: 512) { context in
            // The shape itself is drawn off the canvas, so only its blurred shadow lands on it.
            let away = 600.0
            for (inset, blur, strength) in [(84.0, 60.0, 0.45), (78, 26, 0.35)] {
                context.saveGState()
                context.setShadow(
                    offset: .init(width: 0, height: -away),
                    blur: blur,
                    color: UIColor(white: 0, alpha: strength).cgColor
                )
                context.setFillColor(UIColor.black.cgColor)
                let footprint = CGRect(
                    x: inset,
                    y: inset + 14 - away,
                    width: 256 - inset * 2,
                    height: 512 - inset * 2 - 28
                )
                context.addPath(UIBezierPath(roundedRect: footprint, cornerRadius: 40).cgPath)
                context.fillPath()
                context.restoreGState()
            }
        }
    }

    /// Fades the road into the page at both ends and along the kerbs.
    static func roadFade() -> UIImage {
        func ramp(_ value: Double) -> Double { min(1, max(0, value)) }

        return image(width: 128, height: 512) { context in
            for y in 0..<512 {
                let down = Double(y) / 511
                let far = ramp((down - 0.22) / 0.36)
                let near = ramp((1 - down) / 0.12)
                for x in stride(from: 0, to: 128, by: 2) {
                    let fromCentre = abs(Double(x) - 63) / 63
                    let side = ramp((1 - fromCentre) / 0.26)
                    let opacity = far * near * side * side * (3 - 2 * side)
                    context.setFillColor(UIColor(white: 1, alpha: opacity).cgColor)
                    context.fill(.init(x: x, y: y, width: 2, height: 1))
                }
            }
        }
    }
}

extension CGContext {
    func fillAll(_ color: UIColor, width: Double, height: Double) {
        setFillColor(color.cgColor)
        fill(.init(x: 0, y: 0, width: width, height: height))
    }
}

extension UIColor {
    /// Six hex digits, "RRGGBB".
    convenience init(hex: String) {
        self.init(rgb: UInt32(hex, radix: 16) ?? 0xF2F3F1)
    }

    convenience init(rgb: UInt32) {
        self.init(
            red: Double(rgb >> 16 & 255) / 255,
            green: Double(rgb >> 8 & 255) / 255,
            blue: Double(rgb & 255) / 255,
            alpha: 1
        )
    }
}
