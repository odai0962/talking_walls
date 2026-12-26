import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/wall_config.dart';
import '../controller/walls_controller.dart';
import '../native/ar_bridge.dart';
import '../ui/theme.dart';
import 'dev_panel.dart';

/// شاشة الكاميرا الوحيدة: الرسمة، الوجه، والأزرار القليلة.
///
/// حركات مخفية:
///  - ٣ أصابع ضاغطين ثانية: وضع التصوير (بيخفي كل الأزرار والكتابة) FR-010
///  - إصبعين ضاغطين ثانية: تشغيل يدوي لصوت النافورة (OQ-005)
///  - ٣ نقرات سريعة على الزاوية فوق على اليسار: شاشة المطوّر
///  - بوضع التصوير: الضغط بأي مكان = "اضغط واحكي"، والنقرة = "احكيلي مرة تانية"
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, required this.controller});

  final WallsController controller;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  WallsController get c => widget.controller;

  final Map<int, Offset> _pointers = {};
  Timer? _holdTimer;
  bool _filmTalk = false;
  DateTime? _downAt;
  final List<DateTime> _cornerTaps = [];

  @override
  void initState() {
    super.initState();
    c.start();
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    c.stop();
    super.dispose();
  }

  // ------------------------------------------------------------ الحركات المخفية

  void _onDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    _holdTimer?.cancel();
    final n = _pointers.length;
    if (n >= 2 && _filmTalk) {
      _filmTalk = false;
      c.releaseTalk();
    }
    if (n == 3) {
      _holdTimer = Timer(const Duration(milliseconds: 900), () {
        if (_pointers.length == 3) {
          HapticFeedback.mediumImpact();
          c.toggleFilming();
        }
      });
    } else if (n == 2) {
      _holdTimer = Timer(const Duration(milliseconds: 900), () {
        if (_pointers.length == 2) {
          HapticFeedback.lightImpact();
          c.manualPlay();
        }
      });
    } else if (n == 1 && c.filming) {
      _downAt = DateTime.now();
      _holdTimer = Timer(const Duration(milliseconds: 180), () {
        if (_pointers.length == 1 && c.canTalk) {
          _filmTalk = true;
          c.pressTalk();
        }
      });
    }
  }

  void _onUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.isNotEmpty) return; // لسا في أصابع على الشاشة
    _holdTimer?.cancel();
    if (_filmTalk) {
      _filmTalk = false;
      c.releaseTalk();
    } else if (c.filming &&
        _downAt != null &&
        DateTime.now().difference(_downAt!) < const Duration(milliseconds: 400) &&
        c.mode == WallMode.storyDone &&
        c.faceVisible) {
      c.replay();
    }
    _downAt = null;
  }

  void _onCornerTap() {
    final now = DateTime.now();
    _cornerTaps.add(now);
    _cornerTaps.removeWhere((t) => now.difference(t) > const Duration(milliseconds: 1200));
    if (_cornerTaps.length >= 3) {
      _cornerTaps.clear();
      HapticFeedback.selectionClick();
      c.toggleDev();
    }
  }

  // ------------------------------------------------------------ الواجهة

  String? _hint() {
    if (c.arError != null) return null;
    if (!c.arReady) return 'عم بجهّز الكاميرا...';
    if (!c.faceVisible) {
      return c.mode == WallMode.storyPaused
          ? 'ضاعت الرسمة. رجّع الكاميرا عليها وبكمّل'
          : c.arHelp ?? 'وجّه الكاميرا على رسمة';
    }
    if (c.mode == WallMode.restoring) return 'استنى... شوف شو كان مرسوم هون';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onDown,
        onPointerUp: _onUp,
        onPointerCancel: _onUp,
        child: AnimatedBuilder(
          animation: c,
          builder: (context, _) {
            final wall = c.active;
            final hint = _hint();
            return Stack(
              fit: StackFit.expand,
              children: [
                const ArCameraView(),
                if (!c.filming) ...[
                  // فوق: التعليمات أو الأخطاء
                  SafeArea(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(64, 12, 64, 0),
                        child: c.arError != null
                            ? Pill(c.arError!, color: const Color(0xDDB3261E), icon: Icons.error_outline)
                            : (hint == null ? const SizedBox.shrink() : Pill(hint, icon: Icons.center_focus_weak)),
                      ),
                    ),
                  ),
                  // زر الرجوع
                  SafeArea(
                    child: Align(
                      alignment: Alignment.topRight,
                      child: IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.close, color: Colors.white, size: 28),
                        style: IconButton.styleFrom(backgroundColor: WallsColors.overlay),
                      ),
                    ),
                  ),
                  // تحت: اسم الفنان والأزرار
                  SafeArea(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                        child: _BottomPanel(controller: c, wall: wall),
                      ),
                    ),
                  ),
                ],
                if (c.devOverlay && !c.filming) DevPanel(controller: c),
                // زاوية مخفية لشاشة المطوّر
                Positioned(
                  top: 0,
                  left: 0,
                  width: 72,
                  height: 96,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _onCornerTap,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({required this.controller, required this.wall});

  final WallsController controller;
  final WallSpec? wall;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final w = wall;
    final visible = w != null && c.faceVisible;
    final chatMode = {
      WallMode.greeting,
      WallMode.idle,
      WallMode.listening,
      WallMode.thinking,
      WallMode.speaking,
      WallMode.story,
      WallMode.storyDone,
    }.contains(c.mode);
    final cloud = c.settings.brain == 'claude' && c.claude.isConfigured;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (c.subtitle != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              c.subtitle!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black, fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 12),
        ],
        // اللي بيطلع وبيختفي بيضل فوق زر الحكي، فالزر ما بيتحرك من تحت إصبعك
        if (visible && c.mode == WallMode.storyDone) ...[
          FilledButton.icon(
            onPressed: c.replay,
            icon: const Icon(Icons.replay),
            label: const Text('احكيلي مرة تانية'),
          ),
          const SizedBox(height: 12),
        ],
        // على النافورة أربعة: مين اللي عم بتحكي
        if (visible && c.speaker != null) ...[
          Pill(c.speaker!, icon: Icons.record_voice_over),
          const SizedBox(height: 12),
        ],
        if (visible && w.canChat && !c.micDenied && chatMode) ...[
          _TalkButton(controller: c),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(16)),
            child: Text(
              cloud
                  ? 'خدمة السمع بالموبايل بتحوّل صوتك لنص، والنص بيروح لخدمة ذكاء اصطناعي. ما بنحفظ صوتك.'
                  : 'خدمة السمع بالموبايل بتحوّل صوتك لنص، والجواب بينعمل جوّا موبايلك. ما بنحفظ صوتك.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.35),
            ),
          ),
          const SizedBox(height: 10),
        ],
        // المايك مرفوض: الحيط بيضل يحكي، بس لازم يبيّن ليش ما في زر حكي
        if (visible && w.canChat && c.micDenied && c.ears.denied) ...[
          FilledButton.tonalIcon(
            onPressed: c.openMicSettings,
            icon: const Icon(Icons.mic_off),
            label: const Text('بدك تحكي معي؟ اسمح للمايك'),
          ),
          const SizedBox(height: 12),
        ],
        // FR-009 / BR-003: اسم الفنان مع حيطه
        if (visible)
          Pill(
            w.artist.isEmpty ? w.name : '${w.name} · ${w.statue == null ? 'رسم' : 'تصميم'} ${w.artist}',
            icon: Icons.brush,
          ),
      ],
    );
  }
}

