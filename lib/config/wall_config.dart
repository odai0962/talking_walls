import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../audio/scene.dart';
import '../chat/knowledge.dart';
import '../voice/local_voice.dart';

/// كل ملفات الحيطان بهاد المجلد (بدون مجلدات فرعية).
const String wallsDir = 'assets/walls/';
const String faceDir = 'assets/face/';
const String brainDir = 'assets/brain/';
/// تسجيل ناس حقيقيين: `<id>.txt` بنفس شكل ملفات assets/brain، وقبل كل جواب اسم ملف صوته.
/// ما بينرفع على GitHub، فإذا مش موجود الحيط بيشتغل عادي بلاه (شوف README تبع المجلد).
const String realDir = 'assets/voice/real/';
const String configPath = '${wallsDir}walls.json';

enum WallType { story, chat }

/// إعدادات الصوت (نص ← صوت): الصوت المجاني جوّا التطبيق، وصوت الموبايل احتياط.
class VoiceSpec {
  const VoiceSpec({
    this.language = 'ar',
    this.voices = const [],
    this.pitch = 0.85,
    this.rate = 0.9,
    this.engine = 'kareem',
    this.enginePitch = 1,
    this.engineRate = 1,
    this.bedouin = false,
    this.said,
  });

  /// `"said": "lady"`: صوت كل جمله المكتوبة مسجّلة من قبل (tools/voices، والملفات بـ assets/voice/said/).
  /// المحرّك (engine) بيضل للكلام الجديد بس، اللي النموذج بيألّفه.
  final String? said;

  /// الصوت المحلي: kareem (رجّال)، nabra (بنت)، أو phone (صوت الموبايل بس).
  final String engine;
  final double enginePitch;
  final double engineRate;

  /// `"dialect": "bedouin"`: لفظ بدوي (ق = گ).
  final bool bedouin;

  bool get isLocal => engine != 'phone';

  final String language;

  /// أسماء أصوات مفضّلة بالترتيب (الاسم كامل أو جزء منه).
  final List<String> voices;
  final double pitch;
  final double rate;

  factory VoiceSpec.fromJson(Map<String, dynamic>? j, [VoiceSpec? base]) {
    final b = base ?? const VoiceSpec();
    if (j == null) return b;
    final local = j['local'] as Map<String, dynamic>? ?? const {};
    return VoiceSpec(
      engine: local['engine'] as String? ?? b.engine,
      enginePitch: (local['pitch'] as num?)?.toDouble() ?? b.enginePitch,
      engineRate: (local['rate'] as num?)?.toDouble() ?? b.engineRate,
      bedouin: local['dialect'] == null ? b.bedouin : local['dialect'] == 'bedouin',
      said: j['said'] as String? ?? b.said,
      language: j['language'] as String? ?? b.language,
      voices: (j['voices'] as List?)?.cast<String>() ?? b.voices,
      pitch: (j['pitch'] as num?)?.toDouble() ?? b.pitch,
      rate: (j['rate'] as num?)?.toDouble() ?? b.rate,
    );
  }

  String get cacheKey => '$language|${voices.join(",")}|$pitch|$rate';
  String get localKey => 'v${LocalVoice.version}.${LocalVoice.speech}|$engine|$enginePitch|$engineRate${bedouin ? '|bedouin' : ''}';
}

/// جملة بيحكيها الحيط: يا ملف صوت مسجّل، يا نص بيتحول لصوت.
class LineSpec {
  const LineSpec({this.text, this.audio});

  final String? text;

  /// مسار كامل داخل assets
  final String? audio;

  bool get isEmpty => (text == null || text!.trim().isEmpty) && audio == null;

  static LineSpec? fromJson(Object? j) {
    if (j == null) return null;
    if (j is String) return LineSpec(text: j);
    final m = j as Map<String, dynamic>;
    final audio = m['audio'] as String?;
    return LineSpec(
      text: m['text'] as String?,
      audio: audio == null ? null : resolveAsset(audio),
    );
  }
}

