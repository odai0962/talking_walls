import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'config/wall_config.dart';
import 'controller/walls_controller.dart';
import 'screens/start_screen.dart';
import 'ui/theme.dart';
import 'util/crash_guard.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashGuard.watch();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration(
    avAudioSessionCategory: AVAudioSessionCategory.playback,
    avAudioSessionMode: AVAudioSessionMode.spokenAudio,
    androidAudioAttributes: AndroidAudioAttributes(
      contentType: AndroidAudioContentType.speech,
      usage: AndroidAudioUsage.media,
    ),
    androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
  ));
  runApp(const TalkingWallsApp());
}

class TalkingWallsApp extends StatelessWidget {
  const TalkingWallsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'الحيطان بتحكي',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: wallsTheme(),
      home: const AppShell(),
    );
  }
}

/// بيقرأ ملف الحيطان مرة وحدة وبيجهّز المتحكّم.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  WallsController? _controller;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await AppConfig.load();
      final controller = WallsController(config);
      setState(() => _controller = controller);
      // الجمل الثابتة بتتجهّز كأصوات من هلق (وبتنحفظ للشغل بدون نت)
      controller.prewarm();
    } catch (e) {
      setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('ملف الحيطان فيه خطأ:\n$_error', textAlign: TextAlign.center),
          ),
        ),
      );
    }
    if (c == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return StartScreen(controller: c);
  }
}
