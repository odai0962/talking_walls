import ARKit
import AVFoundation
import Flutter
import UIKit

/// صورة مرجع لحيط: ملفها وعرض الجزء المتعرّف عليه بالمتر.
struct RefImageSpec {
  let asset: String
  let widthMeters: CGFloat
}

/// جزء من الوجه فوق الرسمة. x وy مركز الجزء، وw وh حجمه، كلهم كنسبة من
/// عرض وطول صورة المرجع (0..1). kind: eye / mouth / hand / restore
struct FacePartSpec {
  let kind: String
  let asset: String
  let x: CGFloat
  let y: CGFloat
  let w: CGFloat
  let h: CGFloat
  let flipX: Bool
  /// sticker: صورة فوق الرسمة. warp: الرسمة نفسها بتتحرك (عين أو تم).
  var style: String = "sticker"
  /// ميلان خط العين أو الشفايف بالرسمة (للـ 3D).
  var tilt: CGFloat = 0
  /// قوس خط الشفايف: قديش الزوايا أوطى من النص.
  var bow: CGFloat = 0
  /// بؤبؤ كبير بيتحرك لحاله فوق بياض العين: x, y, w, h (صفر = العين كلها بتنمدّ).
  var iris: SIMD4<Float> = .zero
  /// التم مغطّى بالشنب: ما بينفتح، الشنب بيرتفع واللحية بتنزل.
  var covered: Bool = false

  var isWarp: Bool { return style == "warp" }
}

/// الرسمة بتطلع 3D: ملف العمق، وقديش بتطلع (نسبة من عرضها)، ومكان الرقبة.
struct ReliefSpec {
  let asset: String
  let depth: CGFloat
  let neckX: CGFloat
  let neckY: CGFloat
  let light: CGFloat
  /// الحروف حوالين التم بتلمع وهو بيحكي (0 = بلا).
  let glint: CGFloat
  /// جفن من حروف: قديش تحت العين بناخد جلده (بطول العين). 0 = جفن ممدود عادي.
  let lid: CGFloat
  /// الهوا بالقماش اللي برا الوجه (نسبة من العرض).
  let wind: Float
  /// وين بيطلّع عشان عيونه تيجي بعيون اللي قدّامه (-1..1).
  let front: Float
  /// إشي جنبه بيطلّع عليه لما يسكت (-1 شمال، 1 يمين، 0 = ما في).
  let glance: Float
  /// عمود واقف قدّام الرسمة: x، بُعده عن الحيط، نص عرضه (نسبة من عرضها). فاضي = ما في.
  let post: [Float]

  /// قديش الجزء p مكشوف للكاميرا (1 = كله، 0 = العمود قدّامه). نفس inView بأندرويد.
  func inView(_ p: FacePartSpec, eyeX: Float, eyeOut: Float) -> Float {
    if post.count < 3 || eyeOut <= post[1] { return 1 }
    let x = Float(p.x)
    let half: Float = 0.5 * Float(p.w)
    let s: Float = post[1] / eyeOut
    let crossing: Float = x + (eyeX - x) * s
    let gap: Float = abs(crossing - post[0]) - post[2] - half * (1 - s)
    let t: Float = min(max((gap - 0.01) / 0.03, 0), 1)
    return t * t * (3 - 2 * t)
  }
}

/// مجسّم مش رسمة: asset شكله ومفاصله، و views للتعرّف عليه من أي جهة.
struct StatueSpec {
  let asset: String
  let views: String
}

struct WallSpec {
  let id: String
  let images: [RefImageSpec]
  let parts: [FacePartSpec]
  let relief: ReliefSpec?
  let statue: StatueSpec?
}

/// حالة الوجه اللي بتبعتها Flutter، والرسّام بيقرأها كل فريم.
struct FaceValues {
  var wallId: String? = nil
  var visible = false
  var face: Float = 0
  var restore: Float = 0
  var mouth: Float = 0
  var thinking = false
  var glance = false
  /// بنات النافورة: لكل وحدة شغّالة [مين، شو بتعمل، من قديش، طوله، بتحكي، فتحة التم].
  var acts: [Float] = []
  /// بيزيد مع كل رسالة، عشان الرسّام يعرف إنها جديدة.
  var serial = 0
}

final class FaceState {
  private let lock = NSLock()
  private var current = FaceValues()

  var values: FaceValues {
    get {
      lock.lock()
      defer { lock.unlock() }
      return current
    }
    set {
      lock.lock()
      current = newValue
      lock.unlock()
    }
  }
}

