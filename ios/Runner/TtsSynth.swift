import AVFoundation
import Flutter

/// بيحوّل نص لملف WAV بصوت الموبايل. بنكتب لملف بدل ما نحكي مباشرة عشان
/// نحسب علو الصوت ونحرّك التم معه. الطلبات بتمشي وحدة ورا التانية.
final class TtsSynth: NSObject, AVSpeechSynthesizerDelegate {
  private struct Job {
    let text: String
    let path: String
    let language: String
    let voices: [String]
    let pitch: Float
    let rate: Float
    let result: FlutterResult
  }

  private let synth = AVSpeechSynthesizer()
  private let speaker = TtsSpeaker()
  private var jobs: [Job] = []
  private var current: Job?
  private var currentVoice = ""
  private var pcm = Data()
  private var sampleRate: Double = 22050
  private var watchdog: DispatchWorkItem?
  private var generation = 0

  override init() {
    super.init()
    synth.delegate = self
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "voices":
      let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ar") }
      result(
        voices.map { v -> [String: Any] in
          [
            "name": v.name, "locale": v.language, "id": v.identifier,
            "quality": v.quality.rawValue,
            "gender": v.gender == .male ? "male" : (v.gender == .female ? "female" : "unknown"),
          ]
        })
    case "synthesize":
      let args = call.arguments as? [String: Any] ?? [:]
      guard let text = args["text"] as? String, let path = args["path"] as? String else {
        result(FlutterError(code: "bad_args", message: "text/path missing", details: nil))
        return
      }
      jobs.append(
        Job(
          text: text, path: path,
          language: args["language"] as? String ?? "ar",
          voices: args["voices"] as? [String] ?? [],
          pitch: (args["pitch"] as? NSNumber)?.floatValue ?? 1.0,
          rate: (args["rate"] as? NSNumber)?.floatValue ?? 1.0,
          result: result))
      runNext()
    case "speak":
      // احتياط: بيحكي النص مباشرة إذا الكتابة لملف ما زبطت
      let args = call.arguments as? [String: Any] ?? [:]
      let text = args["text"] as? String ?? ""
      let (utterance, _) = makeUtterance(
        text: text,
        language: args["language"] as? String ?? "ar",
        voices: args["voices"] as? [String] ?? [],
        pitch: (args["pitch"] as? NSNumber)?.floatValue ?? 1.0,
        rate: (args["rate"] as? NSNumber)?.floatValue ?? 1.0)
      speaker.speak(utterance, maxSeconds: 8 + Double(text.count) * 0.15, result: result)
    case "stop":
      speaker.stop()
      result(nil)
    case "status":
      let arabic = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ar") }
      result([
        "ready": true, "engine": "AVSpeechSynthesizer", "engines": [String](),
        "arabicVoices": arabic.count, "arabicInstalled": arabic.count,
        "arabicLanguage": arabic.isEmpty ? "missing_data" : "available",
      ])
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func pickVoice(language: String, preferred: [String]) -> AVSpeechSynthesisVoice? {
    let base = language.lowercased().components(separatedBy: "-").first ?? "ar"
    let all = AVSpeechSynthesisVoice.speechVoices().filter {
      $0.language.lowercased().hasPrefix(base)
    }
    for p in preferred where !p.isEmpty {
      if let v = all.first(where: {
        $0.identifier == p || $0.name.caseInsensitiveCompare(p) == .orderedSame
      }) {
        return v
      }
      if let v = all.first(where: { $0.name.lowercased().contains(p.lowercased()) }) {
        return v
      }
    }
    // صوت ختيار: بنفضّل صوت رجالي وأعلى جودة متوفرة
    let male = all.filter { $0.gender == .male }
    let pool = male.isEmpty ? all : male
    return pool.max(by: { $0.quality.rawValue < $1.quality.rawValue })
      ?? AVSpeechSynthesisVoice(language: language)
  }

  private func makeUtterance(
    text: String, language: String, voices: [String], pitch: Float, rate: Float
  ) -> (AVSpeechUtterance, String) {
    let utterance = AVSpeechUtterance(string: text)
    let voice = pickVoice(language: language, preferred: voices)
    utterance.voice = voice
    utterance.pitchMultiplier = min(max(pitch, 0.5), 2.0)
    utterance.rate = min(
      max(AVSpeechUtteranceDefaultSpeechRate * rate, AVSpeechUtteranceMinimumSpeechRate),
      AVSpeechUtteranceMaximumSpeechRate)
    return (utterance, voice?.name ?? language)
  }

  private func runNext() {
    guard current == nil, !jobs.isEmpty else { return }
    let job = jobs.removeFirst()
    current = job
    pcm = Data()
    generation += 1
    let gen = generation

    let (utterance, voiceName) = makeUtterance(
      text: job.text, language: job.language, voices: job.voices, pitch: job.pitch, rate: job.rate)
    currentVoice = voiceName

    synth.write(utterance) { [weak self] buffer in
      // لازم ننسخ العينات هون: ذاكرة الـ buffer بتنعاد بعد ما نرجع
      guard let pcmBuffer = buffer as? AVAudioPCMBuffer else { return }
      let isEnd = pcmBuffer.frameLength == 0
      let rate = pcmBuffer.format.sampleRate
      let data = isEnd ? Data() : TtsSynth.int16Mono(pcmBuffer)
      DispatchQueue.main.async {
        self?.received(data, sampleRate: rate, isEnd: isEnd, generation: gen)
      }
    }
    armWatchdog(seconds: 6, generation: gen)
  }

  private func received(_ data: Data, sampleRate rate: Double, isEnd: Bool, generation gen: Int) {
    guard gen == generation, current != nil else { return }
    if isEnd {
      finish(generation: gen)
      return
    }
    if rate > 0 { sampleRate = rate }
    pcm.append(data)
    // احتياط: إذا ما إجا buffer النهاية، بنعتبرها خلصت بعد سكوت قصير
    armWatchdog(seconds: 1.5, generation: gen)
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    let gen = generation
    DispatchQueue.main.async { [weak self] in
      guard let self = self, !self.pcm.isEmpty else { return }
      self.finish(generation: gen)
    }
  }

  private func armWatchdog(seconds: Double, generation gen: Int) {
    watchdog?.cancel()
    let item = DispatchWorkItem { [weak self] in
      self?.finish(generation: gen)
    }
    watchdog = item
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
  }

  private func finish(generation gen: Int) {
    guard gen == generation, let job = current else { return }
    watchdog?.cancel()
    watchdog = nil
    current = nil
    if pcm.isEmpty {
      synth.stopSpeaking(at: .immediate)
      job.result(FlutterError(code: "tts_failed", message: "ما طلع صوت من خدمة الموبايل", details: nil))
    } else {
      let url = URL(fileURLWithPath: job.path)
      do {
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try TtsSynth.wav(pcm: pcm, sampleRate: Int(sampleRate)).write(to: url)
        job.result(["path": job.path, "voice": currentVoice])
      } catch {
        job.result(FlutterError(code: "tts_failed", message: error.localizedDescription, details: nil))
      }
    }
    pcm = Data()
    runNext()
  }

  private static func int16Mono(_ buffer: AVAudioPCMBuffer) -> Data {
    let frames = Int(buffer.frameLength)
    let stride = max(Int(buffer.stride), 1)
    var out = [Int16](repeating: 0, count: frames)
    switch buffer.format.commonFormat {
    case .pcmFormatFloat32:
      if let ch = buffer.floatChannelData {
        for i in 0..<frames {
          let v = max(-1, min(1, ch[0][i * stride]))
          out[i] = Int16(v * 32767)
        }
      }
    case .pcmFormatInt16:
      if let ch = buffer.int16ChannelData {
        for i in 0..<frames { out[i] = ch[0][i * stride] }
      }
    case .pcmFormatInt32:
      if let ch = buffer.int32ChannelData {
        for i in 0..<frames { out[i] = Int16(truncatingIfNeeded: ch[0][i * stride] >> 16) }
      }
    default:
      break
    }
    return out.withUnsafeBufferPointer { Data(buffer: $0) }
  }

  private static func wav(pcm: Data, sampleRate: Int) -> Data {
    var d = Data()
    func ascii(_ s: String) { d.append(contentsOf: Array(s.utf8)) }
    func u32(_ v: UInt32) {
      var x = v.littleEndian
      withUnsafeBytes(of: &x) { d.append(contentsOf: $0) }
    }
    func u16(_ v: UInt16) {
      var x = v.littleEndian
      withUnsafeBytes(of: &x) { d.append(contentsOf: $0) }
    }
    ascii("RIFF")
    u32(UInt32(36 + pcm.count))
    ascii("WAVE")
    ascii("fmt ")
    u32(16)
    u16(1)  // PCM
    u16(1)  // mono
    u32(UInt32(sampleRate))
    u32(UInt32(sampleRate * 2))
    u16(2)
    u16(16)
    ascii("data")
    u32(UInt32(pcm.count))
    d.append(pcm)
    return d
  }
}

/// بيحكي النص مباشرة (احتياط)، وبيرد true لما يخلص أو false إذا انقطع أو طوّل.
final class TtsSpeaker: NSObject, AVSpeechSynthesizerDelegate {
  private let synth = AVSpeechSynthesizer()
  private var current: AVSpeechUtterance?
  private var pending: FlutterResult?
  private var timeout: DispatchWorkItem?

  override init() {
    super.init()
    synth.delegate = self
  }

  func speak(_ utterance: AVSpeechUtterance, maxSeconds: Double, result: @escaping FlutterResult) {
    finish(false)
    if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    current = utterance
    pending = result
    let item = DispatchWorkItem { [weak self] in
      self?.synth.stopSpeaking(at: .immediate)
      self?.finish(false)
    }
    timeout = item
    DispatchQueue.main.asyncAfter(deadline: .now() + maxSeconds, execute: item)
    synth.speak(utterance)
  }

  func stop() {
    finish(false)
    synth.stopSpeaking(at: .immediate)
  }

  private func finish(_ ok: Bool) {
    timeout?.cancel()
    timeout = nil
    current = nil
    let r = pending
    pending = nil
    r?(ok)
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, utterance === self.current else { return }
      self.finish(true)
    }
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, utterance === self.current else { return }
      self.finish(false)
    }
  }
}
