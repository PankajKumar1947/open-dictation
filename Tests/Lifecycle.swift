import AVFoundation
import AppKit

@main
struct Lifecycle {
  @MainActor static func main() {
    _ = NSApplication.shared
    let session = Session()
    precondition(session.phase == .idle && session.speaker == nil && session.panel == nil)
    session.draft = "Dictated note"
    session.dictate = false
    precondition(session.draft.isEmpty)
    session.draft = "Chat draft"
    session.dictate = true
    precondition(session.draft == "Dictated note")
    session.dictate = false
    precondition(session.draft == "Chat draft")

    weak var last: TranscriptPanel?
    for index in 1...20 {
      autoreleasepool {
        let hud = TranscriptPanel(session: session)
        session.panel = hud
        last = hud
        session.phase = .starting
        precondition(hud.caption.stringValue == "Starting microphone…")
        session.phase = .listening
        precondition(!hud.timerLabel.isHidden && hud.timerLabel.stringValue == "0:55")
        if index == 1 {
          RunLoop.main.run(until: Date().addingTimeInterval(1.2))
          precondition(hud.timerLabel.stringValue == "0:54")
        }
        session.transcript = "Round \(index)"
        precondition(hud.caption.stringValue == session.transcript)
        session.notice = "Copied"
        precondition(hud.caption.stringValue == session.notice)
        session.transcript = ""
        session.notice = ""
        session.phase = .idle
        precondition(session.secondsLeft == nil && hud.timerLabel.isHidden)
        session.hidePanel()
      }
      RunLoop.main.run(until: Date().addingTimeInterval(0.01))
      precondition(last == nil, "Transcript panel was retained")
    }
    precondition(session.draft == "Chat draft" && session.speaker == nil)
    // Whitespace exercises the synthesizer lifecycle without audible speech.
    session.speak(" ")
    precondition(session.phase == .speaking && session.speaker != nil)
    session.silence()
    precondition(session.phase == .idle && session.speaker == nil)
    session.cancel()
    precondition(session.draft == "Chat draft")
    print("Passed draft isolation, 20 overlay lifecycles and speech cancellation.")
  }
}
