import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../audio/envelope.dart';
import '../audio/voice.dart';
import '../chat/claude.dart';
import '../chat/ears.dart';
import '../chat/local_brain.dart';
import '../config/wall_config.dart';
import '../native/ar_bridge.dart';

/// حالات الحيط النشط (رسمة "الحيط بيحكي لما يلاقيه، وبيوقف لما يضيع").
enum WallMode {
  searching, // بيدوّر على رسمة
  restoring, // الرسمة اللي انمسحت عم ترجع
  story, // الحيط بيحكي قصته
  storyPaused, // ضاعت: الصوت وقف، ولما ترجع بيكمل
  storyDone, // خلص، بيرمش وفي زر "احكيلي مرة تانية"
  greeting, // أبو حسام بيسلّم
  idle, // اضغط واحكي
  listening, // عم بسمع
  thinking, // بيحك دقنه
  speaking, // بيرد
}

/// الجمل الجاهزة لأبو حسام إذا ما انكتبت بملف الإعدادات.
const Map<String, String> defaultChatLines = {
  'greeting': 'أهلين يا عمي، نوّرت الحارة! اضغط على الزر واحكيلي شو بدك تعرف.',
  'offline': 'ما في نت هلق يا عمي، فما بقدر أسمعك. جرّب بعد شوي.',
  'didntHear': 'ما سمعت إشي يا عمي. ضلّك ضاغط على الزر وإنت بتحكي.',
  'notClear': 'ما سمعت منيح، الدنيا عجقة. عيدها كمان مرة يا عمي.',
  'slow': 'الشبكة ضعيفة اليوم يا عمي، اسألني كمان مرة.',
  'confused': 'سامحني يا عمي، ما فهمت عليك. احكيها بطريقة ثانية.',
};

/// الجمل الجاهزة مكتوبة بلسان أبو حسام، وكل حيط بيحط كلمته بدل "يا عمي".
LineSpec chatLine(WallSpec wall, String key) {
  final own = wall.lines[key];
  if (own != null) return own;
  final word = wall.knowledge?.vocative ?? '';
  final text = defaultChatLines[key] ?? '';
  return LineSpec(text: word.isEmpty ? text : text.replaceAll('يا عمي', word));
}

/// كل الجمل اللي ما بتتغيّر، ومين بيحكيها: القصص، وكلام البنات، و"ما سمعت إشي"...
/// بيستخدمها التجهيز بأول التطبيق، و [saidLines].
List<(LineSpec, VoiceSpec)> fixedLines(WallSpec wall) {
  final voices = wall.figures.isEmpty ? [wall.voice] : [for (final f in wall.figures) f.voice];
  final story = wall.story, together = wall.together;
  return [
    for (final f in wall.figures) (f.line, f.voice),
    if (together != null && !together.isEmpty)
      for (final v in voices) (together, v),
    if (wall.figures.isEmpty && story != null && !story.isEmpty) (story, wall.voice),
    if (wall.type == WallType.chat || wall.canChat)
      for (final v in voices)
        for (final key in defaultChatLines.keys)
          // بيسلّم بس اللي بيبلّش بالسلام، مش بقصة
          if (key != 'greeting' || wall.type == WallType.chat) (chatLine(wall, key), v),
    if (wall.lines['invite'] case final invite?)
      for (final v in voices) (invite, v),
  ];
}

/// كل جملة مكتوبة، ومين بيحكيها: الثابتة، وكل الأجوبة. هدول اللي لازم يكونوا مسجّلين
/// للحيط اللي إله `said` (tools/voices).
List<(String, VoiceSpec)> saidLines(WallSpec wall) {
  final voices = wall.figures.isEmpty ? [wall.voice] : [for (final f in wall.figures) f.voice];
  return {
    for (final (line, voice) in fixedLines(wall))
      if (line.audio == null && voice.said != null) (line.text!.trim(), voice),
    for (final v in voices)
      if (v.said != null)
        for (final a in wall.knowledge?.allAnswers ?? const <String>[])
          if (!wall.real.containsKey(a)) (a.trim(), v),
  }.toList();
}

class WallSession {
  WallSession(this.wall);

  final WallSpec wall;
  final VoicePlayer player = VoicePlayer();
  StreamSubscription<void>? completion;
  bool storyStarted = false;
  bool storyDone = false;
  bool restored = false;

  /// كم جواب صار من آخر "اسألني عن كذا".
  int sinceInvitation = 1;
  final List<ChatTurn> history = [];
}

