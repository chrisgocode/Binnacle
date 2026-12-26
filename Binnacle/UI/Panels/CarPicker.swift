import SwiftUI

struct CarPicker: View {
    @Environment(AppModel.self) private var app
    static let paints: [(name: String, hex: String)] = [
        ("Chalk", "F2F3F1"), ("Silver", "AEB4B8"), ("Graphite", "3A3F43"), ("Black", "0E0F10"), ("Red", "B3131B"),
        ("Orange", "E2541B"), ("Yellow", "E9B21A"), ("Green", "1F4D3A"), ("Blue", "1D4F91"), ("Sand", "B9A88A"),
    ]

    var body: some View {
        @Bindable var settings = app.settings
        VStack(spacing: 16) {
            Picker("Body style", selection: $settings.prefs.body) {
                ForEach(BodyStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            LazyVGrid(columns: [.init(.adaptive(minimum: 46))], spacing: 8) {
                ForEach(Self.paints, id: \.hex) { paint in
                    Button {
                        settings.prefs.paint = paint.hex
                    } label: {
                        Circle()
                            .fill(Color(uiColor: UIColor(hex: paint.hex)))
                            .overlay(Circle().strokeBorder(Theme.dim.opacity(0.4)))
                            .padding(5)
                            .overlay(
                                Circle().strokeBorder(
                                    settings.prefs.paint == paint.hex ? Theme.accent : .clear,
                                    lineWidth: 3
                                )
                            )
                            .frame(width: 46, height: 46)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(paint.name)
                    .accessibilityAddTraits(settings.prefs.paint == paint.hex ? .isSelected : [])
                }
            }
        }
    }
}
