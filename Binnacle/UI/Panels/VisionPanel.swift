import AVFoundation
import SwiftUI

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) { view.setNeedsLayout() }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        /// The sensor's own "up" is landscape right.
        private static let rotations: [UIInterfaceOrientation: CGFloat] = [
            .portrait: 90, .landscapeRight: 0, .landscapeLeft: 180, .portraitUpsideDown: 270,
        ]

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let orientation = window?.windowScene?.interfaceOrientation,
                let angle = Self.rotations[orientation],
                let connection = preview.connection,
                connection.isVideoRotationAngleSupported(angle)
            else { return }
            connection.videoRotationAngle = angle
        }
    }
}

struct VisionPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        PanelScroll {
            PanelHeader(title: "Road Vision") {
                if app.vision.active {
                    Button("Stop") { app.vision.stop() }
                        .font(.headline)
                        .frame(minHeight: 44)
                }
            }
            switch app.vision.state {
            case .running, .starting:
                GeometryReader { area in
                    ZStack {
                        CameraPreview(session: app.vision.session)
                        ForEach(app.vision.sightings) { sighting in
                            let box = frame(sighting.box, in: area.size)
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(Theme.accent, lineWidth: 2.5)
                                .frame(width: box.width, height: box.height)
                                .overlay(alignment: .topLeading) {
                                    Text(
                                        "\(name(of: sighting)), \(app.units.distanceText(sighting.ahead))"
                                    )
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.accent, in: .rect(cornerRadius: 5))
                                    .fixedSize()
                                    .offset(y: -22)
                                }.position(x: box.midX, y: box.midY)
                        }
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .background(.black)
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                Text(app.vision.sightings.isEmpty ? "Nothing recognised yet" : "Tracking \(app.vision.sightings.count)")
                    .font(.headline)
            case .denied:
                note("Camera access is off", "Turn it on for Binnacle in Settings.", "Open Settings") {
                    UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                }
            case .unavailable: note("No camera here", "This device doesn’t have a usable rear camera.", nil) {}
            case .off:
                note(
                    "See what’s ahead",
                    "Mount this device facing the road. It spots vehicles, people, bikes and traffic lights and draws them around your car.",
                    "Start camera"
                ) { app.vision.start() }
            }
            DashcamCard()
            if app.sender.linked {
                Label(
                    "Everything it sees is also drawn on your linked dashboard.",
                    systemImage: "dot.radiowaves.left.and.right"
                )
                .font(.subheadline)
                .card(14)
            }
            Text(
                "This is a visual extra, not a safety system. It misses things and its distances are rough. Never rely on it. Video stays on this device, and is only recorded while the dashcam is on."
            )
            .font(.footnote)
            .foregroundStyle(Theme.dim)
        }
    }

    private func name(of sighting: Sighting) -> String {
        guard let colour = sighting.colour else { return sighting.kind.rawValue.capitalized }
        return "\(colour.rawValue.capitalized) light"
    }

    /// The preview is letterboxed, so boxes have to land on the picture rather than the whole view.
    private func frame(_ box: CGRect, in area: CGSize) -> CGRect {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let isPortrait = scenes.first?.interfaceOrientation.isPortrait ?? false
        let aspect = isPortrait ? 9.0 / 16 : 16.0 / 9
        let width = min(area.width, area.height * aspect)
        let height = width / aspect
        return .init(
            x: (area.width - width) / 2 + box.minX * width,
            y: (area.height - height) / 2 + box.minY * height,
            width: box.width * width,
            height: box.height * height
        )
    }

    private func note(
        _ title: String,
        _ detail: String,
        _ button: String?,
        _ action: @escaping () -> Void
    ) -> some View {
        EmptyNote(symbol: "eye", title: title, detail: detail, button: button, action: action)
            .background(Theme.panel, in: .rect(cornerRadius: 22, style: .continuous))
    }
}
