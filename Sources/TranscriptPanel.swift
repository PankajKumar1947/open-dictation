import AppKit
import Combine

// Shortcut-only sessions do not need to load the main SwiftUI view hierarchy.
@MainActor final class TranscriptPanel: NSPanel {
  private var observation: AnyCancellable?
  private var timerObservation: AnyCancellable?
  let timerLabel = NSTextField(labelWithString: "")
  let caption = NSTextField(labelWithString: "")

  init(session: Session) {
    let screen = NSScreen.main?.visibleFrame ?? .zero
    super.init(
      contentRect: NSRect(x: screen.midX - 180, y: screen.minY + 36, width: 360, height: 58),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    level = .floating
    backgroundColor = .clear
    isOpaque = false
    ignoresMouseEvents = true
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

    let container = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 58))
    container.wantsLayer = true
    container.layer?.backgroundColor =
      NSColor(srgbRed: 0.14, green: 0.15, blue: 0.16, alpha: 1).cgColor
    container.layer?.cornerRadius = 20
    let icon = NSImageView()
    icon.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Dictation")
    icon.contentTintColor = NSColor(srgbRed: 0.94, green: 0.32, blue: 0.12, alpha: 1)
    caption.font = .systemFont(ofSize: 14, weight: .medium)
    caption.textColor = .white
    caption.maximumNumberOfLines = 2
    caption.lineBreakMode = .byWordWrapping
    caption.cell?.truncatesLastVisibleLine = true
    timerLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    timerLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
    timerObservation = session.$secondsLeft.sink { [weak self] seconds in
      guard let label = self?.timerLabel else { return }
      label.isHidden = seconds == nil
      guard let seconds else { return }
      label.stringValue = Session.timeLabel(seconds)
      label.textColor = seconds <= 10 ? .systemOrange : .white
      label.setAccessibilityLabel("\(seconds) seconds remaining")
    }
    let stack = NSStackView(views: [icon, caption, timerLabel])
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.alignment = .centerY
    stack.spacing = 9
    container.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      stack.widthAnchor.constraint(lessThanOrEqualToConstant: 320),
      icon.widthAnchor.constraint(equalToConstant: 20),
    ])
    contentView = container
    observation = Publishers.CombineLatest4(
      session.$notice, session.$transcript, session.$phase, session.$permission
    )
    .map { notice, transcript, phase, permission -> String in
      if !notice.isEmpty { return notice }
      if !transcript.isEmpty { return transcript }
      switch phase {
      case .authorizing: return "Allow " + permission + " in OpenDictation"
      case .starting: return "Starting microphone…"
      case .finishing: return "Finishing…"
      default: return "Listening…"
      }
    }
    .removeDuplicates()
    .sink { [weak self] text in
      // Keep the most recent words visible in long utterances.
      let end = text.suffix(75)
      self?.caption.stringValue = end.startIndex == text.startIndex ? text : "…" + end
    }
  }
}

extension Session {
  func hidePanel() {
    panel?.orderOut(nil)
    panel = nil
  }
  func showPanel() {
    let hud = TranscriptPanel(session: self)
    panel = hud
    hud.orderFrontRegardless()
  }
}
