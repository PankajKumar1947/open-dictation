import Foundation

struct Turn: Codable, Identifiable {
  let id: UUID
  let question: String
  let answer: String
  init(_ question: String, _ answer: String) {
    id = UUID()
    self.question = question
    self.answer = answer
  }
}

enum Agent {
  static var cli: URL? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"].map {
      URL(fileURLWithPath: $0 + "/codex")
    }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
  }

  static func prompt(_ question: String, history: [Turn]) -> Data {
    let context = history.suffix(6).map {
      ["user": String($0.question.prefix(3000)), "assistant": String($0.answer.prefix(5000))]
    }
    let json = String(decoding: try! JSONEncoder().encode(context), as: UTF8.self)
    return Data(
      """
      You are a conversational voice assistant. Answer directly in the user's language. Prefer brief natural sentences suitable for reading aloud. Avoid markdown unless requested. Use no tools or file access.
      Recent conversation (JSON): \(json)
      Current user message: \(question)
      """.utf8)
  }

  static func start(
    _ executable: URL, input: Data, completion: @escaping (Result<String, Error>) -> Void
  ) throws -> Process {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let fm = FileManager.default
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let output = folder.appendingPathComponent("reply")
    let process = Process()
    process.executableURL = executable
    process.currentDirectoryURL = folder
    process.arguments = [
      "exec", "--ignore-user-config", "--ephemeral", "--skip-git-repo-check", "--sandbox",
      "read-only", "--output-last-message", output.path, "-",
    ]
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
    process.environment = env
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
      let request = folder.appendingPathComponent("prompt")
      try input.write(to: request)
      process.standardInput = try FileHandle(forReadingFrom: request)
      try fm.removeItem(at: request)
      process.terminationHandler = { task in
        defer { try? fm.removeItem(at: folder) }
        let answer = (try? String(contentsOf: output, encoding: .utf8))?.trimmingCharacters(
          in: .whitespacesAndNewlines)
        if task.terminationStatus == 0, let answer, !answer.isEmpty {
          completion(.success(answer))
        } else {
          completion(
            .failure(
              NSError(
                domain: "Codex", code: Int(task.terminationStatus),
                userInfo: [
                  NSLocalizedDescriptionKey:
                    "Codex couldn’t reply. Check your connection and run codex login in Terminal."
                ])))
        }
      }
      try process.run()
      return process
    } catch {
      try? fm.removeItem(at: folder)
      throw error
    }
  }
}
