// Opens the macOS AirDrop window for the files given on the command line.
// Used by Scripts/airdrop-ipa.sh.
//
// Exit codes: 0 sent, 1 failed, 2 AirDrop not available, 3 the window was closed without sending.

import AppKit

let urls = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }

final class Watcher: NSObject, NSSharingServiceDelegate {
    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        exit(0)
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        let cancelled = (error as NSError).code == NSUserCancelledError
        if !cancelled { FileHandle.standardError.write(Data("AirDrop failed: \(error)\n".utf8)) }
        exit(cancelled ? 3 : 1)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

guard !urls.isEmpty,
      let service = NSSharingService(named: .sendViaAirDrop),
      service.canPerform(withItems: urls) else {
    FileHandle.standardError.write(Data("AirDrop isn't available on this Mac.\n".utf8))
    exit(2)
}

let watcher = Watcher()
service.delegate = watcher

DispatchQueue.main.async {
    app.activate(ignoringOtherApps: true)
    service.perform(withItems: urls)
}
app.run()
