import CTinyASR
import CryptoKit
import Darwin
import Foundation
import zlib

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

  struct ModelFile {
    let remote: String
    let local: String
    let sha256: String
    let downloadBytes: Int64
    let installedBytes: Int64
  }

  static let packs: [Pack] = [
    Pack(name: "en-es-it-pt", languages: ["en", "es", "it", "pt"]),
    Pack(name: "hi-mr-ur", languages: ["hi", "mr", "ur"]),
  ]

  private static let remoteBase = URL(
    string: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/")!

  static let vadFile = ModelFile(
    remote: "silero_vad.onnx.gz", local: "silero_vad.onnx",
    sha256: "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31",
    downloadBytes: 1_936_861, installedBytes: 2_204_103)

  static let packFiles: [String: ModelFile] = [
    "en-es-it-pt": ModelFile(
      remote: "en-es-it-pt.tzf.gz", local: "en-es-it-pt.tzf",
      sha256: "93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3",
      downloadBytes: 32_201_841, installedBytes: 36_923_569),
    "hi-mr-ur": ModelFile(
      remote: "hi-mr-ur.tzf.gz", local: "hi-mr-ur.tzf",
      sha256: "8b936c34c4aa1857425c016e5e304db87419129d3509835fd539ade5ddd4a133",
      downloadBytes: 31_845_582, installedBytes: 42_916_681),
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

  static func title(for pack: String) -> String {
    switch pack {
    case "en-es-it-pt": return "English, Spanish, Italian & Portuguese"
    case "hi-mr-ur": return "Hindi, Marathi & Urdu"
    default: return pack
    }
  }

  /// Downloaded models live in Application Support. An environment override helps CLI tests.
  static func modelsDirectory() -> URL {
    let fm = FileManager.default
    if let override = ProcessInfo.processInfo.environment["OPENDICTATION_MODELS"], !override.isEmpty {
      return URL(fileURLWithPath: override, isDirectory: true)
    }
    let base =
      fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(
        "Library/Application Support", isDirectory: true)
    let directory =
      base.appendingPathComponent("OpenDictation", isDirectory: true)
      .appendingPathComponent("Models", isDirectory: true)
    try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private static func installed(_ file: ModelFile, in directory: URL) -> Bool {
    let url = directory.appendingPathComponent(file.local)
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
      let size = attributes[.size] as? NSNumber
    else { return false }
    return size.int64Value == file.installedBytes
  }

  static func missingFiles(for pack: String) -> [ModelFile] {
    guard let file = packFiles[pack] else { return [] }
    let directory = modelsDirectory()
    return [vadFile, file].filter { !installed($0, in: directory) }
  }

  static func isInstalled(_ pack: String) -> Bool {
    guard let file = packFiles[pack] else { return false }
    let directory = modelsDirectory()
    return installed(vadFile, in: directory) && installed(file, in: directory)
  }

  static func isAvailable(for locale: String) -> Bool {
    guard let pack = pack(for: locale) else { return false }
    return isInstalled(pack)
  }

  static func downloadSizeLabel(for pack: String) -> String {
    let bytes = missingFiles(for: pack).reduce(Int64(0)) { $0 + $1.downloadBytes }
    return String(format: "%.0f", Double(bytes) / 1_000_000)
  }

  static func download(
    pack: String, progress: @escaping (Double) -> Void,
    completion: @escaping (Result<Void, Error>) -> Void
  ) -> TinyASRModelDownloader? {
    let files = missingFiles(for: pack)
    guard !files.isEmpty else { return nil }
    let downloader = TinyASRModelDownloader(
      files: files, directory: modelsDirectory(), base: remoteBase, progress: progress,
      completion: completion)
    return downloader
  }
}

enum TinyASRDownloadError: LocalizedError {
  case invalidResponse
  case httpStatus(Int)
  case missingDownload
  case decompressionFailed(String)
  case checksumMismatch

  var errorDescription: String? {
    switch self {
    case .invalidResponse: return "The model server returned an invalid response."
    case .httpStatus(let code): return "The model server returned HTTP \(code)."
    case .missingDownload: return "The downloaded model file was missing."
    case .decompressionFailed(let message): return "The model file couldn’t be unpacked: " + message
    case .checksumMismatch: return "The downloaded model failed its integrity check."
    }
  }
}

final class TinyASRModelDownloader: NSObject, URLSessionDownloadDelegate {
  private let files: [TinyASR.ModelFile]
  private let directory: URL
  private let base: URL
  private let totalBytes: Int64
  private let progress: (Double) -> Void
  private let completion: (Result<Void, Error>) -> Void
  private var index = 0
  private var completedBytes: Int64 = 0
  private var session: URLSession?
  private var downloadedTemp: URL?
  private var preparationError: Error?
  private var finished = false

  init(
    files: [TinyASR.ModelFile], directory: URL, base: URL,
    progress: @escaping (Double) -> Void,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    self.files = files
    self.directory = directory
    self.base = base
    self.totalBytes = files.reduce(Int64(0)) { $0 + $1.downloadBytes }
    self.progress = progress
    self.completion = completion
    super.init()
  }

  func start() {
    DispatchQueue.main.async { [weak self] in self?.startNext() }
  }

  private func startNext() {
    guard !finished else { return }
    guard index < files.count else {
      finish(.success(()))
      return
    }
    var request = URLRequest(url: base.appendingPathComponent(files[index].remote))
    request.timeoutInterval = 60
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 60
    configuration.timeoutIntervalForResource = 600
    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    self.session = session
    downloadedTemp = nil
    preparationError = nil
    session.downloadTask(with: request).resume()
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    guard !finished, index < files.count, totalBytes > 0 else { return }
    let expected = files[index].downloadBytes
    let within = min(Double(totalBytesWritten), Double(expected)) / Double(max(expected, 1))
    let fraction = (Double(completedBytes) + within * Double(expected)) / Double(totalBytes)
    let value = min(1, max(0, fraction))
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.finished else { return }
      self.progress(value)
    }
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    guard let response = downloadTask.response as? HTTPURLResponse else {
      preparationError = TinyASRDownloadError.invalidResponse
      return
    }
    guard (200..<300).contains(response.statusCode) else {
      preparationError = TinyASRDownloadError.httpStatus(response.statusCode)
      return
    }
    guard index < files.count else {
      preparationError = TinyASRDownloadError.missingDownload
      return
    }
    let file = files[index]
    let temporary = directory.appendingPathComponent(".\(file.local).download")
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try? FileManager.default.removeItem(at: temporary)
      try FileManager.default.moveItem(at: location, to: temporary)
      downloadedTemp = temporary
    } catch {
      preparationError = error
    }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?
  ) {
    if let error {
      finish(.failure(error))
      return
    }
    if let preparationError {
      finish(.failure(preparationError))
      return
    }
    guard let temporary = downloadedTemp, index < files.count else {
      finish(.failure(TinyASRDownloadError.missingDownload))
      return
    }
    let file = files[index]
    let destination = directory.appendingPathComponent(file.local)
    downloadedTemp = nil
    self.session?.finishTasksAndInvalidate()
    self.session = nil
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let self else { return }
      do {
        try Self.decompress(temporary, to: destination, expectedSHA256: file.sha256)
        try? FileManager.default.removeItem(at: temporary)
        DispatchQueue.main.async {
          guard !self.finished else { return }
          self.completedBytes += file.downloadBytes
          self.index += 1
          if self.index < self.files.count {
            self.startNext()
          } else {
            self.finish(.success(()))
          }
        }
      } catch {
        try? FileManager.default.removeItem(at: temporary)
        DispatchQueue.main.async { self.finish(.failure(error)) }
      }
    }
  }

  private func finish(_ result: Result<Void, Error>) {
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.finished else { return }
      self.finished = true
      self.session?.invalidateAndCancel()
      self.session = nil
      if case .success = result {
        self.progress(1)
      }
      self.completion(result)
    }
  }

  private static func decompress(_ source: URL, to destination: URL, expectedSHA256: String) throws {
    let fm = FileManager.default
    let temporary = destination.deletingLastPathComponent().appendingPathComponent(
      ".\(destination.lastPathComponent).tmp")
    try? fm.removeItem(at: temporary)
    guard let gzip = source.path.withCString({ gzopen($0, "rb") }) else {
      throw TinyASRDownloadError.decompressionFailed("Couldn’t open the downloaded archive.")
    }
    defer { gzclose(gzip) }
    guard fm.createFile(atPath: temporary.path, contents: nil) else {
      throw TinyASRDownloadError.decompressionFailed("Couldn’t create the model file.")
    }
    let output = try FileHandle(forWritingTo: temporary)
    var digest = SHA256()
    var completed = false
    defer {
      try? output.close()
      if !completed { try? fm.removeItem(at: temporary) }
    }
    var buffer = [UInt8](repeating: 0, count: 128 * 1024)
    while true {
      let count = gzread(gzip, &buffer, UInt32(buffer.count))
      if count < 0 {
        throw TinyASRDownloadError.decompressionFailed("The archive was corrupt.")
      }
      if count == 0 { break }
      let data = Data(buffer[0..<Int(count)])
      digest.update(data: data)
      try output.write(contentsOf: data)
    }
    try output.close()
    let hash = digest.finalize().map { String(format: "%02x", $0) }.joined()
    guard hash == expectedSHA256 else { throw TinyASRDownloadError.checksumMismatch }
    if fm.fileExists(atPath: destination.path) {
      try fm.removeItem(at: destination)
    }
    try fm.moveItem(at: temporary, to: destination)
    completed = true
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
