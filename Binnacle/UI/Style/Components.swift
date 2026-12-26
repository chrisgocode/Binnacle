import SwiftUI

extension View {
    /// The standard raised panel.
    func card(_ padding: CGFloat = 18) -> some View {
        self.padding(padding).background(Theme.panel, in: .rect(cornerRadius: 22, style: .continuous))
    }

    /// A panel that sits over the map.
    func floating(_ radius: CGFloat = 20) -> some View {
        // The shape casts the shadow, not the view: over a moving map that spares a blur in every frame.
        background(
            Theme.panel.shadow(.drop(color: .black.opacity(0.16), radius: 12, y: 4)),
            in: .rect(cornerRadius: radius, style: .continuous)
        )
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct BigButton: ButtonStyle {
    var filled = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline)
            .foregroundStyle(filled ? Color.white : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 14)
            .background(filled ? Theme.accent : Theme.raised, in: .rect(cornerRadius: 16, style: .continuous))
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
    }
}

struct RoundButton: View {
    var symbol: String, label: String, on = false, size: CGFloat = 48
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(on ? .white : Theme.ink)
                .frame(width: size, height: size)
                .background(
                    (on ? Theme.accent : Theme.panel).shadow(.drop(color: .black.opacity(0.14), radius: 8, y: 3)),
                    in: .circle
                )
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct PanelHeader<Trailing: View>: View {
    @Environment(AppModel.self) private var app
    var title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            if app.panel.tab == .more, app.panel != .more {
                RoundButton(symbol: "chevron.left", label: "Back to More") { app.panel = .more }
            }
            Text(title)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }.frame(minHeight: 48)
    }
}

extension PanelHeader where Trailing == EmptyView { init(title: String) { self.init(title: title) { EmptyView() } } }

struct PanelScroll<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var keyboard: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(20)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Theme.ground)
        .scrollDismissesKeyboard(.interactively)
        // The dashboard frame ignores the keyboard so the speed never jumps; panels make room for it themselves.
        .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: max(0, keyboard - 80)) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) {
            notification in
            keyboard = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.height ?? 0
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboard = 0
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil,
                        from: nil,
                        for: nil
                    )
                }
            }
        }
    }
}

struct Stat: View {
    var label: String
    var value: String
    var unit = ""
    var size: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(Theme.dim)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.dial(size))
                    .foregroundStyle(Theme.ink)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.footnote)
                        .foregroundStyle(Theme.dim)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct EmptyNote: View {
    var symbol: String, title: String, detail: String, button: String? = nil, action: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Theme.dim)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(detail)
                .font(.callout)
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if let button {
                Button(button, action: action)
                    .buttonStyle(BigButton())
                    .frame(maxWidth: 260)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 20)
    }
}
