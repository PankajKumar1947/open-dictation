import SwiftUI

private let orange = Color(red: 0.94, green: 0.32, blue: 0.12)
private let ink = Color(red: 0.14, green: 0.15, blue: 0.16)
private let muted = Color(red: 0.39, green: 0.39, blue: 0.38)
private let paper = Color(red: 0.985, green: 0.979, blue: 0.962)

@main
enum OpenDictation {
  @MainActor static func main() {
    if #available(macOS 15, *), UserDefaults.standard.bool(forKey: "menuBarStart") {
      MenuBarLaunch.main()
    } else {
      StandardLaunch.main()
    }
  }
}

@MainActor private func mainWindow(_ session: Session) -> some Scene {
  Window("OpenDictation", id: "main") {
    Home(s: session).preferredColorScheme(.light)
  }
  .windowStyle(.hiddenTitleBar)
  .defaultSize(width: 660, height: 620)
  .commands { CommandGroup(replacing: .newItem) {} }
}

@MainActor private func statusMenu(_ session: Session) -> some Scene {
  MenuBarExtra("OpenDictation", systemImage: "waveform") { MenuContent(s: session) }
}

private struct StandardLaunch: App {
  @StateObject var model = Session()
  var body: some Scene {
    mainWindow(model)
    statusMenu(model)
  }
}

// Explicitly instantiate the session so the global shortcut works before opening a window.
@available(macOS 15, *)
private struct MenuBarLaunch: App {
  @StateObject var model = Session()
  var body: some Scene {
    mainWindow(model).restorationBehavior(.disabled).defaultLaunchBehavior(.suppressed)
    statusMenu(model)
  }
}

struct MenuContent: View {
  @ObservedObject var s: Session
  @Environment(\.openWindow) var open
  var body: some View {
    Button("Open OpenDictation") {
      open(id: "main")
      NSApp.activate(ignoringOtherApps: true)
    }
    if s.phase != .idle { Button("Stop") { s.cancel() } }
    if !s.pasteEnabled {
      Button("Enable automatic paste…") { s.enablePaste() }
    }
    Toggle("Speak replies", isOn: $s.aloud)
    if #available(macOS 15, *) {
      Toggle("Start in the menu bar", isOn: $s.menuBarStart)
    }
    Divider()
    Button("Quit OpenDictation") { NSApp.terminate(nil) }.keyboardShortcut("q")
  }
}

struct Wave: View {
  let level: Double
  var body: some View {
    Canvas { ctx, size in
      for i in 0...112 {
        let x = Double(i) / 112
        let d = abs(x - 0.5) * 2
        if d < 0.246 { continue }
        let envelope = exp(-pow((d - 0.43) / 0.21, 2))
        let ripple = abs(
          sin(Double(i) * 1.73 + level * 5) * 0.55 + sin(Double(i) * 0.42 + level * 3) * 0.45)
        let h = 3 + (9 + 64 * envelope) * (0.12 + ripple) * (1.06 - d) * (1.45 + level * 2)
        let rect = CGRect(x: x * (size.width - 3), y: (size.height - h) / 2, width: 3, height: h)
        ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(orange.opacity(1.13 - d)))
      }
    }.accessibilityHidden(true)
  }
}

