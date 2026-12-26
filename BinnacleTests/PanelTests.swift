import Testing

@testable import Binnacle

struct PanelTests {
    /// A panel left out of its tab's list could never be opened.
    @Test func everyPanelIsInItsTab() {
        for panel in Panel.allCases { #expect(panel.tab.panels.contains(panel)) }
        #expect(PanelTab.allCases.flatMap(\.panels).count == Panel.allCases.count)
    }

    @MainActor @Test func carTabComesBackWhereItWasLeft() {
        let app = AppModel()
        app.panel = .gauges
        app.open(.map)
        app.open(.car)
        #expect(app.panel == .gauges)
        app.open(.car)
        #expect(app.panel == .car)
        app.panel = .settings
        app.open(.more)
        #expect(app.panel == .more)
    }
}
