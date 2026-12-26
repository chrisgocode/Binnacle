import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        GeometryReader { area in
            let width = area.size.width
            let height = area.size.height
            Group {
                if !app.settings.prefs.onboarded {
                    Welcome()
                } else if height < 500 && width > height {
                    PhoneLandscape(width: width)
                } else if width >= 700 && width > height {
                    PadLandscape(width: width)
                } else if width >= 600 {
                    PadPortrait(height: height)
                } else {
                    PhonePortrait()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.ground.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
    }
}