class WallsController extends ChangeNotifier with WidgetsBindingObserver {
  WallsController(this.config)
      : tts = Tts(),
        ears = Ears(),
        claude = ClaudeClient(
          model: config.settings.claudeModel,
          effort: config.settings.claudeEffort,
          baseUrl: config.settings.apiBaseUrl,
        ),
        brain = LocalBrain(config.settings.localBrain) {
    lines = LineResolver(tts);
    brain.addListener(_onBrain);
  }

  final AppConfig config;
  final Tts tts;
  final Ears ears;
  final ClaudeClient claude;

  /// النموذج المجاني جوّا الموبايل.
  final LocalBrain brain;
  late final LineResolver lines;

  AppSettings get settings => config.settings;

  // ------------------------------------------------------------ حالة للواجهة
  String? activeId;
  bool faceVisible = false;
  WallMode mode = WallMode.searching;

  /// آخر تقرير من الكاميرا (لشاشة المطوّر).
  String arStatus = '';

  /// كيف نساعد الشخص إذا الرسمة ما انعرفت (null = التعليمات العادية بتكفي).
  String? arHelp;
  DateTime? _lookingSince;
  String _cameraState = '';
  bool arReady = false;
  int arImages = 0;
  String? arError;
  bool micDenied = false;
  bool filming = false;
  bool devOverlay = false;
  String? subtitle;
  String? devError;

  /// ليش صوت الموبايل ما اشتغل (بيطلع بشاشة المطوّر وبالشاشة الأولى).
  String? voiceProblem;

  /// حالة خدمة الصوت بالموبايل (المحرّك، وفي صوت عربي ولا لا).
  Map<String, dynamic>? voiceStatus;
  String? lastHeard;
  String? lastReply;
  final List<String> log = [];

  WallSpec? get active => config.wall(activeId);

  /// بنات النافورة: مين قدّام الكاميرا هلق (هي اللي بتبلّش، وهي اللي بترد).
  int facing = 0;

  /// اسم اللي عم بتحكي هلق (بس للي عليه أكتر من وحدة).
  String? speaker;
  Set<String> get trackedWalls => Set.unmodifiable(_tracked);

  bool get canTalk =>
      (active?.canChat ?? false) &&
      faceVisible &&
      !micDenied &&
      const {
        WallMode.idle,
        WallMode.speaking,
        WallMode.greeting,
        WallMode.story,
        WallMode.storyDone,
      }.contains(mode);

  /// بعد الرد: حيط القصة بيرجع لزر "احكيلي مرة تانية"، وأبو حسام بيستنّى سؤال.
  WallMode _rest(WallSpec wall) => wall.type == WallType.story ? WallMode.storyDone : WallMode.idle;

  // ------------------------------------------------------------ داخلي
  final Map<String, WallSession> _sessions = {};
  final Set<String> _tracked = {};
  Timer? _grace;
  Timer? _tick;
  Timer? _silentTimer;
  bool _speakingDirect = false;
  VoicePlayer? _testPlayer;
  StreamSubscription<Map<String, dynamic>>? _events;
  int _gen = 0;
  double _face = 0;
  double _faceTarget = 0;
  double _restore = 0;
  DateTime _lastTick = DateTime.now();
  DateTime? _pressedAt;
  bool _pressing = false;
  bool _manual = false;
  Envelope? _silentEnv;
  DateTime? _silentStart;

  bool _awake = false;

  void _onBrain() {
    _keepAwake();
    notifyListeners();
  }

  /// الشاشة ما بتطفي والكاميرا شغّالة، ولا وقت تنزيل النموذج.
  void _keepAwake() {
    final on = _tick != null || brain.state == BrainState.downloading;
    if (on == _awake) return;
    _awake = on;
    unawaited(WakelockPlus.toggle(enable: on).catchError((Object _) {}));
  }

  WallSession _session(String id) => _sessions.putIfAbsent(id, () => WallSession(config.wall(id)!));

  void _log(String line) {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    log.add('${two(t.hour)}:${two(t.minute)}:${two(t.second)} $line');
    if (log.length > 60) log.removeAt(0);
    debugPrint('[walls] $line');
  }

  // ------------------------------------------------------------ تشغيل وإيقاف

