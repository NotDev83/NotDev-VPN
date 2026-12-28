import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // The Dart lifecycle shows a minimize/close dialog and shuts the core
  // down (restoring the system proxy) before quitting, so closing the
  // window must not terminate the app by itself.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
