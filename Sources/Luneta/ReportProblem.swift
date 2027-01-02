import AppKit
import LunetaCore
import UniformTypeIdentifiers

/// "Report a Problem…": shows the whole report, then the person opens it on GitHub or saves it. Luneta does not send the report.
@MainActor
enum ReportProblem {
    static var current: ProblemReport {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info["CFBundleVersion"] as? String ?? "unknown"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        // hw.optional.arm64 also reads 1 for an Intel build running under Rosetta, where `#if arch(arm64)` would say Intel.
        var arm64: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let appleSilicon = sysctlbyname("hw.optional.arm64", &arm64, &size, nil, 0) == 0 && arm64 == 1
        return ProblemReport(
            lunetaVersion: "\(version) (\(build))",
            macOSVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            chip: appleSilicon ? "Apple silicon" : "Intel"
        )
    }

    static func present() {
        let report = current
        let alert = NSAlert()
        alert.messageText = "Report a Problem"
        alert.informativeText = """
            This report holds your Luneta version, your macOS version and your Mac's chip type. \
            It never holds your screenshots, recordings, notes or comments. Luneta does not send the report.

            Open GitHub Issue opens the issue form in your browser with both versions filled in, and you pick the chip. \
            GitHub publishes it only when you submit it, and issues on GitHub are public.

            Save Report saves it as a text file that you can send any way you like.

            If Luneta crashed, open Console, choose Crash Reports, and attach the Luneta report yourself.
            """
        let text = NSTextField(wrappingLabelWithString: report.text)
        text.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        text.frame.size = text.fittingSize
        alert.accessoryView = text
        alert.addButton(withTitle: "Open GitHub Issue")
        alert.addButton(withTitle: "Save Report…")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: NSWorkspace.shared.open(report.issueURL)
        case .alertSecondButtonReturn: save(report.text)
        default: break
        }
    }

    private static func save(_ text: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Luneta report.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