  /// قبل ما تنفتح شاشة الكاميرا: بنبعت الحيطان للكود الأصلي.
  Future<void> prepareNative() => ArBridge.configure(config.walls);

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _events ??= ArBridge.events.listen(_onEvent, onError: (Object e) => _log('أحداث: $e'));
    _lastTick = DateTime.now();
    _tick ??= Timer.periodic(const Duration(milliseconds: 33), _onTick);
    _keepAwake();
    for (final p in config.problems) {
      _log('إعدادات: $p');
    }
  }

  void stop() {
    WidgetsBinding.instance.removeObserver(this);
    _pauseEverything();
    _tick?.cancel();
    _tick = null;
    _keepAwake();
    _events?.cancel();
    _events = null;
    arReady = false;
    activeId = null;
  }

  @override
  void dispose() {
    stop();
    _testPlayer?.dispose();
    brain.removeListener(_onBrain);
    brain.dispose();
    for (final s in _sessions.values) {
      s.completion?.cancel();
      s.player.dispose();
    }
    super.dispose();
  }

  /// بنجهّز الجمل الثابتة كملفات صوت من قبل: بتشتغل فوراً، وبدون نت.
  Future<void> prewarm() async {
    if (settings.freeTalk) unawaited(brain.prepare());
    try {
      voiceStatus = await tts.status();
      _log('خدمة الصوت: $voiceStatus');
      // كل الحكي مسجّل جوّا التطبيق؟ نواقص خدمة الموبايل ما بتهم حدا
      final needed = settings.freeTalk ||
          config.walls.any((w) => (w.figures.isEmpty ? [w.voice] : [for (final f in w.figures) f.voice]).any((v) => v.said == null));
      if (!needed) {
        voiceProblem = null;
      } else if (voiceStatus?['ready'] != true) {
        voiceProblem = 'خدمة تحويل النص لصوت مش شغّالة على الموبايل';
      } else if ((voiceStatus?['arabicInstalled'] as num? ?? 0) == 0 &&
          voiceStatus?['arabicLanguage'] != 'available') {
        voiceProblem = 'ما في صوت عربي منزّل على الموبايل';
      }
      notifyListeners();
    } catch (e) {
      _log('خدمة الصوت: $e');
    }
    for (final wall in config.walls) {
      if (wall.figures.isNotEmpty) {
        try {
          await lines.resolveScene(wall.figures, wall.together, facing % wall.figures.length);
        } catch (e) {
          _log('تجهيز صوت ${wall.name}: $e');
          continue;
        }
      }
      for (final (line, voice) in fixedLines(wall)) {
        try {
          await lines.resolve(line, voice);
        } catch (e) {
          _log('تجهيز صوت ${wall.name}: $e');
          break;
        }
      }
    }
    // النافورة: اللي قدّام الكاميرا بتبلّش، وما بنعرف مين إلا لما تنعرف. فكل الترتيبات جاهزة
    for (final wall in config.walls) {
      for (var i = 0; i < wall.figures.length; i++) {
        try {
          await lines.resolveScene(wall.figures, wall.together, i);
        } catch (e) {
          _log('تجهيز صوت ${wall.name}: $e');
          break;
        }
      }
    }
    // كل الحكي مسجّل: محرّك الصوت ما بينفتح أبداً، والموبايل بيضل خفيف
    if (!settings.freeTalk) return;
    // الجمل الثابتة جاهزة من قبل، فالمحرّك بينفتح هون: أول جواب ما بيستنّاه
    final engines = {
      for (final wall in config.walls)
        if (wall.canChat && wall.voice.isLocal) wall.voice.engine,
    };
    for (final engine in engines) {
      try {
        final sw = Stopwatch()..start();
        await tts.local.prepare(engine);
        _log('الصوت $engine جاهز (${sw.elapsedMilliseconds} ms)');
      } catch (e) {
        _log('الصوت $engine: $e');
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // مكالمة أو التطبيق راح للخلفية: الصوت بيوقف، ولما يرجع بيدوّر من جديد
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pauseEverything();
      notifyListeners();
    } else if (state == AppLifecycleState.resumed && _askedSettings) {
      // رجع من الإعدادات، ويمكن سمح للمايك: زر الحكي بيرجع، وأول كبسة بتتأكد
      _askedSettings = false;
      micDenied = false;
      ears.askAgain();
      notifyListeners();
    }
  }

  bool _askedSettings = false;

  /// المايك مرفوض، والمستخدم غيّر رأيه.
  Future<void> openMicSettings() {
    _askedSettings = true;
    return ArBridge.openSettings();
  }

  void _pauseEverything() {
    _gen++;
    _grace?.cancel();
    _stopFallback();
    subtitle = null;
    _pressing = false;
    _manual = false;
    unawaited(ears.cancel());
    for (final s in _sessions.values) {
      s.history.clear();
      if (s.wall.type == WallType.story) {
        unawaited(s.player.pause());
      } else {
        unawaited(s.player.stop());
      }
    }
    _tracked.clear();
    faceVisible = false;
    final s = activeId == null ? null : _sessions[activeId];
    mode = (s != null && s.storyStarted && !s.storyDone) ? WallMode.storyPaused : WallMode.searching;
  }

  // ------------------------------------------------------------ كل فريم

  void _onTick(Timer _) {
    final now = DateTime.now();
    final dt = (now.difference(_lastTick).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _lastTick = now;
    final wall = active;

    if (mode == WallMode.restoring && wall != null && faceVisible) {
      _restore = math.min(1.0, _restore + dt / math.max(0.2, wall.restoreSeconds));
      if (_restore >= 1) {
        _session(wall.id).restored = true;
        _faceTarget = 1;
        _gen++;
        unawaited(_startWall(wall, _session(wall.id)));
      }
    }
    if (_face != _faceTarget) {
      _face = _face < _faceTarget
          ? math.min(_faceTarget, _face + dt / 0.4)
          : math.max(_faceTarget, _face - dt / 0.4);
    }

    var mouth = 0.0;
    final silent = _silentEnv;
    if (silent != null && _silentStart != null) {
      final total = silent.duration.inMicroseconds;
      final elapsed = now.difference(_silentStart!).inMicroseconds;
      mouth = silent.at(Duration(microseconds: total > 0 ? elapsed % total : 0));
    } else if (activeId != null) {
      mouth = _sessions[activeId]?.player.mouth ?? 0;
    }
    final acts = _silentEnv == null && activeId != null && faceVisible
        ? _sessions[activeId]?.player.acts ?? const <double>[]
        : const <double>[];
    _tellSpeaker(wall, acts);
    final word = activeId == null ? null : wall?.relief?.glanceWord;
    ArBridge.setFace(
      wall: activeId,
      visible: activeId != null && faceVisible,
      face: _face,
      restore: _restore,
      mouth: mouth,
      thinking: mode == WallMode.thinking,
      glance: word != null && (_sessions[activeId]?.player.isSaying(word) ?? false),
      acts: acts,
    ).catchError((Object _) {});
  }

  void _tellSpeaker(WallSpec? wall, List<double> acts) {
    String? who;
    final talking = [for (var i = 0; i + 5 < acts.length; i += 6) if (acts[i + 4] > 0) acts[i].toInt()];
    if (wall != null && talking.isNotEmpty && talking.first < wall.figures.length) {
      who = talking.length == 1 ? wall.figures[talking.first].name : 'كلنا سوا';
    }
    if (who == speaker) return;
    speaker = who;
    notifyListeners();
  }

  // ------------------------------------------------------------ أحداث الـ AR

  void _onEvent(Map<String, dynamic> e) {
    if (e['facing'] case final num f when f >= 0) facing = f.toInt();
    switch (e['type']) {
      case 'tracking':
        _onTracking(e['wall'] as String, e['tracked'] == true);
      case 'ready':
        arReady = true;
        arImages = (e['images'] as num?)?.toInt() ?? 0;
        _log('الكاميرا جاهزة ($arImages صورة مرجع)');
        if (arImages == 0) arError = 'ولا صورة مرجع اشتغلت. شوف شاشة المطوّر.';
        notifyListeners();
      case 'status':
        _onStatus(e);
      case 'warning':
        _log('تنبيه: ${e['message']}');
        notifyListeners();
      case 'error':
        arError = _arErrorText(e['code'] as String?, e['message'] as String?);
        _log('خطأ: ${e['code']} ${e['message']}');
        notifyListeners();
    }
  }

  /// كل نص ثانية من الكاميرا: شو شايفة، وليش يمكن ما عرفت الرسمة.
  void _onStatus(Map<String, dynamic> e) {
    final fits = (e['fits'] as num?)?.toInt() ?? 0;
    final near = config.wall(e['near'] as String?)?.name;
    arStatus = e['wall'] != null
        ? 'راكب ${(100 * ((e['share'] as num?) ?? 0)).round()}٪ من النقاط'
        : 'أقرب إشي: ${near ?? '-'} · راكب $fits من ${e['matches']} · ${e['ms']} ms';
    final state = '${e['reason']}';
    if (state != _cameraState) {
      _cameraState = state;
      _log('الكاميرا: $state');
    }

    final searching = e['wall'] == null && !faceVisible;
    if (!searching) {
      _lookingSince = null;
    } else {
      _lookingSince ??= DateTime.now();
    }
    final waited = _lookingSince == null ? Duration.zero : DateTime.now().difference(_lookingSince!);
    final names = [for (final w in config.walls) if (w.isSeen) w.name];
    final help = searching ? helpFor(waited, e['reason'] as String?, fits, names) : null;
    if (help != arHelp || devOverlay) {
      arHelp = help;
      notifyListeners();
    }
  }

  /// الجملة اللي بتساعد: أول إشي مشكلة الكاميرا، بعدين قديش قرّبنا نعرفها، بعدين الوقت.
  @visibleForTesting
  static String? helpFor(Duration waited, String? reason, int fits, List<String> names) {
    if (reason == 'insufficient_light') return 'الدنيا عتمة. ضوّي على الرسمة شوي';
    if (reason == 'excessive_motion') return 'عمهلك... ثبّت التلفون شوي';
    if (waited < const Duration(seconds: 4)) return null;
    if (fits >= 5) return 'قرّبت أعرفها... قرّب شوي على الوجه';
    if (waited < const Duration(seconds: 12)) return 'خلّي وجه الرسمة يعبّي الشاشة، وثبّت التلفون';
    return 'هاي الرسمة مش من اللي بعرفهم. بعرف: ${names.join('، ')}';
  }

  String _arErrorText(String? code, String? message) => switch (code) {
        'tracker' => 'التعرّف على الرسومات ما اشتغل على هاد الموبايل. ابعتلنا صورة هالشاشة: $message',
        'camera_unavailable' => 'الكاميرا مش متاحة. سكّر أي تطبيق تاني بيستخدمها.',
        _ => 'مشكلة بالكاميرا: ${message ?? code}',
      };

  void _onTracking(String id, bool isTracked) {
    if (config.wall(id) == null) return;
    if (isTracked) {
      _tracked.add(id);
      if (id == activeId && faceVisible) {
        _grace?.cancel(); // رجعت قبل ما يخلص وقت السماح: ولا إشي بيوقف
      } else if (activeId == null || !faceVisible || id == activeId) {
        _activate(id);
      }
      // غير هيك: في حيط تاني شغّال، واللي انعرف أول بيكمل (BR-008)
    } else {
      _tracked.remove(id);
      if (id == activeId && faceVisible && !_manual) {
        _grace?.cancel();
        _grace = Timer(Duration(milliseconds: (settings.lostGraceSeconds * 1000).round()), _onLost);
      }
    }
    notifyListeners();
  }

  void _activate(String id) {
    final wall = config.wall(id);
    if (wall == null) return;
    if (activeId != null && activeId != id) _leave(activeId!);
    _grace?.cancel();
    activeId = id;
    faceVisible = true;
    _gen++;
    subtitle = null;
    _stopFallback();
    final s = _session(id);
    _log('انعرف: ${wall.name}');
    if (wall.canChat && settings.brain == 'local') unawaited(brain.warmUp(wall.knowledge!));
    if (wall.canChat) unawaited(ears.warmUp(settings.speechLocales));
    if (wall.hasRestore && !s.restored) {
      _restore = 0;
      _face = 0;
      _faceTarget = 0;
      mode = WallMode.restoring;
    } else {
      _restore = wall.hasRestore ? 1 : 0;
      _face = 1;
      _faceTarget = 1;
      unawaited(_startWall(wall, s));
    }
    notifyListeners();
  }

  /// الحيط النشط بيتبدّل بحيط تاني.
  void _leave(String id) {
    final s = _sessions[id];
    if (s == null) return;
    _gen++;
    unawaited(ears.cancel());
    s.history.clear();
    if (s.wall.type == WallType.story) {
      unawaited(s.player.pause());
    } else {
      unawaited(s.player.stop());
    }
  }

  /// خلص وقت السماح والرسمة لسا مش بالكادر.
  void _onLost() {
    final id = activeId;
    if (id == null) return;
    final s = _session(id);
    _log('ضاع: ${s.wall.name}');
    faceVisible = false;
    _gen++;
    _stopFallback();
    subtitle = null;
    // المحادثة بتتذكر آخر كم سؤال لحد ما الرسمة تضيع
    unawaited(ears.cancel());
    s.history.clear();
    if (s.wall.type == WallType.story) {
      unawaited(s.player.pause());
      mode = (s.storyStarted && !s.storyDone) ? WallMode.storyPaused : WallMode.searching;
    } else {
      unawaited(s.player.stop());
      mode = WallMode.searching;
    }
    for (final other in _tracked) {
      if (other != id) {
        _activate(other);
        break;
      }
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ الحكي

  static LineSpec _line(WallSpec wall, String key) => chatLine(wall, key);

  Future<void> _startWall(WallSpec wall, WallSession s) async {
    final gen = _gen;
    if (wall.type == WallType.story || micDenied) {
      // حيط قصة، أو أبو حسام والمايك مرفوض: بيحكي قصته بس (FR-008)
      final story = wall.story ?? (wall.type == WallType.chat ? _line(wall, 'greeting') : null);
      if (story == null || story.isEmpty) {
        mode = WallMode.storyDone;
        notifyListeners();
        return;
      }
      if (s.storyStarted && !s.storyDone && s.player.isLoaded) {
        mode = WallMode.story;
        _listenForEnd(s, WallMode.storyDone, isStory: true, then: micDenied ? null : wall.lines['invite']);
        await s.player.resume();
        _log('كمّل من ${_fmt(s.player.position)}');
        notifyListeners();
        return;
      }
      await _playLine(s, story, gen,
          pending: WallMode.story, during: WallMode.story, after: WallMode.storyDone, isStory: true, then: micDenied ? null : wall.lines['invite']);
    } else {
      s.history.clear();
      await _playLine(s, _line(wall, 'greeting'), gen,
          pending: WallMode.greeting, during: WallMode.greeting, after: WallMode.idle, then: wall.lines['invite']);
    }
  }

  String _fmt(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  /// [then]: جملة ورا هاي على طول ("اسألني عن كذا").
  void _listenForEnd(WallSession s, WallMode after, {bool isStory = false, LineSpec? then}) {
    final gen = _gen;
    s.completion?.cancel();
    s.completion = s.player.completed.listen((_) {
      if (gen != _gen) return;
      if (isStory) s.storyDone = true;
      if (then != null) {
        _log('وبعدها: ${then.text}');
        unawaited(_playLine(s, then, gen, during: isStory ? WallMode.speaking : mode, after: after));
        return;
      }
      mode = after;
      subtitle = null;
      if (_manual && !_tracked.contains(s.wall.id)) {
        faceVisible = false;
        _manual = false;
      }
      notifyListeners();
    });
  }

  Future<void> _playLine(
    WallSession s,
    LineSpec line,
    int gen, {
    WallMode? pending,
    required WallMode during,
    required WallMode after,
    bool keep = true,
    bool isStory = false,
    LineSpec? then,
  }) async {
    if (pending != null) {
      mode = pending;
      notifyListeners();
    }
    final VoiceClip clip;
    final figures = s.wall.figures;
    try {
      if (figures.isEmpty) {
        clip = await lines.resolve(line, s.wall.voice, keep: keep);
      } else if (isStory) {
        // بنات النافورة: اللي قدّام الكاميرا بتبلّش، واللي جنبها بعدها
        clip = await lines.resolveScene(figures, s.wall.together, facing % figures.length);
      } else {
        final i = facing % figures.length;
        clip = await lines.resolveReply(line, figures[i].voice, i, keep: keep);
      }
    } catch (e) {
      if (gen != _gen) return;
      _log('صوت: $e');
      voiceProblem = '$e';
      _speakFallback(line.text ?? '', gen, s.wall.voice,
          during: during, after: after, story: isStory ? s : null);
      return;
    }
    if (gen != _gen) return;
    try {
      await s.player.load(clip);
    } catch (e) {
      _log('تشغيل: $e');
      if (gen == _gen) {
        voiceProblem = 'تشغيل: $e';
        _speakFallback(line.text ?? '', gen, s.wall.voice,
            during: during, after: after, story: isStory ? s : null);
      }
      return;
    }
    if (gen != _gen) return;
    if (isStory) {
      s.storyStarted = true;
      s.storyDone = false;
    }
    _listenForEnd(s, after, isStory: isStory, then: then);
    mode = during;
    await s.player.playFromStart();
    notifyListeners();
  }

  /// احتياط إذا الكتابة لملف ما زبطت: الموبايل بيحكي النص مباشرة، والنص
  /// بيطلع مكتوب، والتم بيتحرك تقريبي. إذا حتى الحكي المباشر ما زبط، بيضل
  /// النص مكتوب لمدة تقريبية.
  void _speakFallback(String text, int gen, VoiceSpec voice,
      {required WallMode during, required WallMode after, WallSession? story}) {
    if (text.trim().isEmpty) {
      mode = after;
      notifyListeners();
      return;
    }
    final estimate = Duration(milliseconds: math.max(1500, text.length * 75));
    subtitle = text;
    _silentEnv = Envelope.simulated(estimate, seed: text.length);
    _silentStart = DateTime.now();
    mode = during;
    story?.storyStarted = true;
    _silentTimer?.cancel();
    _speakingDirect = true;

    var timerDone = false;
    var speech = 0; // 0 عم بيحكي، 1 خلص منيح، 2 ما زبط
    void finish() {
      if (gen != _gen) return;
      _silentTimer?.cancel();
      _silentEnv = null;
      _speakingDirect = false;
      subtitle = null;
      story?.storyDone = true;
      mode = after;
      notifyListeners();
    }

    unawaited(tts.speak(text, voice).then((ok) {
      if (gen != _gen) return;
      speech = ok ? 1 : 2;
      if (!ok) _log('حتى الحكي المباشر ما زبط');
      if (ok || timerDone) finish();
    }));
    _silentTimer = Timer(estimate, () {
      timerDone = true;
      if (speech != 0) finish();
    });
    notifyListeners();
  }

  void _stopFallback() {
    _silentTimer?.cancel();
    _silentEnv = null;
    if (_speakingDirect) {
      _speakingDirect = false;
      unawaited(tts.stopSpeaking());
    }
  }

  Future<void> _say(WallSession s, String key, int gen) =>
      _playLine(s, _line(s.wall, key), gen,
          pending: WallMode.speaking, during: WallMode.speaking, after: _rest(s.wall));

  // ------------------------------------------------------------ أزرار

  /// تجربة الصوت بدون كاميرا (ضغطة مطوّلة على العنوان بالشاشة الأولى).
  Future<String> testVoice() async {
    WallSpec? wall;
    for (final w in config.walls) {
      if (w.story != null && !w.story!.isEmpty) {
        wall = w;
        break;
      }
    }
    if (wall == null) return 'ما في ولا قصة بملف الحيطان';
    final player = _testPlayer ??= VoicePlayer();
    await player.stop();
    await tts.stopSpeaking();
    try {
      final clip = await lines.resolve(wall.story!, wall.voice);
      await player.load(clip);
      await player.playFromStart();
      voiceProblem = null;
      notifyListeners();
      return 'عم بحكي قصة ${wall.name} بصوت ${clip.assetPath == null ? tts.lastVoice ?? 'الموبايل' : 'الملف المسجّل'}';
    } catch (e) {
      voiceProblem = '$e';
      notifyListeners();
      final text = wall.story!.text ?? '';
      final ok = text.isNotEmpty && await tts.speak(text, wall.voice);
      return ok ? 'الملف ما زبط ($e)، بس الحكي المباشر زبط' : 'صوت الموبايل مش شغّال: $e';
    }
  }

  /// "احكيلي مرة تانية"
  Future<void> replay() async {
    final wall = active;
    if (wall == null) return;
    final s = _session(wall.id);
    s.storyDone = false;
    s.storyStarted = false;
    _gen++;
    _stopFallback();
    await _startWall(wall, s);
  }

  /// "اضغط واحكي": بداية الضغطة
  Future<void> pressTalk() async {
    final wall = active;
    if (wall == null || !canTalk) return;
    _pressing = true;
    final s = _session(wall.id);
    _gen++;
    final gen = _gen;
    _stopFallback();
    subtitle = null;
    if (wall.type == WallType.story) {
      // المشغّل رح يصير للردود، فالقصة ما بتكمّل من نصها (في زر "احكيلي مرة تانية")
      s.storyStarted = true;
      s.storyDone = true;
    }
    await s.player.stop();
    if (gen != _gen) return;
    if (!_pressing) {
      // كبسة سريعة: فلّت قبل ما نبلّش نسمع
      mode = _rest(wall);
      notifyListeners();
      return;
    }

    if (!ears.ready) {
      mode = WallMode.listening;
      notifyListeners();
      final ok = await ears.init(settings.speechLocales);
      if (gen != _gen) return;
      if (!ok) {
        micDenied = true;
        _log(ears.denied ? 'إذن المايك مرفوض' : 'التعرّف على الكلام مش متاح بالموبايل');
        _gen++;
        if (wall.type == WallType.story) {
          mode = WallMode.storyDone;
          notifyListeners();
        } else {
          await _startWall(wall, s);
        }
        return;
      }
      _log('لغة السمع: ${ears.localeId}');
      if (!_pressing) {
        // أول ضغطة كانت بس لإعطاء الإذن
        mode = _rest(wall);
        notifyListeners();
        return;
      }
    }
    _pressedAt = DateTime.now();
    mode = WallMode.listening;
    notifyListeners();
    final starting = _starting = ears.start();
    try {
      await starting;
    } catch (e) {
      _log('سمع: $e');
      // إذا فلّت قبلها، releaseTalk هي اللي بتكمّل
      if (gen != _gen || mode != WallMode.listening) return;
      mode = _rest(wall);
      notifyListeners();
    }
  }

  Future<void>? _starting;

  /// "اضغط واحكي": فلّت
  Future<void> releaseTalk() async {
    _pressing = false;
    final wall = active;
    if (wall == null || mode != WallMode.listening || _pressedAt == null) return;
    final s = _session(wall.id);
    final gen = _gen;
    _pressedAt = null;
    mode = WallMode.thinking;
    notifyListeners();

    final clock = Stopwatch()..start();
    try {
      // فلّت بسرعة: السمع لازم يبلّش عشان يقدر يوقف. وإذا الخدمة ما ردّت، ما بنضل معلّقين
      await _starting?.timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (gen != _gen) return;
    final heard = await ears.finish(enough: wall.knowledge?.knows);
    if (gen != _gen) return;
    final heardIn = clock.elapsedMilliseconds;
    if (heard.problem == HeardProblem.network) {
      _log('السمع بده نت: ${heard.detail}');
      return _say(s, 'offline', gen);
    }
    if (heard.text.isEmpty) {
      _log('ما انسمع إشي (${heard.detail ?? ''})');
      return _say(s, (heard.detail ?? '').contains('no_match') ? 'notClear' : 'didntHear', gen);
    }
    lastHeard = heard.text;
    _log('سمعت: ${heard.text}');
    notifyListeners();

    final (reply, fixed) = await think(wall, heard.text, List.of(s.history));
    if (gen != _gen) return;
    lastReply = reply;
    _log('${wall.name}: $reply');
    s.history
      ..add(ChatTurn('user', heard.text))
      ..add(ChatTurn('assistant', reply));
    while (s.history.length > settings.chatHistoryTurns * 2) {
      s.history.removeRange(0, 2);
    }
    // جواب آه وجواب لأ: بيعزمه يسأل عن إشي تاني بيعرفه
    final invitation = s.sinceInvitation > 0 ? wall.knowledge?.invitation() : null;
    s.sinceInvitation = invitation == null ? s.sinceInvitation + 1 : 0;
    // بيضل يفكّر لحد ما الصوت يجهز. الأجوبة المكتوبة بينحفظ صوتها، فالمرة الجاي بتطلع فوراً
    await _playLine(s, LineSpec(text: reply, audio: wall.real[reply]), gen,
        during: WallMode.speaking, after: _rest(wall), keep: fixed, then: invitation == null ? null : LineSpec(text: invitation));
    _log('سرعة الرد: السمع $heardIn ms، والصوت ${clock.elapsedMilliseconds - heardIn} ms');
  }

  /// جواب الحيط: (النص، هل هو جواب مكتوب من قبل).
  ///
  /// الأجوبة المكتوبة (assets/brain) أول إشي، ومع `written` هي وبس: كلها مسجّلة بصوت الحيط.
  /// مع `local` النموذج المجاني جوّا الموبايل بيجاوب الباقي، بس بصوت آلي.
  /// Claude بس إذا settings.brain = claude وفي مفتاح.
  Future<(String, bool)> think(WallSpec wall, String heard, List<ChatTurn> history) async {
    final k = wall.knowledge;
    if (k == null) return ('سامحني، ما فهمت عليك.', true);
    final found = k.find(heard);
    _log('مصدر الجواب: ${found.source}');
    if (found.answer != null) return (found.answer!, true);

    if (settings.brain == 'claude' && claude.isConfigured) {
      try {
        final reply = await claude.reply(
          system: wall.persona ?? k.persona,
          history: history,
          userText: heard,
          timeout: Duration(milliseconds: (settings.replyTimeoutSeconds * 1000).round()),
        );
        return (reply, false);
      } on ChatException catch (e) {
        _log('Claude: $e');
        if (e.kind == ChatFailure.auth) devError = e.detail;
      }
    }
    if (settings.freeTalk && brain.isReady) {
      try {
        final reply = await brain.reply(
          knowledge: k,
          // المحادثة الطويلة بتبطّئ الموبايل: آخر سؤالين بيكفّوا
          history: history.length > 4 ? history.sublist(history.length - 4) : history,
          examples: found.examples,
          userText: heard,
          timeout: Duration(milliseconds: (settings.localBrain.timeoutSeconds * 1000).round()),
        );
        if (reply != null) return (reply, false);
        _log('جواب النموذج ما نفع');
      } catch (e) {
        _log('النموذج: $e');
      }
    }
    return (k.pick('مش فاهم'), true);
  }

  /// زر مخفي: بيشغّل صوت حيط عليه manualTrigger بدون تعرّف (OQ-005).
  void manualPlay() {
    WallSpec? wall;
    for (final w in config.walls) {
      if (w.manualTrigger) {
        wall = w;
        break;
      }
    }
    if (wall == null) {
      _log('ما في حيط عليه manualTrigger');
      notifyListeners();
      return;
    }
    _log('تشغيل يدوي: ${wall.name}');
    _manual = true;
    final s = _session(wall.id);
    s.storyDone = false;
    s.storyStarted = false;
    _activate(wall.id);
  }

  void toggleFilming() {
    filming = !filming;
    _log(filming ? 'وضع التصوير: شغّال' : 'وضع التصوير: طافي');
    notifyListeners();
  }

  void toggleDev() {
    devOverlay = !devOverlay;
    notifyListeners();
  }
}
