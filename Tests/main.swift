import Foundation

let history = (1...9).map { Turn("question-\($0)", "answer-\($0)") }
let input = Agent.prompt("hello '$(echo test)' नमस्ते", history: history)
let body = String(decoding: input, as: UTF8.self)
precondition(!body.contains("question-3"))
precondition(body.contains("question-4") && body.contains("answer-9"))
let stub = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: stub) }
try """
#!/bin/sh
set -eu
test "$1" = exec
test "$3" = --ephemeral
test "$6" = read-only
test "$7" = --output-last-message
cat > "$8"
""".write(to: stub, atomically: true, encoding: .utf8)
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stub.path)
for (path, success) in [(stub, true), (URL(fileURLWithPath: "/usr/bin/false"), false)] {
  let done = DispatchSemaphore(value: 0)
  let task = try Agent.start(path, input: input) { result in
    switch result {
    case .success(let answer): precondition(success && answer == body)
    case .failure: precondition(!success)
    }
    done.signal()
  }
  precondition(done.wait(timeout: .now() + 5) == .success)
  task.waitUntilExit()
}
print("Passed history bounds, prompt transport, success and failure checks.")
