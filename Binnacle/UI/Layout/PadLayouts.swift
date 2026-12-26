import SwiftUI

struct PadLandscape: View {
    var width: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Cluster().frame(width: min(430, max(300, width * 0.32)))
                PanelHost(compact: false)
                    .clipShape(.rect(cornerRadius: 28, style: .continuous))
                    .padding([.top, .trailing], 10)
            }
            Dock()
        }.ignoresSafeArea(.keyboard)
    }
}

struct PadPortrait: View {
    var height: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                VStack(spacing: 12) {
                    StatusRow()
                    HStack {
                        SpeedReadout(size: 92).frame(maxWidth: .infinity)
                        LimitSign(size: 52)
                    }
                    EffortStrip()
                    Spacer(minLength: 0)
                    MiniPlayer()
                }.frame(maxWidth: 340)
                VStack(spacing: 8) {
                    Stage()
                    TripStats()
                }
            }
            .padding(20)
            .frame(height: min(360, height * 0.31))
            PanelHost(compact: false)
                .clipShape(.rect(cornerRadius: 28, style: .continuous))
                .padding(.horizontal, 10)
            Dock()
        }.ignoresSafeArea(.keyboard)
    }
}
