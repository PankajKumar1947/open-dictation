import AppKit
import Carbon.HIToolbox

struct PasteTarget {
  let app: NSRunningApplication
  private let field: AXUIElement?
  var name: String { app.localizedName ?? "previous app" }

  init?(_ app: NSRunningApplication?) {
    guard let app, app != .current, !app.isTerminated, app.activationPolicy == .regular else {
      return nil
    }
    self.app = app
    field = Self.focus(in: app)
  }

  private static func focus(in app: NSRunningApplication) -> AXUIElement? {
    guard AXIsProcessTrusted() else { return nil }
    let element = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 0.15)
    var value: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &value)
        == .success,
      let value, CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
  }

  @MainActor func paste(_ text: String, restoreFocus: Bool, valid: () -> Bool) async -> String {
    guard AXIsProcessTrusted() else {
      copyText(text)
      return "Copied • Enable Accessibility to paste automatically"
    }
    let fallback = "Focus changed • Press ⌘V to paste"
    if restoreFocus && NSRunningApplication.current.isActive && !app.isTerminated {
      app.activate(options: [])
      for _ in 0..<20 {
        try? await Task.sleep(for: .milliseconds(40))
        if app.isActive || !valid() { break }
      }
      try? await Task.sleep(for: .milliseconds(100))
    }
    guard valid() else { return "" }
    guard !app.isTerminated, app.isActive, NSWorkspace.shared.frontmostApplication == app else {
      copyText(text)
      return fallback
    }
    let current = Self.focus(in: app)
    if let field, current != field {
      copyText(text)
      return fallback
    }
    if let current {
      var role: CFTypeRef?
      AXUIElementCopyAttributeValue(current, kAXSubroleAttribute as CFString, &role)
      if role as? String == kAXSecureTextFieldSubrole as String {
        return "Cannot dictate into a password field"
      }
    }
    copyText(text)
    let source = CGEventSource(stateID: .privateState)
    guard
      let down = CGEvent(
        keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
      let up = CGEvent(
        keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false),
      app.isActive
    else { return "Copied • Press ⌘V to paste" }
    for event in [down, up] {
      event.flags = .maskCommand
      event.postToPid(app.processIdentifier)
    }
    return "Paste sent to " + name
  }
}

@MainActor
extension Session {
  func enablePaste() {
    let options =
      [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    pasteEnabled = AXIsProcessTrustedWithOptions(options)
    if !pasteEnabled {
      NSWorkspace.shared.open(
        URL(
          string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
  }
  @objc func refreshPaste() {
    pasteEnabled = AXIsProcessTrusted()
  }
  @objc func deactivated(_ event: Notification) {
    guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      app != .current, app.activationPolicy == .regular
    else { return }
    previousApp = app.bundleIdentifier == "com.apple.systempreferences" ? nil : app
  }
}
