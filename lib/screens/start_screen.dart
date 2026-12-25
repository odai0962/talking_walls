import 'package:flutter/material.dart';

import '../chat/local_brain.dart';
import '../controller/walls_controller.dart';
import '../native/ar_bridge.dart';
import '../ui/theme.dart';
import 'camera_screen.dart';

/// FR-001: شاشة وحدة فيها زر "صحّي الحيطان".
class StartScreen extends StatefulWidget {
  const StartScreen({super.key, required this.controller});

  final WallsController controller;

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> with WidgetsBindingObserver {
  bool _busy = false;
  String? _message;
  bool _offerSettings = false;
  bool _waitingInstall = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // رجع من تنزيل خدمة الـ AR أو من الإعدادات: بنجرّب كمان مرة
    if (state == AppLifecycleState.resumed && (_waitingInstall || _offerSettings) && !_busy) {
      _waitingInstall = false;
      _wake();
    }
  }

  void _show(String message, {bool settings = false}) {
    setState(() {
      _busy = false;
      _message = message;
      _offerSettings = settings;
    });
  }

  Future<void> _wake() async {
    setState(() {
      _busy = true;
      _message = null;
      _offerSettings = false;
    });
    try {
      var support = await ArBridge.checkSupport();
      if (support == 'needs_install') {
        final r = await ArBridge.requestInstall();
        if (r == 'installed') {
          support = 'supported';
        } else if (r == 'requested') {
          _waitingInstall = true;
          _show('نزّل "Google Play Services for AR" من المتجر، وبعدين ارجع هون.');
          return;
        } else if (r == 'declined') {
          _show('من غير خدمة الـ AR ما بتقدر الحيطان تحكي. اكبس الزر كمان مرة لتنزّلها.');
          return;
        }
      }
      if (support != 'supported') {
        _show('هاد الموبايل ما بيدعم الواقع المعزّز (AR)، فما بقدر أصحّي الحيطان عليه.');
        return;
      }
      final camera = await ArBridge.cameraPermission();
      if (!camera) {
        _show(
          'من غير الكاميرا ما بشوف الحيطان. افتح الإعدادات واسمح للتطبيق يستخدم الكاميرا.',
          settings: true,
        );
        return;
      }
      await widget.controller.prepareNative();
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => CameraScreen(controller: widget.controller)),
      );
    } catch (e) {
      _show('صار خطأ: $e');
    }
  }

  Future<void> _testVoice() async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('عم جرّب الصوت...')));
    final msg = await widget.controller.testVoice();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 6)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: widget.controller, builder: (context, _) => _build(context));
  }

  Widget _build(BuildContext context) {
    final c = widget.controller;
    final keyMissing = c.settings.brain == 'claude' && !c.claude.isConfigured;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [WallsColors.stoneLight, WallsColors.stone],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              children: [
                const Spacer(flex: 3),
                const Icon(Icons.remove_red_eye_outlined, size: 72, color: WallsColors.terracotta),
                const SizedBox(height: 16),
                // ضغطة مطوّلة على العنوان: تجربة الصوت بدون كاميرا
                GestureDetector(
                  onLongPress: _testVoice,
                  child: const Text(
                    'الحيطان بتحكي',
                    style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: WallsColors.sand),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'جداريات اللويبدة',
                  style: TextStyle(fontSize: 18, color: WallsColors.sand.withValues(alpha: 0.7)),
                ),
                const Spacer(flex: 2),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _wake,
                    child: _busy
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
                          )
                        : const Text('صحّي الحيطان'),
                  ),
                ),
                if (_message != null) ...[
                  const SizedBox(height: 20),
                  Text(_message!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
                  if (_offerSettings)
                    TextButton(
                      onPressed: ArBridge.openSettings,
                      child: const Text('افتح الإعدادات'),
                    ),
                ],
                const Spacer(flex: 2),
                if (c.settings.brain != 'claude') _BrainCard(brain: c.brain),
                const Spacer(),
                // ملاحظات للمطوّر بس
                if (keyMissing)
                  const _DevNote('مفتاح Claude مش محطوط، أبو حسام ما رح يقدر يرد (شوف README).'),
                if (c.voiceProblem != null)
                  _DevNote('الصوت: ${c.voiceProblem}\nإذا ما في صوت عربي: الإعدادات ← تحويل النص إلى كلام، ونزّل العربي.'),
                if (c.config.problems.isNotEmpty)
                  _DevNote('بملف الحيطان ${c.config.problems.length} ملاحظة، شوفها بشاشة المطوّر.'),
                Text(
                  '${c.config.walls.length} حيطان جاهزة',
                  style: TextStyle(color: WallsColors.sand.withValues(alpha: 0.5), fontSize: 13),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// تنزيل عقل الحيطان المجاني: مرة وحدة، وبموافقة المستخدم لأنه كبير.
class _BrainCard extends StatelessWidget {
  const _BrainCard({required this.brain});

  final LocalBrain brain;

  @override
  Widget build(BuildContext context) {
    final mb = (brain.spec.bytes / 1000000).round();
    final done = (brain.received / 1000000).round();
    final dim = TextStyle(fontSize: 14, color: WallsColors.sand.withValues(alpha: 0.75));
    Widget button(String label) => OutlinedButton.icon(
          onPressed: brain.download,
          icon: const Icon(Icons.download),
          label: Text(label),
        );
    final children = switch (brain.state) {
      BrainState.checking => <Widget>[],
      BrainState.ready => [Text('الحيطان جاهزة تسمعك وترد عليك', style: dim)],
      BrainState.loading => [Text('عم بصحّي عقل الحيطان...', style: dim)],
      BrainState.verifying => [Text('عم بتأكد من الملف...', style: dim)],
      BrainState.missing => [
          Text(
            'الحيطان بترد على أسئلة كتير من هلق. عشان تسولف معك بأي إشي، نزّل عقلها المجاني مرة وحدة، والأحسن عالواي فاي.',
            textAlign: TextAlign.center,
            style: dim,
          ),
          const SizedBox(height: 10),
          button(done > 0 ? 'كمّل التنزيل ($done من $mb ميجا)' : 'نزّل عقل الحيطان ($mb ميجا)'),
        ],
      BrainState.failed => [
          Text(brain.error ?? 'صار خطأ', textAlign: TextAlign.center, style: dim),
          const SizedBox(height: 10),
          button('جرّب كمان مرة'),
        ],
      BrainState.downloading => [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: brain.progress, minHeight: 10),
          ),
          const SizedBox(height: 8),
          Text('عم ينزل: $done من $mb ميجا. خلّي التطبيق مفتوح.', style: dim),
          TextButton(onPressed: brain.cancelDownload, child: const Text('وقّف')),
        ],
    };
    return Column(mainAxisSize: MainAxisSize.min, children: children);
  }
}

class _DevNote extends StatelessWidget {
  const _DevNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFFFFB4A0), fontSize: 13),
      ),
    );
  }
}
