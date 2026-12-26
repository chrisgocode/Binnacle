import Foundation

/// Websites that stay usable while driving because they're for listening.
enum MusicSites {
    static let featured = [
        WebFavorite(title: "YouTube Music", url: "https://music.youtube.com"),
        WebFavorite(title: "SoundCloud", url: "https://soundcloud.com"),
        WebFavorite(title: "Radio Garden", url: "https://radio.garden"),
        WebFavorite(title: "TuneIn", url: "https://tunein.com"),
    ]

    private static let hosts = [
        "music.youtube.com", "soundcloud.com", "radio.garden", "tunein.com", "open.spotify.com", "music.apple.com",
        "podcasts.apple.com", "tidal.com", "deezer.com", "bandcamp.com", "mixcloud.com", "audiomack.com", "qobuz.com",
        "pandora.com", "iheart.com", "somafm.com", "pocketcasts.com", "overcast.fm", "music.amazon.com",
        "music.amazon.co.uk", "music.amazon.de",
    ]

    static func contains(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Hides moving pictures and refuses the keyboard, and leaves the sound alone.
    static let quietScript = """
        (() => {
            if (document.getElementById('binnacle-quiet')) return;
            const style = document.createElement('style');
            style.id = 'binnacle-quiet';
            style.textContent = 'video, iframe { opacity: 0 !important; pointer-events: none !important; }';
            document.documentElement.appendChild(style);
            window.binnacleBlur ??= event => event.target.blur?.();
            document.addEventListener('focusin', window.binnacleBlur, true);
            document.activeElement?.blur();
        })();
        """
    static let unquietScript = """
        document.getElementById('binnacle-quiet')?.remove();
        if (window.binnacleBlur) document.removeEventListener('focusin', window.binnacleBlur, true);
        """
}