/// جزء من الوجه. x وy مركزه، وw عرضه، وh طوله، كلهم نسبة من صورة المرجع.
///
/// style:
///  - sticker: صورة (عين أو تم مرسومين) بتنحط فوق الرسمة.
///  - warp: الرسمة نفسها بتتحرك: عيونها بترمش وتمها بينفتح. هون x,y مركز
///    العين (أو خط الشفايف للتم)، وw عرضها، وh طول العين المفتوحة (أو قديش
///    التم بينفتح لآخره).
class FacePartSpec {
  const FacePartSpec({
    required this.kind,
    required this.asset,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.flipX = false,
    this.style = 'sticker',
    this.tilt = 0,
    this.bow = 0,
    this.iris = const [],
    this.covered = false,
  });

  final String kind; // eye / mouth / hand / restore
  final String asset;
  final double x, y, w, h;
  final bool flipX;
  final String style;

  /// ميلان خط العين أو الشفايف بالرسمة (قديش y بيزيد لما x يزيد). للـ 3D بس.
  final double tilt;

  /// قوس خط الشفايف: قديش زوايا التم أوطى من نصه (موجب: التم مقوّس لفوق).
  final double bow;

  /// بؤبؤ كبير مرسوم (x, y, w, h): بيتحرك لحاله فوق بياض العين. فاضي = العين كلها بتنمدّ شوي.
  final List<double> iris;

  /// التم مغطّى بالشنب واللحية: ما بينفتح، الشنب بيرتفع واللحية بتنزل.
  final bool covered;

  bool get isWarp => style == 'warp';

  Map<String, Object?> toNative() => {
        'kind': kind,
        'style': style,
        'asset': asset,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'flipX': flipX,
        'tilt': tilt,
        'bow': bow,
        if (iris.isNotEmpty) 'iris': iris,
        if (covered) 'covered': true,
      };
}

/// الرسمة بتطلع 3D من الحيط: ملف العمق (من tools/prepare_wall.py) وقديش بتطلع.
class ReliefSpec {
  const ReliefSpec({
    required this.asset,
    this.depth = 0.12,
    this.neckX = 0.5,
    this.neckY = 0.8,
    this.light = 0.35,
    this.glint = 0,
    this.lid = 0,
    this.wind = 0,
    this.front = 0,
    this.glance = 0,
    this.glanceWord,
    this.post = const [],
  });

  final String asset;

  /// أعلى نقطة (الأنف) قديش بتبعد عن الحيط، كنسبة من عرض الرسمة.
  final double depth;

  /// مكان الرقبة: الراس بيتحرك حواليها.
  final double neckX, neckY;

  /// قوة الإضاءة الخفيفة على الوجه وهو طالع (0 = بلا).
  final double light;

  /// الحروف (الدهان الفاتح) حوالين التم بتلمع شوي وهو بيحكي (0 = بلا).
  final double glint;

  /// للوجه المرسوم من حروف: الجفن بياخد حروفه من تحت العين بهالبُعد (بطول العين).
  /// 0 = الجفن بينمدّ من فوق العين.
  final double lid;

  /// الهوا بالقماش (اللي برا الوجه): قديش بيتحرك، كنسبة من عرض الرسمة (0 = بلا).
  final double wind;

  /// وين لازم يطلّع (-1..1) عشان عيونه تيجي بعيون اللي قدّامه، إذا مرسوم وهو بيطلّع عالجنب.
  final double front;

  /// إشي جنبه بيطلّع عليه لما يسكت (-1 شمال، 1 يمين، 0 = ما في).
  final double glance;

  /// وبيطلّع عليه كمان لما يجيب سيرته (مثلاً "الجمل").
  final String? glanceWord;

