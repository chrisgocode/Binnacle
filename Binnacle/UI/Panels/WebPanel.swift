import SwiftUI
import WebKit

@MainActor @Observable final class WebTab: NSObject, Identifiable, WKNavigationDelegate, WKUIDelegate {
    let id = UUID()
    let view: WKWebView
    private(set) var title = "New tab"
    private(set) var url: URL?
    private(set) var progress = 0.0
    private(set) var loading = false
    private(set) var back = false
    private(set) var forward = false
    var problem: String?
    var home = true
    @ObservationIgnored private var watchers: [NSKeyValueObservation] = []
    @ObservationIgnored var openTab: ((URL) -> Void)?
    @ObservationIgnored private var locked = false

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = true
        // A floating video would stay on screen while driving.
        configuration.allowsPictureInPictureMediaPlayback = false
        // Some sites, YouTube Music among them, turn away a web view that doesn't say it's Safari's engine.
        let version = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        let isPhone = UIDevice.current.userInterfaceIdiom == .phone
        configuration.applicationNameForUserAgent =
            isPhone ? "Version/\(version).0 Mobile/15E148 Safari/604.1" : "Version/\(version).0 Safari/605.1.15"
        view = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.isFindInteractionEnabled = true
        watchers = [
            view.observe(\.estimatedProgress) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            view.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            view.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            view.observe(\.isLoading) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
            view.observe(\.canGoBack) { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } },
        ]
    }

    private func sync() {
        if !home {
            title = view.title.flatMap { $0.isEmpty ? nil : $0 } ?? view.url?.host() ?? "Loading"
            url = view.url
        }
        progress = view.estimatedProgress
        loading = view.isLoading
        back = view.canGoBack
        forward = view.canGoForward
    }

    func go(_ url: URL) {
        home = false
        problem = nil
        self.url = url
        view.load(URLRequest(url: url))
    }

    func showHome() {
        view.stopLoading()
        view.pauseAllMediaPlayback()
        home = true
        title = "New tab"
        url = nil
        problem = nil
    }

    var isMusic: Bool { !home && MusicSites.contains(url) }

    /// While locked, a music site keeps its sound but loses its video and keyboard. Any other page falls silent.
    func setLocked(_ isLocked: Bool) {
        locked = isLocked
        if isLocked { view.closeAllMediaPresentations {} }
        applyLock()
    }

    private func applyLock() {
        view.setAllMediaPlaybackSuspended(locked && !MusicSites.contains(view.url))
        let script = locked ? MusicSites.quietScript : MusicSites.unquietScript
        view.evaluateJavaScript(script, in: nil, in: .defaultClient)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { problem = nil }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { if locked { applyLock() } }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { if locked { applyLock() } }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled && (error as NSError).code != 102 {
            problem = error.localizedDescription
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        let scheme = action.request.url?.scheme?.lowercased() ?? ""
        // No surprise jumps into other apps mid-drive.
        let opensHere = ["http", "https", "about", "blob", "data"].contains(scheme)
        let isPage = action.targetFrame?.isMainFrame ?? true
        let isAllowed = !locked || !isPage || MusicSites.contains(action.request.url)
        decisionHandler(opensHere && isAllowed ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
            !locked || MusicSites.contains(url)
        {
            openTab?(url)
        }
        return nil
    }
}

@MainActor @Observable final class WebModel {
    private(set) var tabs: [WebTab] = []
    var current: UUID?
    var tab: WebTab? { tabs.first { $0.id == current } }
    @ObservationIgnored private var locked = false

    func ensure() { if tabs.isEmpty { add() } }

    @discardableResult func add(_ url: URL? = nil) -> WebTab {
        let tab = WebTab()
        tab.openTab = { [weak self] in self?.add($0) }
        if locked { tab.setLocked(true) }
        tabs.append(tab)
        current = tab.id
        if let url { tab.go(url) }
        return tab
    }

    func close(_ tab: WebTab) {
        tab.view.stopLoading()
        tab.view.pauseAllMediaPlayback()
        let index = tabs.firstIndex { $0.id == tab.id } ?? 0
        tabs.removeAll { $0.id == tab.id }
        if current == tab.id { current = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id }
        ensure()
    }

    func setLocked(_ isLocked: Bool) {
        guard isLocked != locked else { return }
        locked = isLocked
        for tab in tabs { tab.setLocked(isLocked) }
    }

    /// Opens a music site in the tab that already has it, if there is one.
    func openMusic(_ url: URL) {
        if let open = tabs.first(where: { $0.isMusic && $0.url?.host() == url.host() }) {
            current = open.id
        } else if let tab, tab.home {
            tab.go(url)
        } else {
            add(url)
        }
    }

    func showStartPage() {
        if let blank = tabs.first(where: \.home) { current = blank.id } else { add() }
    }

    nonisolated static func address(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") {
            return URL(string: text)
        }
        if !text.contains(" "), text.contains("."), !text.hasPrefix("."), !text.hasSuffix("."),
            let url = URL(string: "https://" + text),
            url.host() != nil
        {
            return url
        }

        var search = URLComponents(string: "https://duckduckgo.com/")!
        search.queryItems = [.init(name: "q", value: text)]
        return search.url
    }
}

