import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // Closing a playback or projection process must not leave a second Dock app.
    // The main window can be restored even with its menu bar icon disabled.
    let role = ProcessInfo.processInfo.environment["PURELIVE_ASTRA_WINDOW"]
    return role == "playback" || role == "display"
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    guard sender.modalWindow == nil,
          let window = sender.windows.first(where: { $0 is MainFlutterWindow }),
          !flag || !window.isVisible || window.isMiniaturized || sender.isHidden else { return true }
    if sender.isHidden { sender.unhide(self) }
    if window.isMiniaturized { window.deminiaturize(self) }
    window.makeKeyAndOrderFront(self)
    if #available(macOS 14.0, *) {
      sender.activate()
    } else {
      sender.activate(ignoringOtherApps: true)
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