  /// عمود واقف قدّام الرسمة: مكانه (x)، وبُعده عن الحيط، ونص عرضه، كلهم كنسبة من عرض الرسمة.
  /// لما يصير بين الكاميرا والعين (أو التم)، بترجع زي ما هي مرسومة. فاضي = ما في عمود.
  final List<double> post;

  Map<String, Object?> toNative() => {
        'asset': asset,
        'depth': depth,
        'neckX': neckX,
        'neckY': neckY,
        'light': light,
        'glint': glint,
        'lid': lid,
        'wind': wind,
        'front': front,
        'glance': glance,
        if (post.isNotEmpty) 'post': post,
      };
}

class RefImageSpec {
  const RefImageSpec(this.asset, this.widthMeters);

  final String asset;
  final double widthMeters;
}

/// وحدة من بنات النافورة: اسمها، وصوتها، وشو بتحكي وبتعمل. ترتيبهم زي ترتيبهم بملف المجسّم.
class FigureSpec {
  const FigureSpec({required this.name, required this.voice, required this.line, this.gesture = Gesture.answer});

  final String name;
  final VoiceSpec voice;
  final LineSpec line;
  final Gesture gesture;
}

/// مجسّم (مش رسمة على حيط): الكاميرا بتعرفه من أي جهة، والبنات اللي عليه بيتحركوا.
/// الملفين من tools/prepare_statue.py.
class StatueSpec {
  const StatueSpec({required this.asset, required this.views});

  /// الشكل والمفاصل والألوان.
  final String asset;

  /// كيف شكله من كل جهة، للتعرّف.
  final String views;

  Map<String, Object?> toNative() => {'asset': asset, 'views': views};
}

class WallSpec {
  WallSpec({
    required this.id,
    required this.name,
    required this.artist,
    required this.type,
    required this.images,
    required this.parts,
    required this.voice,
    this.relief,
    this.statue,
    this.figures = const [],
    this.together,
    this.story,
    this.lines = const {},
    this.persona,
    this.knowledge,
    this.real = const {},
    this.manualTrigger = false,
    this.restoreSeconds = 0,
  });

  final String id;
  final String name;
  final String artist;
  final WallType type;
  final List<RefImageSpec> images;
  final List<FacePartSpec> parts;
  final VoiceSpec voice;

  /// إذا موجود، الرسمة بتطلع 3D من الحيط بدل ما تتحرك وهي مستوية.
  final ReliefSpec? relief;

  final StatueSpec? statue;

  /// إذا مش فاضي: القصة بيحكوها هدول بالدور، وبيبلّشوا من اللي قدّام الكاميرا.
  final List<FigureSpec> figures;

  /// وبالآخر بيحكوها كلهم مع بعض.
  final LineSpec? together;

  /// بتنعرف من الكاميرا (إلها صورة مرجع أو مجسّم).
  bool get isSeen => images.isNotEmpty || statue != null;

  /// قصة الحيط (لحيطان القصة، ولحيط المحادثة لما المايك مرفوض).
  final LineSpec? story;

  /// جمل جاهزة لحيط المحادثة: greeting, offline, didntHear, notClear, slow, confused
  final Map<String, LineSpec> lines;

  /// نص شخصية حيط المحادثة (بعد ما نعبّي {{name}} و{{artist}}).
  final String? persona;

  /// اللي بيعرفه الحيط (assets/brain/). إذا موجود، الحيط بيرد على الناس.
  final Knowledge? knowledge;

  bool get canChat => knowledge != null;

  /// الجمل اللي إلها تسجيل حقيقي (النص ← ملف الصوت)، من [realDir].
  final Map<String, String> real;

  /// زر مخفي بيشغّل صوت هاد الحيط بدون تعرّف (حل احتياطي للنافورة).
  final bool manualTrigger;

  /// إذا الحيط فيه رسمة بترجع (restore)، قديش بتاخذ لتبين.
  final double restoreSeconds;

  bool get hasRestore => parts.any((p) => p.kind == 'restore');

