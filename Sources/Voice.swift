import AVFoundation
import AppKit
import Carbon.HIToolbox
import CoreAudio
import OSLog

final class Shortcut {
  private var key: EventHotKeyRef?
  private var handler: EventHandlerRef?
  let action: (Bool) -> Void
  var registered: Bool { key != nil }
  init(action: @escaping (Bool) -> Void) {
    self.action = action
    var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
    }
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        guard let context, let event else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x4F44_4943
        else { return OSStatus(eventNotHandledErr) }
        Unmanaged<Shortcut>.fromOpaque(context).takeUnretainedValue().action(
          GetEventKind(event) == kEventHotKeyPressed)
        return noErr
      }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
    if handler != nil {
      RegisterEventHotKey(
        UInt32(kVK_Space), UInt32(optionKey), EventHotKeyID(signature: 0x4F44_4943, id: 1),
        GetApplicationEventTarget(), 0, &key)
    }
  }
  deinit {
    if let key { UnregisterEventHotKey(key) }
    if let handler { RemoveEventHandler(handler) }
  }
}

func copyText(_ text: String) {
  NSPasteboard.general.clearContents()
  NSPasteboard.general.setString(text, forType: .string)
}

final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
  // Serialize teardown and the next start even when the shortcut is pressed again immediately.
  private static let captureQueue = DispatchQueue(
    label: "app.opendictation.capture", qos: .userInitiated)
  private let queue = Recorder.captureQueue
  private var capture: AVCaptureSession?
  private var onLevel: ((Double) -> Void)?
  private var lastUpdate = 0.0
  private var meter = false
  private var engine: TinyASREngine?

  static var microphones: [AVCaptureDevice] {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: [.microphone], mediaType: .audio, position: .unspecified
    ).devices
  }
  static func device(_ selection: String) -> AVCaptureDevice? {
    if selection == "system" { return AVCaptureDevice.default(for: .audio) }
    if selection.isEmpty {
      return microphones.first { $0.transportType == kAudioDeviceTransportTypeBuiltIn }
        ?? AVCaptureDevice.default(for: .audio)
    }
    return microphones.first { $0.uniqueID == selection }
  }

  func start(
    language: String, selection: String, meter: Bool, level: @escaping (Double) -> Void,
    result: @escaping (String?, Bool, Error?) -> Void
  ) {
    queue.async { [self] in
      guard let device = Self.device(selection) else {
        result(nil, false, Failure("Choose an available microphone in Voice settings."))
        return
      }
      guard let code = TinyASR.language(for: language), let pack = TinyASR.pack(for: language)
      else {
        result(nil, false, Failure("TinyASR models aren’t available for this language."))
        return
      }
      let directory = TinyASR.modelsDirectory()
      do {
        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        // Let AVCapture's audio converter deliver 16 kHz mono float samples for tinyasr.
        output.audioSettings = [
          AVFormatIDKey: kAudioFormatLinearPCM,
          AVSampleRateKey: 16000.0,
          AVNumberOfChannelsKey: 1,
          AVLinearPCMBitDepthKey: 32,
          AVLinearPCMIsFloatKey: true,
          AVLinearPCMIsBigEndianKey: false,
          AVLinearPCMIsNonInterleaved: false,
        ]
        guard session.canAddInput(input) else {
          throw Failure("Cannot connect to " + device.localizedName)
        }
        session.addInput(input)
        guard session.canAddOutput(output) else {
          throw Failure("Cannot capture audio from " + device.localizedName)
        }
        session.addOutput(output)
        output.setSampleBufferDelegate(self, queue: queue)
        let engine = try TinyASREngine(
          language: code, pack: pack, directory: directory
        ) { text, final in result(text, final, nil) }
        self.engine = engine
        capture = session
        self.meter = meter
        onLevel = level
        lastUpdate = 0
        session.startRunning()
        if !session.isRunning {
          throw Failure(
            "Couldn't start " + device.localizedName
              + ". Choose another microphone in Voice settings.")
        }
      } catch {
        self.engine?.cancel()
        self.engine = nil
        capture?.stopRunning()
        capture = nil
        result(nil, false, Failure(error.localizedDescription))
      }
    }
  }
  struct Failure: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
  }
  private static func floatSamples(from buffer: CMSampleBuffer) -> [Float] {
    var needed = 0
    CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
      buffer, bufferListSizeNeededOut: &needed, bufferListOut: nil, bufferListSize: 0,
      blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
      flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: nil)
    guard needed > 0 else { return [] }
    let storage = UnsafeMutableRawPointer.allocate(byteCount: needed, alignment: 16)
    defer { storage.deallocate() }
    let list = UnsafeMutableAudioBufferListPointer(
      storage.assumingMemoryBound(to: AudioBufferList.self))
    var block: CMBlockBuffer?
    guard
      CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
        buffer, bufferListSizeNeededOut: nil, bufferListOut: storage.assumingMemoryBound(
          to: AudioBufferList.self), bufferListSize: needed, blockBufferAllocator: kCFAllocatorDefault,
        blockBufferMemoryAllocator: kCFAllocatorDefault,
        flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: &block
      ) == noErr, let first = list.first, let bytes = first.mData
    else { return [] }
    let count = Int(first.mDataByteSize) / MemoryLayout<Float>.size
    let pointer = bytes.assumingMemoryBound(to: Float.self)
    return Array(UnsafeBufferPointer(start: pointer, count: count))
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard output === capture?.outputs.first, let engine else { return }
    let samples = Self.floatSamples(from: buffer)
    guard !samples.isEmpty else { return }
    engine.push(samples)
    guard let onLevel else { return }
    if !meter {
      self.onLevel = nil
      onLevel(0)
      return
    }
    let now = ProcessInfo.processInfo.systemUptime
    if now - lastUpdate > 0.05 {
      lastUpdate = now
      var energy = 0.0
      for sample in samples { energy += Double(sample * sample) }
      let rms = sqrt(energy / Double(samples.count))
      let db = 20 * log10(max(rms, 1e-6))
      onLevel(min(1, max(0, (db + 60) / 48)))
    }
  }
  private func stop(finishEngine: Bool) {
    for output in capture?.outputs ?? [] {
      (output as? AVCaptureAudioDataOutput)?.setSampleBufferDelegate(nil, queue: nil)
    }
    capture?.stopRunning()
    capture = nil
    onLevel = nil
    if let engine {
      if finishEngine { engine.finish() } else { engine.cancel() }
      self.engine = nil
    }
  }
  func finish() { queue.async { self.stop(finishEngine: true) } }
  func reset() { queue.async { self.stop(finishEngine: false) } }
}