private struct WebHost: UIViewRepresentable {
    let web: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        mount(container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) { if web.superview !== container { mount(container) } }

    private func mount(_ container: UIView) {
        for subview in container.subviews { subview.removeFromSuperview() }
        web.frame = container.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(web)
    }
}

struct WebPanel: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        ZStack {
            Theme.ground
            if app.locked {
                if let tab = app.web.tab, tab.isMusic {
                    VStack(spacing: 0) {
                        musicBar(tab)
                        WebHost(web: tab.view).id(tab.id)
                    }
                } else {
                    lockedPage
                }
            } else if let tab = app.web.tab {
                VStack(spacing: 0) {
                    if app.web.tabs.count > 1 { tabStrip }
                    addressBar(tab)
                    ZStack(alignment: .top) {
                        if tab.home { startPage(tab) } else { WebHost(web: tab.view).id(tab.id) }
                        if let problem = tab.problem {
                            EmptyNote(
                                symbol: "wifi.exclamationmark",
                                title: "Page didn’t load",
                                detail: problem,
                                button: "Try again"
                            ) { if let url = tab.url { tab.go(url) } }
                            .frame(maxHeight: .infinity)
                            .background(Theme.ground)
                        }
                        if tab.loading && !tab.home {
                            ProgressView(value: tab.progress).progressViewStyle(.linear).tint(Theme.accent)
                        }
                    }
                }
            }
        }
        .background(Theme.ground)
        .onAppear {
            app.web.ensure()
            show()
        }
        .onChange(of: app.locked) { _, isLocked in if isLocked { editing = false } }
        .onChange(of: app.web.tab?.url) { show() }
        .onChange(of: app.web.current) { show() }
    }

    private func show() { if !editing { text = app.web.tab?.url?.absoluteString ?? "" } }

    /// Shown while driving, in place of anything that isn't for listening.
    private var lockedPage: some View {
        ScrollView {
            VStack(spacing: 8) {
                EmptyNote(
                    symbol: "lock.fill",
                    title: "The browser is off while you drive",
                    detail: "It comes back as soon as you stop. Music sites keep playing, without video or typing."
                )
                LazyVGrid(columns: [.init(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(musicSites) { site in
                        Button {
                            if let url = URL(string: site.url) { app.web.openMusic(url) }
                        } label: {
                            Text(site.title)
                                .font(.headline)
                                .foregroundStyle(Theme.ink)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .background(Theme.panel, in: .rect(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .frame(maxWidth: 680)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var musicSites: [WebFavorite] {
        let mine = app.settings.prefs.webFavorites.filter { MusicSites.contains(URL(string: $0.url)) }
        let hosts = mine.map { URL(string: $0.url)?.host() }
        return mine + MusicSites.featured.filter { !hosts.contains(URL(string: $0.url)?.host()) }
    }

    private func musicBar(_ tab: WebTab) -> some View {
        HStack(spacing: 2) {
            icon("chevron.left", "Back", tab.back) { tab.view.goBack() }
            Text(tab.title)
                .font(.headline)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            icon("square.grid.2x2", "Music sites", true) { app.web.showStartPage() }
        }
        .foregroundStyle(Theme.ink)
        .padding(10)
    }

    private var tabStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(app.web.tabs) { tab in
                    HStack(spacing: 2) {
                        Button {
                            app.web.current = tab.id
                        } label: {
                            Text(tab.title)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .frame(maxWidth: 150, minHeight: 44, alignment: .leading)
                        }
                        Button {
                            app.web.close(tab)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.footnote.weight(.bold))
                                .frame(width: 36, height: 44)
                        }.accessibilityLabel("Close \(tab.title)")
                    }
                    .foregroundStyle(tab.id == app.web.current ? Theme.ink : Theme.dim)
                    .padding(.leading, 14)
                    .background(
                        tab.id == app.web.current ? Theme.panel : Theme.raised,
                        in: .rect(cornerRadius: 13, style: .continuous)
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
        }.scrollIndicators(.hidden)
    }

    private func addressBar(_ tab: WebTab) -> some View {
        HStack(spacing: 2) {
            icon("chevron.left", "Back", tab.back) { tab.view.goBack() }
            icon("chevron.right", "Forward", tab.forward) { tab.view.goForward() }
            HStack(spacing: 8) {
                if tab.url?.scheme == "https", !editing {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.dim)
                }
                if editing || tab.home {
                    TextField("Search or enter address", text: $text)
                        .focused($editing)
                        .keyboardType(.webSearch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit {
                            if let url = WebModel.address(text) {
                                editing = false
                                tab.go(url)
                            }
                        }
                } else {
                    Button {
                        editing = true
                    } label: {
                        Text(tab.url?.host()?.replacingOccurrences(of: "www.", with: "") ?? "")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                            .contentShape(.rect)
                    }.accessibilityLabel("Address, \(tab.url?.host() ?? "")")
                }
                if !tab.home {
                    Button {
                        if tab.loading { tab.view.stopLoading() } else { tab.view.reload() }
                    } label: {
                        Image(systemName: tab.loading ? "xmark" : "arrow.clockwise").frame(width: 40, height: 44)
                    }.accessibilityLabel(tab.loading ? "Stop" : "Reload")
                }
            }
            .padding(.leading, 14)
            .frame(height: 46)
            .background(Theme.panel, in: .rect(cornerRadius: 14, style: .continuous))
            icon("square.grid.2x2", "Favorites", !tab.home) {
                tab.showHome()
                text = ""
            }
            Menu {
                Button("New tab", systemImage: "plus") { app.web.add() }
                if let url = tab.url {
                    Button("Add to favorites", systemImage: "star") {
                        if !app.settings.prefs.webFavorites.contains(where: { $0.url == url.absoluteString }) {
                            app.settings.prefs.webFavorites.append(.init(title: tab.title, url: url.absoluteString))
                        }
                    }
                    Button("Find on page", systemImage: "magnifyingglass") {
                        tab.view.findInteraction?.presentFindNavigator(showingReplace: false)
                    }
                    ShareLink(item: url)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 46)
            }.accessibilityLabel("More")
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
    }

    private func icon(_ symbol: String, _ label: String, _ isEnabled: Bool, _ action: @escaping () -> Void) -> some View
    {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 46)
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }

    private func startPage(_ tab: WebTab) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Favorites").font(.title3.weight(.semibold))
                LazyVGrid(columns: [.init(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(app.settings.prefs.webFavorites) { favorite in
                        Button {
                            if let url = URL(string: favorite.url) { tab.go(url) }
                        } label: {
                            VStack(alignment: .leading, spacing: 18) {
                                Text(String(favorite.title.prefix(1)).uppercased())
                                    .font(.dial(26, .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(favorite.title).font(.headline)
                                    Text(
                                        URL(string: favorite.url)?.host()?.replacingOccurrences(of: "www.", with: "")
                                            ?? ""
                                    )
                                    .font(.footnote)
                                    .foregroundStyle(Theme.dim)
                                }.lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(Theme.ink)
                            .card(16)
                        }
                        .buttonStyle(PressStyle())
                        .contextMenu {
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                app.settings.prefs.webFavorites.removeAll { $0.id == favorite.id }
                            }
                        }
                    }
                }
            }.padding(20)
        }
    }
}
