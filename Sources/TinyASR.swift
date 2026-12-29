import CTinyASR
import Darwin
import Foundation

struct TinyASRWord: Decodable, Equatable {
  let text: String
  let join: Bool?
}

struct TinyASREvent: Decodable {
  let type: String
  let words: [TinyASRWord]?
  let open: [TinyASRWord]?
  let tail: [TinyASRWord]?
}

/// Assembles live partial and committed word events into one transcript.
struct TinyASRTranscript {
  private(set) var committed: [TinyASRWord] = []
  private(set) var partial: [TinyASRWord] = []

  mutating func apply(_ events: [TinyASREvent]) {
    for event in events {
      switch event.type {
      case "commit":
        committed.append(contentsOf: event.words ?? [])
      case "replace":
        committed = event.words ?? []
      case "partial":
        partial = (event.open ?? []) + (event.tail ?? [])
      default:
        break
      }
    }
  }

  mutating func apply(json: String) {
    guard let data = json.data(using: .utf8) else { return }
    apply((try? JSONDecoder().decode([TinyASREvent].self, from: data)) ?? [])
  }

  mutating func finish() {
    partial = []
  }

  var text: String { Self.join(committed + partial) }

  static func join(_ words: [TinyASRWord]) -> String {
    var out = ""
    for (index, word) in words.enumerated() {
      if index > 0 && word.join != true { out += " " }
      out += word.text
    }
    return out
  }
}

enum TinyASR {
  struct Pack {
    let name: String
    let languages: [String]
  }

  static let packs: [Pack] = [
    Pack(name: "en-es-it-pt", languages: ["en", "es", "it", "pt"]),
    Pack(name: "hi-mr-ur", languages: ["hi", "mr", "ur"]),
  ]

  /// The single language tinyasr recognizes in, derived from a locale such as `en-IN`.
  static func language(for locale: String) -> String? {
    let code = Locale(identifier: locale).language.languageCode?.identifier
      ?? String(locale.split(separator: "-").first ?? "")
    let lower = code.lowercased()
    return lower.isEmpty ? nil : lower
  }

  static func pack(for locale: String) -> String? {
    guard let language = language(for: locale) else { return nil }
    return packs.first { $0.languages.contains(language) }?.name
  }

  /// Models are bundled inside `Contents/Resources/Models`. An environment override helps CLI tests.
  static func modelsDirectory() -> URL? {
    let fm = FileManager.default
    if let override = ProcessInfo.processInfo.environment["OPENDICTATION_MODELS"], !override.isEmpty {
      let url = URL(fileURLWithPath: override)
      if fm.fileExists(atPath: url.appendingPathComponent("silero_vad.onnx").path) { return url }
    }
    guard
      let resources = Bundle.main.resourceURL?.appendingPathComponent("Models"),
      fm.fileExists(atPath: resources.appendingPathComponent("silero_vad.onnx").path)
    else { return nil }
    return resources
  }

  static func isAvailable(for locale: String) -> Bool {
    guard let directory = modelsDirectory(), let pack = pack(for: locale) else { return false }
    return FileManager.default.fileExists(
      atPath: directory.appendingPathComponent(pack + ".tzf").path)
  }
}

/// Owns the native tinyasr model cache and one live streaming session.
final class TinyASREngine {
  struct Failure: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
  }

  // All model and session calls run serially on a high-QoS queue, as tinyasr recommends for Apple platforms.
  private static let queue = DispatchQueue(label: "app.opendictation.tinyasr", qos: .userInitiated)
  private static var cachedPack: String?
  private static var cachedModels: OpaquePointer?

  private var session: OpaquePointer?
  private var transcript = TinyASRTranscript()
  private let onUpdate: (String, Bool) -> Void
  private var finished = false
  private var cancelled = false

  init(language: String, pack: String, directory: URL, onUpdate: @escaping (String, Bool) -> Void)
    throws
  {
    self.onUpdate = onUpdate
    var created: OpaquePointer?
    var message: String?
    Self.queue.sync {
      do {
        let models = try Self.models(pack: pack, directory: directory)
        var error = [CChar](repeating: 0, count: 1024)
        let session = language.withCString { code in
          tinyasr_session_new(models, code, nil, 0, 0, &error, error.count)
        }
        if let session {
          created = session
        } else {
          message = "TinyASR couldn’t start " + language + ": " + String(cString: error)
        }
      } catch {
        message = error.localizedDescription
      }
    }
    if let message { throw Failure(message) }
    guard let created else { throw Failure("TinyASR couldn’t create a recognition session.") }
    session = created
  }

  private static func performanceCores() -> Int {
    var count: Int32 = 0
    var size = MemoryLayout<Int32>.size
    if sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0) == 0, count > 0 {
      return Int(count)
    }
    return ProcessInfo.processInfo.activeProcessorCount
  }

  private static func models(pack: String, directory: URL) throws -> OpaquePointer {
    if cachedPack == pack, let cachedModels { return cachedModels }
    if let previous = cachedModels {
      tinyasr_free(previous)
      cachedModels = nil
      cachedPack = nil
    }
    let asrPath = directory.appendingPathComponent(pack + ".tzf").path
    let vadPath = directory.appendingPathComponent("silero_vad.onnx").path
    var error = [CChar](repeating: 0, count: 1024)
    let models = asrPath.withCString { asr in
      vadPath.withCString { vad in tinyasr_load_file(asr, vad, &error, error.count) }
    }
    guard let models else {
      throw Failure("TinyASR model couldn’t load: " + String(cString: error))
    }
    tinyasr_set_threads(models, UInt32(max(1, performanceCores())))
    cachedPack = pack
    cachedModels = models
    return models
  }

  /// Feeds 16 kHz mono float samples. Recognition runs in order on the tinyasr queue.
  func push(_ samples: [Float]) {
    guard !samples.isEmpty else { return }
    Self.queue.async { [self] in
      guard let session, !finished, !cancelled else { return }
      let json = samples.withUnsafeBufferPointer { buffer in
        tinyasr_session_push(session, buffer.baseAddress, buffer.count)
      }
      guard let json else { return }
      transcript.apply(json: String(cString: json))
      let text = transcript.text
      DispatchQueue.main.async { self.onUpdate(text, false) }
    }
  }

  func finish() {
    Self.queue.async { [self] in
      guard let session, !finished, !cancelled else { return }
      finished = true
      if let json = tinyasr_session_finish(session) {
        transcript.apply(json: String(cString: json))
      }
      transcript.finish()
      tinyasr_session_free(session)
      self.session = nil
      let text = transcript.text
      DispatchQueue.main.async { self.onUpdate(text, true) }
    }
  }

  func cancel() {
    Self.queue.async { [self] in
      cancelled = true
      if let session {
        tinyasr_session_free(session)
        self.session = nil
      }
    }
  }
}