@MainActor
final class Session: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
  enum Phase { case idle, authorizing, starting, listening, finishing, thinking, speaking }
  @Published var phase = Phase.idle
  @Published var microphone = UserDefaults.standard.string(forKey: "microphone") ?? "" {
    didSet { UserDefaults.standard.set(microphone, forKey: "microphone") }
  }
  @Published var permission = ""
  @Published private(set) var downloadingPack: String?
  @Published private(set) var downloadProgress = 0.0
  private var modelDownloader: TinyASRModelDownloader?
  var downloadingModel: Bool { downloadingPack != nil }
  var permissionURL: URL {
    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
  }
  @Published var menuBarStart = UserDefaults.standard.bool(forKey: "menuBarStart") {
    didSet { UserDefaults.standard.set(menuBarStart, forKey: "menuBarStart") }
  }
  @Published var settings = false
  @Published var copied: UUID?
  @Published var draft = ""
  @Published var transcript = ""
  @Published var notice = ""
  @Published var level = 0.0
  @Published var turns: [Turn] = []
  private var otherDraft = ""
  @Published var dictate = true {
    didSet {
      guard oldValue != dictate else { return }
      let previous = draft
      draft = otherDraft
      otherDraft = previous
    }
  }
  @Published var aloud = UserDefaults.standard.object(forKey: "aloud") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(aloud, forKey: "aloud")
      if !aloud { silence() }
    }
  }
  @Published var language: String {
    didSet { UserDefaults.standard.set(language, forKey: "language") }
  }
  private var recorder: Recorder?
  private(set) var speaker: AVSpeechSynthesizer?
  var shortcut: Shortcut!
  private var currentSpeech: AVSpeechUtterance?
  private var token = UUID()
  @Published var pasteEnabled = AXIsProcessTrusted()
  @Published var previousApp: NSRunningApplication?
  @Published var autoPaste = UserDefaults.standard.object(forKey: "autoPaste") as? Bool ?? true {
    didSet { UserDefaults.standard.set(autoPaste, forKey: "autoPaste") }
  }
  private var target: PasteTarget?
  var destination: String? {
    if busy { return target?.name }
    guard autoPaste, let previousApp, !previousApp.isTerminated else { return nil }
    return previousApp.localizedName
  }
  private var global = false
  private var explicitStop = false
  var panel: TranscriptPanel?
  private var process: Process?
  private var pending = ""
  var busy: Bool { phase != .idle && phase != .speaking }
  var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
  override init() {
    let saved = UserDefaults.standard.string(forKey: "language") ?? "en-US"
    language = TinyASR.pack(for: saved) != nil ? saved : "en-US"
    super.init()
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(deactivated(_:)),
      name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(refreshPaste), name: NSApplication.didBecomeActiveNotification,
      object: nil)
    if CommandLine.arguments.contains("--setup-paste") {
      DispatchQueue.main.async { [weak self] in self?.enablePaste() }
    }
    shortcut = Shortcut { [weak self] down in
      if down { self?.begin(global: true) } else if self?.global == true { self?.finish() }
    }
    Logger(subsystem: "app.opendictation.desktop", category: "Startup").notice(
      "Global shortcut registered: \(self.shortcut.registered, privacy: .public)")
    NotificationCenter.default.addObserver(
      self, selector: #selector(cancel), name: NSApplication.willTerminateNotification, object: nil)
  }

  func begin(global: Bool = false) {
    guard !busy else { return }
    silence()
    hidePanel()
    explicitStop = false
    self.global = global
    if TinyASR.pack(for: language) == nil { language = "en-US" }
    refreshPaste()
    target = PasteTarget(
      global ? NSWorkspace.shared.frontmostApplication : (dictate && autoPaste ? previousApp : nil))
    notice = ""
    transcript = ""
    permission = ""
    let id = UUID()
    token = id
    if global { showPanel() }
    if let pack = TinyASR.pack(for: language), !TinyASR.isInstalled(pack) {
      let message =
        downloadingPack == pack
        ? "Downloading the \(TinyASR.title(for: pack)) model…"
        : "Download the language model in Voice settings to start dictating."
      endRecording(message)
      if !global { settings = true }
      return
    }
    checkAccess(id)
  }
  func downloadModel() {
    guard downloadingPack == nil, let pack = TinyASR.pack(for: language) else { return }
    guard !TinyASR.isInstalled(pack) else {
      notice = "Model already installed. Ready to dictate."
      return
    }
    guard !TinyASR.missingFiles(for: pack).isEmpty else { return }
    downloadingPack = pack
    downloadProgress = 0
    notice = ""
    guard
      let downloader = TinyASR.download(
        pack: pack,
        progress: { [weak self] fraction in
          DispatchQueue.main.async {
            guard let self, self.downloadingPack == pack else { return }
            self.downloadProgress = fraction
          }
        },
        completion: { [weak self] result in
          DispatchQueue.main.async {
            guard let self, self.downloadingPack == pack else { return }
            self.modelDownloader = nil
            self.downloadingPack = nil
            switch result {
            case .success:
              self.downloadProgress = 1
              self.notice = "Model downloaded. Ready to dictate."
            case .failure(let error):
              self.downloadProgress = 0
              self.notice = "Model download failed: " + error.localizedDescription
            }
          }
        })
    else {
      downloadingPack = nil
      return
    }
    modelDownloader = downloader
    downloader.start()
  }
  private func checkAccess(_ id: UUID) {
    guard token == id else { return }
    let mic = AVCaptureDevice.authorizationStatus(for: .audio)
    if mic != .authorized {
      permission = "Microphone"
      guard mic == .notDetermined else {
        fail("Enable Microphone for OpenDictation in Privacy & Security.")
        return
      }
      phase = .authorizing
      NSApp.activate(ignoringOtherApps: true)
      DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
        guard let self, self.token == id, self.phase == .authorizing else { return }
        self.fail("Check Microphone access in System Settings and try again.")
      }
      AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
        DispatchQueue.main.async { self?.checkAccess(id) }
      }
      return
    }
    permission = ""
    phase = .starting
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
      guard let self, self.token == id, self.phase == .starting else { return }
      self.fail("No microphone audio. Choose another input in Voice settings.")
    }
    let recorder = Recorder()
    self.recorder = recorder
    recorder.start(
      language: language, selection: microphone,
      meter: !global || NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }),
      level: { [weak self] value in
        DispatchQueue.main.async {
          guard let self, self.token == id else { return }
          if self.phase == .starting { self.phase = .listening }
          if self.level != value { self.level = value }
        }
      },
      result: { [weak self] text, isFinal, error in
        DispatchQueue.main.async {
          guard let self, self.token == id else { return }
          if let text { self.transcript = text }
          if isFinal {
            self.complete()
          } else if let failure = error as? Recorder.Failure {
            self.fail(failure.localizedDescription)
          } else if let error = error as NSError? {
            if self.phase == .starting {
              self.fail("Transcription couldn’t start. " + error.localizedDescription)
              return
            }
            if self.phase == .finishing && !self.transcript.isEmpty {
              self.complete()
            } else {
              self.fail(
                self.transcript.isEmpty
                  ? "No speech recognized. Check your input and try again."
                  : "Recording interrupted. Review your draft.")
            }
          }
        }
      })
  }
  func finish(userInitiated: Bool = true) {
    if phase == .authorizing && global {
      global = false
      hidePanel()
      token = UUID()
      phase = .idle
      notice = "Click the microphone in OpenDictation to finish setup."
      NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
      return
    }
    if phase == .starting {
      endRecording("Hold ⌥ Space until you see Listening, then speak.")
      return
    }
    if phase == .authorizing {
      cancel()
      return
    }
    guard phase == .listening else { return }
    explicitStop = userInitiated
    phase = .finishing
    recorder?.finish()
    let id = token
    DispatchQueue.main.asyncAfter(deadline: .now() + 30.0) { [weak self] in
      if self?.token == id { self?.complete() }
    }
  }
  private func complete() {
    let words = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty else {
      fail("No speech recognized. Try again.")
      return
    }
    if !global {
      draft = [text, words].filter { !$0.isEmpty }.joined(separator: " ")
    }
    if global || (dictate && target != nil) {
      guard let target else {
        copyText(words)
        endRecording("Copied • Press ⌘V to paste")
        return
      }
      // Invalidate late recognition callbacks before switching windows.
      let id = UUID()
      token = id
      phase = .finishing
      releaseRecorder()
      let restore = !global
      Task {
        guard self.token == id else { return }
        let message = await target.paste(words, restoreFocus: restore, valid: { self.token == id })
        guard self.token == id else { return }
        self.refreshPaste()
        self.endRecording(message)
      }
    } else {
      endRecording("")
      if !dictate && explicitStop {
        send()
      } else if !dictate {
        notice = "Recording ended. Review your message before sending."
      }
    }
  }
  private func fail(_ message: String) {
    if global && !transcript.isEmpty {
      copyText(transcript)
      endRecording("Recording interrupted • Partial text copied")
      return
    }
    if !transcript.isEmpty {
      draft = [text, transcript].filter { !$0.isEmpty }.joined(separator: " ")
    }
    endRecording(message)
  }
  private func releaseRecorder() {
    recorder?.reset()
    recorder = nil
  }
  private func endRecording(_ message: String) {
    token = UUID()
    target = nil
    releaseRecorder()
    phase = .idle
    transcript = ""
    level = 0
    notice = message
    if global {
      global = false
      let id = token
      DispatchQueue.main.asyncAfter(deadline: .now() + (message.isEmpty ? 0 : 2.5)) { [weak self] in
        if self?.token == id { self?.hidePanel() }
      }
    }
  }
  @objc func cancel() {
    if process?.isRunning == true { process?.terminate() }
    process = nil
    if phase == .thinking {
      draft = pending
      pending = ""
    }
    silence()
    endRecording("")
    hidePanel()
  }
  func send() {
    guard !busy, !text.isEmpty else { return }
    silence()
    guard let cli = Agent.cli else {
      notice = "Install Codex CLI and run codex login to start chatting."
      return
    }
    pending = text
    draft = ""
    notice = ""
    phase = .thinking
    hidePanel()
    let id = UUID()
    token = id
    do {
      process = try Agent.start(cli, input: Agent.prompt(pending, history: turns)) {
        [weak self] result in
        DispatchQueue.main.async {
          guard let self, self.token == id else { return }
          self.process = nil
          self.phase = .idle
          switch result {
          case .success(let answer):
            self.turns.append(Turn(self.pending, answer))
            if self.aloud { self.speak(answer) }
          case .failure(let error):
            self.draft = self.pending
            self.notice = error.localizedDescription
          }
          self.pending = ""
        }
      }
    } catch {
      draft = pending
      pending = ""
      phase = .idle
      notice = error.localizedDescription
    }
  }
  var question: String { pending }
  func speak(_ words: String) {
    guard !busy else { return }
    silence()
    let speaker = AVSpeechSynthesizer()
    speaker.delegate = self
    self.speaker = speaker
    let utterance = AVSpeechUtterance(string: words)
    utterance.voice = AVSpeechSynthesisVoice(language: language)
    currentSpeech = utterance
    phase = .speaking
    speaker.speak(utterance)
  }
  func silence() {
    currentSpeech = nil
    speaker?.delegate = nil
    speaker?.stopSpeaking(at: .immediate)
    speaker = nil
    if phase == .speaking { phase = .idle }
  }
  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
  ) {
    let identity = ObjectIdentifier(utterance)
    DispatchQueue.main.async { [weak self] in
      if self?.currentSpeech.map(ObjectIdentifier.init) == identity {
        self?.currentSpeech = nil
        self?.speaker?.delegate = nil
        self?.speaker = nil
        self?.phase = .idle
      }
    }
  }
}