/// FR-006: "اضغط واحكي"، وفلّت لما تخلص.
class _TalkButton extends StatelessWidget {
  const _TalkButton({required this.controller});

  final WallsController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final listening = c.mode == WallMode.listening;
    final thinking = c.mode == WallMode.thinking;
    final label = listening
        ? 'عم بسمعك... فلّت لما تخلص'
        : thinking
            ? 'لحظة... عم بجهّز الجواب'
            : 'اضغط واحكي';
    final color = listening
        ? WallsColors.listening
        : thinking
            ? Colors.grey.shade700
            : WallsColors.terracotta;

    return Listener(
      onPointerDown: (_) {
        if (!c.filming) c.pressTalk();
      },
      onPointerUp: (_) {
        if (!c.filming) c.releaseTalk();
      },
      onPointerCancel: (_) {
        if (!c.filming) c.releaseTalk();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: listening ? 104 : 92,
            height: listening ? 104 : 92,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.6),
                  blurRadius: listening ? 28 : 12,
                  spreadRadius: listening ? 6 : 1,
                ),
              ],
            ),
            child: Icon(
              thinking ? Icons.more_horiz : Icons.mic,
              color: Colors.white,
              size: 44,
            ),
          ),
          const SizedBox(height: 8),
          Pill(label),
        ],
      ),
    );
  }
}