  Map<String, Object?> toNative() => {
        'id': id,
        'images': [
          for (final i in images) {'asset': i.asset, 'widthMeters': i.widthMeters},
        ],
        'parts': [for (final p in parts) p.toNative()],
        'relief': relief?.toNative(),
        'statue': statue?.toNative(),
      };
}

/// النموذج المجاني اللي بينزل على الموبايل.
class BrainSpec {
  const BrainSpec({
    this.name = 'Jais 3 0.9B',
    this.url =
        'https://huggingface.co/IFM/Jais-3-0.9B-GGUF/resolve/f8a89a2434489e7de33ef3d21e2d0949424f396d/Jais-3-0.9B-Q4_K_M.gguf',
    this.bytes = 666192384,
    this.sha256 = 'e56a4b769c397a1fd2620cf1eec94513debb1664092d0dfad4af01083c2ac3b0',
    this.timeoutSeconds = 25,
  });

  final String name;
  final String url;
  final int bytes;

  /// بصمة الملف: إذا نزل ناقص أو تغيّر ما بيشتغل.
  final String sha256;

  /// الموبايلات القديمة أبطأ، فالوقت الأقصى أطول من وقت Claude.
  final double timeoutSeconds;

  factory BrainSpec.fromJson(Map<String, dynamic>? j) {
    const d = BrainSpec();
    if (j == null) return d;
    return BrainSpec(
      name: j['name'] as String? ?? d.name,
      url: j['url'] as String? ?? d.url,
      bytes: (j['bytes'] as num?)?.toInt() ?? d.bytes,
      sha256: j['sha256'] as String? ?? d.sha256,
      timeoutSeconds: (j['timeoutSeconds'] as num?)?.toDouble() ?? d.timeoutSeconds,
    );
  }
}

class AppSettings {
  const AppSettings({
    this.lostGraceSeconds = 2,
    this.replyTimeoutSeconds = 10,
    this.chatHistoryTurns = 4,
    this.brain = 'written',
    this.localBrain = const BrainSpec(),
    this.claudeModel = 'claude-opus-5-5',
    this.claudeEffort = 'low',
    this.apiBaseUrl = 'https://api.anthropic.com',
    this.speechLocales = const ['ar-JO', 'ar-PS', 'ar-LB', 'ar-SY', 'ar-SA', 'ar'],
    this.voice = const VoiceSpec(),
  });

  /// written = الأجوبة المكتوبة وبس، وكلها مسجّلة بصوت الحيط. local = وكمان النموذج المجاني جوّا
  /// الموبايل. claude = خدمة Claude (بدها مفتاح وبتكلّف). آخر اتنين جوابهم الجديد بيطلع بصوت آلي.
  final String brain;

  /// الحيط ممكن يحكي جملة مش مسجّلة؟
  bool get freeTalk => brain != 'written';
  final BrainSpec localBrain;

  /// OQ-006: قديش بنستنى قبل ما نوقف الصوت لما الرسمة تطلع من الكادر.
  final double lostGraceSeconds;

  /// OQ-008: قديش أبو حسام بيستنى رد Claude قبل ما يعتذر.
  final double replyTimeoutSeconds;

  /// كم سؤال وجواب بيتذكر أبو حسام لحد ما الرسمة تضيع.
  final int chatHistoryTurns;
  final String claudeModel;
  final String claudeEffort;

  /// BR-010: إذا نشرت التطبيق للناس، حط هون عنوان سيرفرك الصغير.
  final String apiBaseUrl;
  final List<String> speechLocales;
  final VoiceSpec voice;

