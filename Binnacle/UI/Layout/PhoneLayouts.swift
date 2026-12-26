import SwiftUI

struct PhonePortrait: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            PanelHost(compact: true)
            if app.panel != .web {
                HStack(spacing: 14) {
                    SpeedReadout(size: 50).frame(minWidth: 84)
                    LimitSign(size: 44)
                    if app.panel == .map {
                        MiniPlayer(small: true)
                    } else {
                        Spacer(minLength: 0)
                        if app.nav.active { ManeuverCard(small: true) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 4)
                .frame(minHeight: 84)
            }
            HStack(spacing: 4) { ForEach(PanelTab.allCases) { TabButton(tab: $0) } }.padding(.horizontal, 8)
        }.ignoresSafeArea(.keyboard)
    }
}

struct PhoneLandscape: View {
    @Environment(AppModel.self) private var app
    var width: CGFloat

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 6) {
                HStack {
                    SpeedReadout(size: 62).frame(maxWidth: .infinity)
                    LimitSign(size: 44)
                }
                if app.panel != .map, app.nav.active { ManeuverCard(small: true) }
                Stage().frame(maxHeight: .infinity)
                MiniPlayer(small: true)
            }
            .frame(width: width * 0.31)
            .padding(.vertical, 10)
            PanelHost(compact: false, short: true)
                .clipShape(.rect(cornerRadius: 24, style: .continuous))
                .padding(.vertical, 8)
            VStack(spacing: 6) { ForEach(PanelTab.allCases) { TabButton(tab: $0) } }.frame(width: 64)
        }.ignoresSafeArea(.keyboard)
    }
}