/// الجسر بين Flutter والكود الأصلي على آيفون (نفس قنوات أندرويد):
///  - talking_walls/ar        : أوامر
///  - talking_walls/ar_events : أحداث (حيط انعرف/ضاع، أخطاء)
///  - talking_walls/tts       : تحويل نص لملف صوت
///  - talking_walls/ar_view   : شاشة الكاميرا
final class WallsNativePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let registrar: FlutterPluginRegistrar
  private var eventSink: FlutterEventSink?
  private let tts = TtsSynth()
  private(set) var walls: [WallSpec] = []
  let face = FaceState()
  weak var currentView: ArWallView?

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    super.init()
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = WallsNativePlugin(registrar: registrar)
    let ar = FlutterMethodChannel(name: "talking_walls/ar", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: ar)

    let events = FlutterEventChannel(
      name: "talking_walls/ar_events", binaryMessenger: registrar.messenger())
    events.setStreamHandler(instance)

    let ttsChannel = FlutterMethodChannel(
      name: "talking_walls/tts", binaryMessenger: registrar.messenger())
    let synth = instance.tts
    ttsChannel.setMethodCallHandler { call, result in
      synth.handle(call, result: result)
    }

    registrar.register(ArWallViewFactory(plugin: instance), withId: "talking_walls/ar_view")
    registrar.publish(instance)
  }

  // MARK: events

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  func sendEvent(_ map: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(map)
    }
  }

  func sendError(_ code: String, _ message: String) {
    NSLog("TalkingWalls error \(code): \(message)")
    sendEvent(["type": "error", "code": code, "message": message])
  }

  func sendWarning(_ message: String) {
    NSLog("TalkingWalls warning: \(message)")
    sendEvent(["type": "warning", "message": message])
  }

  // MARK: methods

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "checkSupport":
      result(ARWorldTrackingConfiguration.isSupported)
    case "cameraPermission":
      switch AVCaptureDevice.authorizationStatus(for: .video) {
      case .authorized:
        result(true)
      case .notDetermined:
        AVCaptureDevice.requestAccess(for: .video) { granted in
          DispatchQueue.main.async { result(granted) }
        }
      default:
        result(false)
      }
    case "openSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
      }
      result(true)
    case "configure":
      let args = call.arguments as? [String: Any] ?? [:]
      walls = Self.parseWalls(args["walls"] as? [[String: Any]] ?? [])
      result(walls.count)
    case "setFace":
      let args = call.arguments as? [String: Any] ?? [:]
      var v = FaceValues()
      v.wallId = args["wall"] as? String
      v.visible = (args["visible"] as? NSNumber)?.boolValue ?? false
      v.face = (args["face"] as? NSNumber)?.floatValue ?? 0
      v.restore = (args["restore"] as? NSNumber)?.floatValue ?? 0
      v.mouth = (args["mouth"] as? NSNumber)?.floatValue ?? 0
      v.thinking = (args["thinking"] as? NSNumber)?.boolValue ?? false
      v.glance = (args["glance"] as? NSNumber)?.boolValue ?? false
      v.acts = (args["acts"] as? [Any] ?? []).map { Float(Self.number($0)) }
      v.serial = face.values.serial + 1
      face.values = v
      result(nil)
    case "restartTracking":
      currentView?.restartTracking()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func number(_ any: Any?) -> CGFloat {
    if let n = any as? NSNumber { return CGFloat(n.doubleValue) }
    return 0
  }

  private static func parseWalls(_ raw: [[String: Any]]) -> [WallSpec] {
    raw.compactMap { w in
      guard let id = w["id"] as? String else { return nil }
      let images = (w["images"] as? [[String: Any]] ?? []).compactMap { i -> RefImageSpec? in
        guard let asset = i["asset"] as? String else { return nil }
        return RefImageSpec(asset: asset, widthMeters: number(i["widthMeters"]))
      }
      let parts = (w["parts"] as? [[String: Any]] ?? []).compactMap { p -> FacePartSpec? in
        guard let kind = p["kind"] as? String, let asset = p["asset"] as? String else { return nil }
        let i = (p["iris"] as? [Any] ?? []).map { Float(number($0)) }
        return FacePartSpec(
          kind: kind, asset: asset,
          x: number(p["x"]), y: number(p["y"]), w: number(p["w"]), h: number(p["h"]),
          flipX: (p["flipX"] as? NSNumber)?.boolValue ?? false,
          style: p["style"] as? String ?? "sticker", tilt: number(p["tilt"]), bow: number(p["bow"]),
          iris: i.count == 4 ? SIMD4<Float>(i[0], i[1], i[2], i[3]) : .zero,
          covered: (p["covered"] as? NSNumber)?.boolValue ?? false)
      }
      var relief: ReliefSpec? = nil
      if let r = w["relief"] as? [String: Any], let asset = r["asset"] as? String {
        relief = ReliefSpec(
          asset: asset, depth: number(r["depth"]), neckX: number(r["neckX"]), neckY: number(r["neckY"]),
          light: number(r["light"]), glint: number(r["glint"]), lid: number(r["lid"]),
          wind: Float(number(r["wind"])), front: Float(number(r["front"])), glance: Float(number(r["glance"])),
          post: (r["post"] as? [Any] ?? []).map { Float(number($0)) })
      }
      var statue: StatueSpec? = nil
      if let s = w["statue"] as? [String: Any], let asset = s["asset"] as? String, let views = s["views"] as? String {
        statue = StatueSpec(asset: asset, views: views)
      }
      return WallSpec(id: id, images: images, parts: parts, relief: relief, statue: statue)
    }
  }

  /// بيقرأ أي ملف من ملفات Flutter (assets).
  func loadData(_ asset: String) -> Data? {
    let key = registrar.lookupKey(forAsset: asset)
    guard let path = Bundle.main.path(forResource: key, ofType: nil),
      let data = try? Data(contentsOf: URL(fileURLWithPath: path))
    else {
      sendWarning("ما لقيت الملف \(asset)")
      return nil
    }
    return data
  }

  /// بيقرأ صورة من ملفات Flutter (assets).
  func loadImage(_ asset: String) -> UIImage? {
    let key = registrar.lookupKey(forAsset: asset)
    guard let path = Bundle.main.path(forResource: key, ofType: nil) else {
      sendWarning("ما لقيت الصورة \(asset)")
      return nil
    }
    return UIImage(contentsOfFile: path)
  }
}