  factory AppSettings.fromJson(Map<String, dynamic>? j) {
    const d = AppSettings();
    if (j == null) return d;
    return AppSettings(
      lostGraceSeconds: (j['lostGraceSeconds'] as num?)?.toDouble() ?? d.lostGraceSeconds,
      replyTimeoutSeconds: (j['replyTimeoutSeconds'] as num?)?.toDouble() ?? d.replyTimeoutSeconds,
      chatHistoryTurns: (j['chatHistoryTurns'] as num?)?.toInt() ?? d.chatHistoryTurns,
      brain: j['brain'] as String? ?? d.brain,
      localBrain: BrainSpec.fromJson(j['localBrain'] as Map<String, dynamic>?),
      claudeModel: j['claudeModel'] as String? ?? d.claudeModel,
      claudeEffort: j['claudeEffort'] as String? ?? d.claudeEffort,
      apiBaseUrl: j['apiBaseUrl'] as String? ?? d.apiBaseUrl,
      speechLocales: (j['speechLocales'] as List?)?.cast<String>() ?? d.speechLocales,
      voice: VoiceSpec.fromJson(j['voice'] as Map<String, dynamic>?),
    );
  }
}

class AppConfig {
  AppConfig(this.settings, this.walls, this.problems);

  final AppSettings settings;
  final List<WallSpec> walls;

  /// مشاكل بملف الإعدادات (بتطلع بشاشة المطوّر).
  final List<String> problems;

  WallSpec? wall(String? id) {
    for (final w in walls) {
      if (w.id == id) return w;
    }
    return null;
  }

