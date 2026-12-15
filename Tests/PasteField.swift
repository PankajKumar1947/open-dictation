// Run with swift Tests/PasteField.swift. This local text area has no submit action.
import AppKit

// Exercise the same Edit menu with a private pasteboard during the self-test.
final class TestArea: NSTextView {
  var testBoard: NSPasteboard?
  override func paste(_ sender: Any?) {
    if let testBoard { _ = readSelection(from: testBoard) } else { super.paste(sender) }
  }
}
final class Probe: NSObject, NSTextViewDelegate {
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 520, height: 200),
    styleMask: [.titled, .closable], backing: .buffered, defer: false)
  let field = TestArea(frame: NSRect(x: 20, y: 20, width: 480, height: 116))
  let label = NSTextField(labelWithString: "Hold ⌥ Space, say a few words, then release.")
  func show() {
    window.title = "OpenDictation paste test"
    window.isReleasedWhenClosed = false
    label.frame = NSRect(x: 20, y: 150, width: 480, height: 27)
    label.font = .systemFont(ofSize: 16, weight: .medium)
    field.font = .systemFont(ofSize: 17)
    field.textContainerInset = NSSize(width: 8, height: 8)
    field.isRichText = false
    field.delegate = self
    window.contentView?.addSubview(label)
    window.contentView?.addSubview(field)
    window.center()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(field)
    NSApp.activate(ignoringOtherApps: true)
    NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: window, queue: .main
    ) { _ in NSApp.terminate(nil) }
  }
  func textDidChange(_ notification: Notification) {
    guard !field.string.isEmpty else { return }
    label.stringValue = "Text received. You can close this window."
    print("Text appeared in the test field.")
    fflush(stdout)
  }
}
let application = NSApplication.shared
application.setActivationPolicy(.regular)
let menu = NSMenu()
let appMenu = NSMenu()
appMenu.addItem(
  withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu
let edit = NSMenu(title: "Edit")
edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
application.mainMenu = menu
let probe = Probe()
probe.show()
if CommandLine.arguments.contains("--self-test") {
  let board = NSPasteboard.withUniqueName()
  board.setString("spoken text", forType: .string)
  probe.field.testBoard = board
  DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
    let event = CGEvent(
      keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 9, keyDown: true)!
    event.flags = .maskCommand
    application.sendEvent(NSEvent(cgEvent: event)!)
    let ok = probe.field.string == "spoken text"
    board.releaseGlobally()
    print(ok ? "PASS: Command-V inserted the test transcript." : "FAIL: Test field stayed empty.")
    exit(ok ? 0 : 1)
  }
}
application.run()
