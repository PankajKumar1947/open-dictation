import Foundation

@main
struct TinyASRCheck {
  static func main() {
    var transcript = TinyASRTranscript()
    transcript.apply(
      json: #"[{"type":"partial","open":[{"text":"Hello,"}],"tail":[{"text":"world"}]}]"#)
    precondition(transcript.text == "Hello, world")
    transcript.apply(
      json:
        #"[{"type":"commit","words":[{"text":"Hello,"},{"text":"world."}]},{"type":"partial","open":[],"tail":[]}]"#
    )
    precondition(transcript.text == "Hello, world.")
    transcript.apply(
      json: #"[{"type":"replace","words":[{"text":"你好"},{"text":"世界","join":true}]}]"#)
    precondition(transcript.text == "你好世界")
    transcript.apply(json: "not json")
    precondition(transcript.text == "你好世界")

    precondition(TinyASR.language(for: "en-IN") == "en")
    precondition(TinyASR.language(for: "hi-IN") == "hi")
    precondition(TinyASR.pack(for: "en-US") == "en-es-it-pt")
    precondition(TinyASR.pack(for: "hi-IN") == "hi-mr-ur")
    precondition(TinyASR.pack(for: "mr-IN") == "hi-mr-ur")
    precondition(TinyASR.pack(for: "fr-FR") == nil)
    precondition(TinyASR.missingFiles(for: "en-es-it-pt").count == 2)
    precondition(!TinyASR.isInstalled("en-es-it-pt"))
    precondition(TinyASR.downloadSizeLabel(for: "en-es-it-pt") == "34")
    print("Passed TinyASR transcript assembly, language mapping and model availability checks.")
  }
}
