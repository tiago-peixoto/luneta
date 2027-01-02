import AppKit

/// The credits under the version in the standard About panel.
enum About {
    /// Every sentence must stay true for the app as built: a chosen folder may be synced, so nothing here says the images stay on this Mac.
    #if DirectDownload
    static let privacy = """
        Luneta does not upload screenshots, notes or comments.
        When you choose Check for Updates…, Luneta contacts GitHub.
        If you choose to install an update, Luneta downloads it from GitHub.
        Update requests disclose your IP address, software versions and language preferences to GitHub and its download providers.
        Luneta does not check automatically, send analytics or use an account.
        The main process runs in the App Sandbox without network access. Sparkle's updater helper can connect to the network.

        If you turn on Include page address, Luneta asks Safari, Google Chrome or Dia for the address of a web page you mark. \
        It adds the address to your prompt and session folder.

        Luneta keeps each session in its own folder, in ~/Luneta or directly in a folder you choose. \
        Your coding agent reads the images there, and so can other apps. \
        Luneta keeps every session's folder when you start a new session or quit.

        \(syncAndReports)
        """
    #else
    static let policy = "https://luneta.dev/privacy"
    static let privacy = """
        Luneta does not upload screenshots, notes or comments.
        Luneta does not send analytics or use an account.
        Luneta runs in the App Sandbox without network access.

        Luneta keeps each session in its own folder, directly in the folder you choose. \
        Your coding agent reads the images there, and so can other apps. \
        Luneta keeps every session's folder when you start a new session or quit.

        \(syncAndReports)

        Privacy policy: \(policy)
        """
    #endif

    private static let syncAndReports = """
        If you choose a folder that iCloud Drive, Dropbox or a backup tool syncs, that tool uploads your images. \
        Luneta does not upload your screenshots. Choose a folder that is not synced.

        Report a Problem shows you the whole report and sends nothing: your browser opens it on GitHub, or you save it as a file.
        """

    /// The text of LICENSE with its line wrapping removed, so the panel wraps it to its own width.
    static let licence = """
        MIT License

        Copyright (c) 2026 Tiago Peixoto

        Permission is hereby granted, free of charge, to any person obtaining a copy \
        of this software and associated documentation files (the "Software"), to deal \
        in the Software without restriction, including without limitation the rights \
        to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
        copies of the Software, and to permit persons to whom the Software is \
        furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all \
        copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
        IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
        FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
        LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
        OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE \
        SOFTWARE.
        """

    static var credits: NSAttributedString {
        let text = NSMutableAttributedString(string: privacy + "\n\n" + licence, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
        ])
        #if !DirectDownload
        text.addAttribute(.link, value: policy, range: (text.string as NSString).range(of: policy))
        #endif
        return text
    }
}