  static Future<AppConfig> load({bool real = true}) async {
    final problems = <String>[];
    final raw = jsonDecode(await rootBundle.loadString(configPath)) as Map<String, dynamic>;
    final settings = AppSettings.fromJson(raw['settings'] as Map<String, dynamic>?);
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final available = manifest.listAssets().toSet();

    bool exists(String asset, String context) {
      if (available.contains(asset)) return true;
      problems.add('$context: الملف $asset مش موجود');
      return false;
    }

    final walls = <WallSpec>[];
    for (final w in (raw['walls'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      final id = w['id'] as String? ?? '';
      if (id.isEmpty) {
        problems.add('في حيط بدون id');
        continue;
      }
      // حيط متخبّي (مثلاً مش من الأربعة تبعون هالنسخة): ملفاته بتضل، بس ما بيشتغل
      if (w['enabled'] == false) continue;
      // BR-001: ما في حيط بيشتغل قبل ما يوافق فنانه
      if (w['approved'] != true) {
        problems.add('$id: متوقف لأنه approved مش true (لازم موافقة الفنان)');
        continue;
      }
      try {
        final wall = await _parseWall(w, settings, exists, real ? available : const {}, problems);
        if (wall != null) walls.add(wall);
      } catch (e) {
        problems.add('$id: خطأ بالإعدادات: $e');
      }
    }
    return AppConfig(settings, walls, problems);
  }

  static Future<WallSpec?> _parseWall(
    Map<String, dynamic> w,
    AppSettings settings,
    bool Function(String, String) exists,
    Set<String> available,
    List<String> problems,
  ) async {
    final id = w['id'] as String;
    final type = w['type'] == 'chat' ? WallType.chat : WallType.story;

    final images = <RefImageSpec>[];
    for (final r in (w['referenceImages'] as List? ?? const [])) {
      final m = r is String ? {'file': r} : r as Map<String, dynamic>;
      final asset = resolveAsset(m['file'] as String);
      if (!exists(asset, id)) continue;
      images.add(RefImageSpec(asset, (m['widthMeters'] as num?)?.toDouble() ?? 0));
    }
    final manualTrigger = w['manualTrigger'] as bool? ?? false;
    if (images.isEmpty && !manualTrigger) {
      problems.add('$id: ما في ولا صورة مرجع، الحيط مش رح ينعرف');
      return null;
    }
    // نسبة عرض لطول صورة المرجع، عشان نحسب طول العين من عرضها
    final refAspect = images.isEmpty ? 1.0 : await _aspect(images.first.asset) ?? 1.0;

    final parts = <FacePartSpec>[];
    final face = w['face'] as Map<String, dynamic>? ?? const {};
    // "warp": الرسمة نفسها بتتحرك (العيون والتم)، "sticker": صور فوق الرسمة
    final faceStyle = face['style'] as String? ?? 'sticker';
    Future<void> addPart(String key, String kind, String defaultImage, {bool flip = false}) async {
      final p = face[key] as Map<String, dynamic>?;
      if (p == null) return;
      final warp = faceStyle == 'warp' && (kind == 'eye' || kind == 'mouth') && p['image'] == null;
      if (warp) {
        final pw = (p['w'] as num).toDouble();
        // إذا ما انكتب h: العين طولها تقريباً نص عرضها، والتم بينفتح لثلث عرضه
        final ph = (p['h'] as num?)?.toDouble() ?? pw * refAspect * (kind == 'eye' ? 0.5 : 0.33);
        parts.add(FacePartSpec(
          kind: kind,
          asset: '',
          x: (p['x'] as num).toDouble(),
          y: (p['y'] as num).toDouble(),
          w: pw,
          h: ph,
          style: 'warp',
          tilt: (p['tilt'] as num?)?.toDouble() ?? 0,
          bow: (p['bow'] as num?)?.toDouble() ?? 0,
          iris: [
            if (p['iris'] case final Map<String, dynamic> i)
              for (final k in const ['x', 'y', 'w', 'h']) (i[k] as num).toDouble(),
          ],
          covered: p['covered'] as bool? ?? false,
        ));
        return;
      }
      final asset = p['image'] != null ? resolveAsset(p['image'] as String) : '$faceDir$defaultImage';
      if (!exists(asset, '$id.$key')) return;
      final partAspect = await _aspect(asset) ?? 1.0;
      final pw = (p['w'] as num).toDouble();
      final ph = (p['h'] as num?)?.toDouble() ?? pw * refAspect / partAspect;
      parts.add(FacePartSpec(
        kind: kind,
        asset: asset,
        x: (p['x'] as num).toDouble(),
        y: (p['y'] as num).toDouble(),
        w: pw,
        h: ph,
        flipX: p['flipX'] as bool? ?? flip,
      ));
    }

    await addPart('restore', 'restore', 'missing.png');
    await addPart('leftEye', 'eye', 'eye.png');
    await addPart('rightEye', 'eye', 'eye.png', flip: true);
    await addPart('mouth', 'mouth', 'mouth.png');
    await addPart('hand', 'hand', 'hand.png');

    ReliefSpec? relief;
    final rl = w['relief'] as Map<String, dynamic>?;
    if (rl != null) {
      final asset = resolveAsset(rl['file'] as String);
      if (exists(asset, '$id.relief')) {
        final neck = (rl['neck'] as List?)?.cast<num>() ?? const [0.5, 0.8];
        relief = ReliefSpec(
          asset: asset,
          depth: (rl['depth'] as num?)?.toDouble() ?? 0.12,
          neckX: neck[0].toDouble(),
          neckY: neck[1].toDouble(),
          light: (rl['light'] as num?)?.toDouble() ?? 0.35,
          glint: (rl['glint'] as num?)?.toDouble() ?? 0,
          lid: (rl['lid'] as num?)?.toDouble() ?? 0,
          wind: (rl['wind'] as num?)?.toDouble() ?? 0,
          front: (rl['front'] as num?)?.toDouble() ?? 0,
          glance: (rl['glance'] as num?)?.toDouble() ?? 0,
          glanceWord: rl['glanceWord'] as String?,
          post: [
            if (rl['post'] case final Map<String, dynamic> p)
              for (final k in const ['x', 'out', 'r']) (p[k] as num).toDouble(),
          ],
        );
      }
    }

    StatueSpec? statue;
    if (w['statue'] case final Map<String, dynamic> st) {
      final asset = resolveAsset(st['file'] as String), views = resolveAsset(st['views'] as String);
      if (exists(asset, '$id.statue') && exists(views, '$id.statue')) statue = StatueSpec(asset: asset, views: views);
    }

    final voice = VoiceSpec.fromJson(w['voice'] as Map<String, dynamic>?, settings.voice);
    final figures = <FigureSpec>[
      for (final f in (w['figures'] as List? ?? const []).cast<Map<String, dynamic>>())
        FigureSpec(
          name: f['name'] as String? ?? '',
          voice: VoiceSpec.fromJson(f['voice'] as Map<String, dynamic>?, voice),
          line: LineSpec.fromJson(f)!,
          gesture: gestureNamed(f['gesture'] as String?),
        ),
    ];
    final name = w['name'] as String? ?? id;
    final artist = w['artist'] as String? ?? '';

    final lines = <String, LineSpec>{};
    final rawLines = w['lines'] as Map<String, dynamic>? ?? const {};
    for (final e in rawLines.entries) {
      final l = LineSpec.fromJson(e.value);
      if (l != null && !l.isEmpty) lines[e.key] = l;
    }
    var story = LineSpec.fromJson(w['story']);
    final real = <String, String>{};
    var realBrain = '';
    if (available.contains('$realDir$id.txt')) {
      realBrain = (await rootBundle.loadString('$realDir$id.txt')).replaceAllMapped(
        RegExp(r'^(\S+):\s*\[([^\]]+)\]\s*(.+?)\s*$', multiLine: true),
        (m) {
          final key = m[1]!, asset = '$realDir${m[2]}', text = m[3]!;
          if (!exists(asset, '$id.real')) return '';
          if (key == 'story') {
            story = LineSpec(text: text, audio: asset);
          } else if (key == 'ج') {
            real[text] = asset;
            return 'ج: $text';
          } else {
            lines[key] = LineSpec(text: text, audio: asset);
          }
          return '';
        },
      );
    }
    for (final l in [story, ...lines.values]) {
      if (l?.audio != null) exists(l!.audio!, id);
    }

    String? persona;
    if (type == WallType.chat) {
      final file = w['personaFile'] as String?;
      if (file == null || !exists(resolveAsset(file), id)) {
        problems.add('$id: حيط محادثة بدون personaFile');
      } else {
        persona = (await rootBundle.loadString(resolveAsset(file)))
            .replaceAll('{{name}}', name)
            .replaceAll('{{artist}}', artist.isEmpty ? 'مش معروف' : artist);
      }
    }

    Knowledge? knowledge;
    final brain = w['brainFile'] as String?;
    if (brain != null && exists('$brainDir$brain', id) && exists('${brainDir}common.txt', id)) {
      knowledge = Knowledge.parse(
        await rootBundle.loadString('$brainDir$brain'),
        await rootBundle.loadString('${brainDir}common.txt'),
        real: realBrain,
        name: name,
        artist: artist,
      );
    }

    return WallSpec(
      id: id,
      name: name,
      artist: artist,
      type: type,
      images: images,
      parts: parts,
      relief: relief,
      statue: statue,
      figures: figures,
      together: LineSpec.fromJson(w['together']),
      voice: voice,
      story: story,
      lines: lines,
      persona: persona ?? knowledge?.persona,
      knowledge: knowledge,
      real: real,
      manualTrigger: manualTrigger,
      restoreSeconds: ((face['restore'] as Map<String, dynamic>?)?['seconds'] as num?)?.toDouble() ?? 3,
    );
  }

  static Future<double?> _aspect(String asset) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromAsset(asset);
      final desc = await ui.ImageDescriptor.encoded(buffer);
      final aspect = desc.width / desc.height;
      desc.dispose();
      buffer.dispose();
      return aspect;
    } catch (_) {
      return null;
    }
  }
}

/// "abu_husam.jpg" ← "assets/walls/abu_husam.jpg"، والمسار الكامل بيضل مثل ما هو.
String resolveAsset(String file) => file.startsWith('assets/') ? file : '$wallsDir$file';
