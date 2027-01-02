#if DirectDownload
import Sparkle

@MainActor
protocol UpdateController: AnyObject {
    var canCheckForUpdates: Bool { get }
    func startUpdater()
    func checkForUpdates(_ sender: Any?)
}

extension SPUStandardUpdaterController: UpdateController {
    var canCheckForUpdates: Bool { updater.canCheckForUpdates }
}
#endif
