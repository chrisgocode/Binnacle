import SwiftUI

struct Artwork: View {
    var track: Track?
    var size: CGFloat

    var body: some View {
        Group {
            if let art = track?.art {
                Image(uiImage: art)
                    .resizable()
                    .scaledToFill()
            } else if let url = track?.artURL {
                AsyncImage(url: url) {
                    $0.resizable().scaledToFill()
                } placeholder: {
                    sleeve
                }
            } else {
                sleeve
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.12, style: .continuous))
        .accessibilityHidden(true)
    }

    /// Blank sleeve: record grooves tinted from the title, so tracks without art still look distinct.
    private var sleeve: some View {
        Canvas { context, size in
            let base = track == nil ? Theme.raised : Color(hue: hue, saturation: 0.45, brightness: 0.42)
            let groove =
                track == nil ? Theme.line : Color(hue: hue, saturation: 0.35, brightness: 0.85).opacity(0.55)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))

            let centre = CGPoint(x: size.width * 0.72, y: size.height * 0.72)
            for ring in 1..<9 {
                let radius = size.width * 0.09 * Double(ring)
                let bounds = CGRect(
                    x: centre.x - radius,
                    y: centre.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
                context.stroke(Path(ellipseIn: bounds), with: .color(groove), lineWidth: size.width * 0.018)
            }
        }
    }

    /// The same title always gives the same colour. `hashValue` wouldn't: it changes on every launch.
    private var hue: Double {
        let sum = (track?.title ?? "").unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 360 }
        return Double(sum) / 360
    }
}