struct Home: View {
  @ObservedObject var s: Session
  var listening: Bool { s.phase == .listening }
  var chatting: Bool { !s.dictate && (!s.turns.isEmpty || s.phase == .thinking) }
  var title: String {
    switch s.phase {
    case .authorizing: return "Allow " + s.permission
    case .starting: return "Starting microphone…"
    case .listening: return "Listening…"
    case .finishing: return "Finishing transcript…"
    case .thinking: return "Codex is thinking…"
    case .speaking: return "Speaking…"
    case .idle:
      return s.dictate
        ? (s.destination.map { "Dictate to " + $0 } ?? "Dictate a note") : "Talk to Codex"
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: "waveform").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
          .frame(width: 30, height: 30).background(orange, in: RoundedRectangle(cornerRadius: 9))
        Text("OpenDictation").font(.system(size: 17, weight: .semibold))
        Spacer()
        if !s.turns.isEmpty && !s.dictate {
          Button {
            s.silence()
            s.turns = []
            s.draft = ""
            s.notice = ""
          } label: {
            Label("New chat", systemImage: "square.and.pencil")
          }.disabled(s.busy).keyboardShortcut("n")
          Divider().frame(height: 16)
        }
        Button {
          s.settings.toggle()
        } label: {
          Image(systemName: "gearshape").font(.system(size: 17)).padding(5)
        }.help("Settings").keyboardShortcut(",").popover(isPresented: $s.settings) { preferences }
      }.padding(.bottom, 24)
      HStack(spacing: 3) {
        mode("AI chat", "bubble.left.and.bubble.right", false)
        mode("Dictation", "waveform", true)
      }.padding(4).background(ink.opacity(0.055), in: Capsule())
      if chatting {
        conversation
      } else {
        Spacer()
        ZStack {
          Wave(level: s.level)
          Circle().stroke(orange.opacity(0.12), lineWidth: 1).frame(width: 146, height: 146)
          Circle().fill(orange.opacity(0.09)).frame(width: 120, height: 120)
          mic(94)
        }.frame(height: 156)
        Text(title).font(.system(size: 28, weight: .semibold, design: .rounded)).padding(.top, 14)
        if s.phase == .authorizing {
          Text("Choose Allow in the macOS dialog.").foregroundStyle(muted)
        } else if s.phase == .starting {
          Text("Wait for Listening before speaking.").foregroundStyle(muted)
        } else if s.transcript.isEmpty {
          Text(
            listening
              ? (s.dictate
                ? (s.destination.map { "Stop to paste into " + $0 + "." }
                  ?? "Click stop to review your text.") : "Click stop to send your message.")
              : s.dictate
                ? (s.destination == nil
                  ? "Focus a chat box and hold ⌥ Space to dictate there."
                  : "Click the mic, then stop to paste without sending.")
                : "Click the mic to ask a question and hear the reply."
          )
          .foregroundStyle(muted).font(.system(size: 14)).padding(.top, 7)
        } else {
          Text(s.transcript).lineLimit(3).multilineTextAlignment(.center).padding(.top, 7)
        }
        if listening {
          Button("Cancel recording") { s.cancel() }.foregroundStyle(muted).padding(.top, 8)
            .keyboardShortcut(.cancelAction)
        }
        Spacer()
      }
      if !s.notice.isEmpty {
        Text(s.notice).foregroundStyle(muted).multilineTextAlignment(.center).padding(.bottom, 10)
      }
      if !s.permission.isEmpty && (s.phase == .authorizing || !s.notice.isEmpty) {
        Button("Open " + s.permission + " settings") {
          let url = s.permissionURL
          s.cancel()
          NSWorkspace.shared.open(url)
        }.foregroundStyle(orange).padding(.bottom, 10)
      }
      if !s.pasteEnabled {
        Button("Enable automatic paste in Accessibility") { s.enablePaste() }
          .foregroundStyle(orange).padding(.bottom, 10)
      }
      composer
      HStack {
        if !s.dictate {
          Toggle("Speak replies", isOn: $s.aloud).toggleStyle(.switch).controlSize(.small).tint(
            orange)
        } else {
          Toggle("Paste into previous app", isOn: $s.autoPaste).toggleStyle(.switch).controlSize(
            .small
          ).disabled(s.busy)
        }
        Spacer()
        if s.shortcut.registered {
          Text("Hold").foregroundStyle(muted)
          Text("⌥ Space").fontWeight(.medium).padding(.horizontal, 7).padding(.vertical, 3)
            .background(.white, in: RoundedRectangle(cornerRadius: 5)).overlay(
              RoundedRectangle(cornerRadius: 5).stroke(ink.opacity(0.14)))
          Text("to dictate anywhere").foregroundStyle(muted)
        } else {
          Text("⌥ Space unavailable").foregroundStyle(muted)
        }
      }.font(.system(size: 12)).padding(.top, 17)
    }
    .padding(.horizontal, 30).padding(.top, 12).padding(.bottom, 24)
    .frame(minWidth: 560, minHeight: 550).background(paper.ignoresSafeArea()).foregroundStyle(ink)
    .buttonStyle(.plain).tint(orange)
  }
  func mode(_ name: String, _ image: String, _ dictate: Bool) -> some View {
    Button {
      s.silence()
      s.dictate = dictate
      s.notice = ""
    } label: {
      Label(name, systemImage: image).font(.system(size: 13, weight: .medium)).frame(
        width: 126, height: 32
      ).foregroundStyle(s.dictate == dictate ? ink : muted)
        .background {
          if s.dictate == dictate {
            Capsule().fill(.white).shadow(color: .black.opacity(0.1), radius: 2, y: 1)
          }
        }
        .contentShape(Capsule())
    }.disabled(s.busy)
  }
  func mic(_ size: CGFloat) -> some View {
    Button {
      if listening {
        s.finish()
      } else if s.busy || s.phase == .speaking {
        s.cancel()
      } else {
        s.begin()
      }
    } label: {
      Image(systemName: s.phase == .idle ? "mic.fill" : "stop.fill")
        .font(.system(size: size * 0.4, weight: .medium)).foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(orange.gradient, in: Circle()).shadow(
          color: orange.opacity(0.22), radius: size * 0.09, y: size * 0.05)
    }.help(s.phase == .idle ? "Start recording" : "Stop").keyboardShortcut("r", modifiers: .command)
  }
  var composer: some View {
    HStack(spacing: 13) {
      if chatting { mic(36) }
      TextField(
        s.dictate ? "Your transcript…" : "Type a message to Codex…", text: $s.draft, axis: .vertical
      )
      .textFieldStyle(.plain).lineLimit(1...5).font(.system(size: 15)).disabled(s.busy)
      .onKeyPress(.return) {
        if s.dictate { return .ignored }
        s.send()
        return .handled
      }
      if s.dictate {
        Button {
          copyText(s.draft)
          s.notice = "Copied to clipboard"
        } label: {
          Label("Copy", systemImage: "doc.on.doc")
        }.disabled(s.text.isEmpty)
      } else {
        Button {
          s.send()
        } label: {
          Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold)).foregroundStyle(
            .white
          ).frame(width: 34, height: 34).background(
            s.text.isEmpty || s.busy ? ink.opacity(0.22) : orange, in: Circle())
        }.disabled(s.text.isEmpty || s.busy).help("Send to Codex")
      }
    }.padding(.leading, 16).padding(.trailing, 11).frame(minHeight: 58).padding(.vertical, 3)
      .background(.white, in: RoundedRectangle(cornerRadius: 19)).overlay(
        RoundedRectangle(cornerRadius: 19).stroke(ink.opacity(0.11))
      ).shadow(color: .black.opacity(0.035), radius: 5, y: 2)
  }
  var conversation: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 18) {
          ForEach(s.turns) { turn in
            bubble(turn.question)
            Text(turn.answer).textSelection(.enabled).lineSpacing(4)
            HStack(spacing: 16) {
              Button {
                s.speak(turn.answer)
              } label: {
                Image(systemName: "speaker.wave.2")
              }.disabled(s.busy).help("Read aloud")
              Button {
                copyText(turn.answer)
                s.copied = turn.id
              } label: {
                Image(systemName: s.copied == turn.id ? "checkmark" : "doc.on.doc")
              }.help("Copy answer")
            }.foregroundStyle(muted)
          }
          if s.phase == .thinking { bubble(s.question) }
          if !s.transcript.isEmpty { Text(s.transcript).foregroundStyle(muted) }
          if s.phase != .idle {
            HStack {
              Text(title).foregroundStyle(muted)
              if listening {
                Button("Cancel") { s.cancel() }.foregroundStyle(orange).keyboardShortcut(
                  .cancelAction)
              }
            }
          }
          Color.clear.frame(height: 1).id("bottom")
        }.padding(.vertical, 16).padding(.horizontal, 4).font(.system(size: 15))
      }.onAppear { proxy.scrollTo("bottom") }.onChange(of: s.phase) { proxy.scrollTo("bottom") }
        .onChange(of: s.transcript) { proxy.scrollTo("bottom") }
    }.padding(.vertical, 10)
  }
  func bubble(_ text: String) -> some View {
    Text(text).textSelection(.enabled).padding(12).background(
      orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 15)
    ).frame(maxWidth: .infinity, alignment: .trailing)
  }
  var preferences: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Voice settings").font(.headline)
      if #available(macOS 15, *) {
        Toggle("Start in the menu bar", isOn: $s.menuBarStart)
          .help("On the next launch, use the waveform menu to open this window.")
      }
      Picker("Microphone", selection: $s.microphone) {
        Text("Built-in when available").tag("")
        Text("System default").tag("system")
        ForEach(Recorder.microphones, id: \.uniqueID) { device in
          Text(device.localizedName).tag(device.uniqueID)
        }
      }.disabled(s.busy || s.downloadingModel)
      Picker("Language", selection: $s.language) {
        ForEach(
          [
            "en-US", "en-IN", "en-GB", "hi-IN", "mr-IN", "ur-PK", "es-ES", "pt-BR", "it-IT",
          ], id: \.self
        ) { code in
          Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
        }
      }.disabled(s.busy || s.downloadingModel)
      if let pack = TinyASR.pack(for: s.language) {
        if s.downloadingPack == pack {
          VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: s.downloadProgress)
            Text(
              "Downloading \(TinyASR.title(for: pack)) model… \(Int(s.downloadProgress * 100))%"
            )
            .font(.system(size: 12)).foregroundStyle(muted)
          }
        } else if TinyASR.isInstalled(pack) {
          Label("\(TinyASR.title(for: pack)) model installed", systemImage: "checkmark.circle")
            .font(.system(size: 12)).foregroundStyle(muted)
        } else {
          Text(
            "Download the \(TinyASR.title(for: pack)) model once (about \(TinyASR.downloadSizeLabel(for: pack)) MB). After that, dictation works offline with no recording time limit."
          )
          .font(.system(size: 12)).foregroundStyle(muted).fixedSize(
            horizontal: false, vertical: true)
          Button("Download model") { s.downloadModel() }
            .foregroundStyle(orange).disabled(s.downloadingModel)
        }
      }
      Divider()
      Text(
        "Hold Option + Space in another app. Release to copy and paste the transcript. Auto-paste requires Accessibility access."
      )
      if s.pasteEnabled {
        Label("Automatic paste enabled", systemImage: "checkmark.circle")
      } else {
        Button("Enable automatic paste") { s.enablePaste() }.foregroundStyle(orange)
      }
    }.fixedSize(horizontal: false, vertical: true).frame(width: 310).padding(20)
  }
}
