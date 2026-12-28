import Foundation

/// Which style goes with which app or website.
public enum AppStyles {
    public static let apps: [String: StyleKind] = [
        "com.apple.MobileSMS": .casual, "net.whatsapp.WhatsApp": .casual, "com.hnc.Discord": .casual, "ru.keepcoder.Telegram": .casual, "org.telegram.desktop": .casual, "org.whispersystems.signal-desktop": .casual, "com.facebook.archon": .casual, "com.burbn.instagram": .casual, "com.toyopagroup.picaboo": .casual,
        "com.tinyspeck.slackmacgap": .work, "com.microsoft.teams2": .work, "com.microsoft.teams": .work, "us.zoom.xos": .work, "com.cisco.webexmeetingsapp": .work, "com.google.chat": .work,
        "com.apple.mail": .email, "com.microsoft.Outlook": .email, "com.readdle.SparkDesktop": .email, "com.readdle.smartemail-Mac": .email, "com.superhuman.electron": .email, "it.bloop.airmail2": .email, "com.mimestream.Mimestream": .email, "ch.protonmail.desktop": .email,
    ]
    public static let sites: [String: StyleKind] = [
        "web.whatsapp.com": .casual, "discord.com": .casual, "messenger.com": .casual, "instagram.com": .casual, "web.telegram.org": .casual, "messages.google.com": .casual, "snapchat.com": .casual, "x.com": .casual,
        "app.slack.com": .work, "teams.microsoft.com": .work, "teams.live.com": .work, "chat.google.com": .work, "linkedin.com": .work,
        "mail.google.com": .email, "outlook.live.com": .email, "outlook.office.com": .email, "outlook.office365.com": .email, "outlook.cloud.microsoft": .email, "mail.yahoo.com": .email, "mail.proton.me": .email, "icloud.com/mail": .email,
    ]
    public static let browsers: Set<String> = ["com.apple.Safari", "com.google.Chrome", "com.brave.Browser", "company.thebrowser.Browser", "company.thebrowser.dia", "com.microsoft.edgemac", "org.mozilla.firefox", "com.operasoftware.Opera", "com.vivaldi.Vivaldi"]
    public static let asSpoken = "none"

    static func site(_ url: URL?) -> StyleKind? {
        guard let host = url?.host()?.lowercased() else { return nil }
        for (s, k) in sites {
            let parts = s.split(separator: "/", maxSplits: 1).map(String.init)
            if host == parts[0] || host.hasSuffix("." + parts[0]), parts.count == 1 || url!.path().hasPrefix("/" + parts[1]) { return k }
        }
        return nil
    }
    /// `chosen` holds the user's own picks: a style's name or "none", by app.
    public static func style(app: String, url: URL? = nil, chosen: [String: String], elsewhere: StyleKind?) -> StyleKind? {
        // A known site says more than the browser it is in.
        if browsers.contains(app), let k = site(url) { return k }
        if let c = chosen[app] { return StyleKind(rawValue: c) }
        return apps[app] ?? elsewhere
    }
}
