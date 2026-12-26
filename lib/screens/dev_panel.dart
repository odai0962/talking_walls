import 'package:flutter/material.dart';

import '../controller/walls_controller.dart';
import '../native/ar_bridge.dart';

/// شاشة المطوّر: حالة الكاميرا والحيطان وأبو حسام وآخر الأحداث.
/// بتنفتح بثلاث نقرات على الزاوية فوق على اليسار.
class DevPanel extends StatelessWidget {
  const DevPanel({super.key, required this.controller});

  final WallsController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final s = c.settings;
    final tracked = c.trackedWalls.map((id) => c.config.wall(id)?.name ?? id).join('، ');
    final lines = <String>[
      'الكاميرا: ${c.arReady ? 'جاهزة (${c.arImages} صورة مرجع)' : 'لسا'}',
      if (c.arError != null) 'خطأ الكاميرا: ${c.arError}',
      'شايف هلق: ${tracked.isEmpty ? '-' : tracked}',
      if (c.arStatus.isNotEmpty) 'التعرّف: ${c.arStatus}',
      'النشط: ${c.active?.name ?? '-'} · ${c.mode.name} · ظاهر: ${c.faceVisible}',
      'العقل المحلي: ${s.localBrain.name} · ${c.brain.state.name}${c.brain.error != null ? ' · ${c.brain.error}' : ''}',
      if (s.brain == 'claude') 'Claude: ${s.claudeModel} (${s.claudeEffort}) · المفتاح: ${c.claude.isConfigured ? 'موجود' : 'ناقص'}',
      'السمع: ${c.ears.ready ? (c.ears.localeId ?? 'افتراضي') : (c.micDenied ? 'مرفوض' : 'لسا')}',
      'الصوت: ${c.tts.lastVoice ?? '-'}',
      if (c.tts.localProblem != null) 'الصوت المحلي وقف: ${c.tts.localProblem}',
      if (c.voiceStatus != null)
        'خدمة الصوت: ${c.voiceStatus!['engine'] ?? '-'} · أصوات عربي منزّلة: ${c.voiceStatus!['arabicInstalled']} من ${c.voiceStatus!['arabicVoices']} · ${c.voiceStatus!['arabicLanguage']}',
      if (c.voiceProblem != null) 'مشكلة الصوت: ${c.voiceProblem}',
      if (c.devError != null) 'خطأ Claude: ${c.devError}',
      if (c.lastHeard != null) 'آخر سؤال: ${c.lastHeard}',
      if (c.lastReply != null) 'آخر رد: ${c.lastReply}',
      for (final p in c.config.problems) 'إعدادات: $p',
      '— الأحداث —',
      ...c.log.reversed.take(25),
    ];

    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 56, 12, 0),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.55),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  shrinkWrap: true,
                  children: [
                    for (final l in lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          l,
                          style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.3),
                        ),
                      ),
                  ],
                ),
              ),
              Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: ArBridge.restartTracking,
                    child: const Text('أعد التتبّع'),
                  ),
                  TextButton(
                    onPressed: () async {
                      try {
                        final voices = await c.tts.voices();
                        if (!context.mounted) return;
                        await showDialog<void>(
                          context: context,
                          builder: (_) => AlertDialog(
                            title: const Text('أصوات عربية على الموبايل'),
                            content: SingleChildScrollView(
                              child: SelectableText(
                                voices.isEmpty
                                    ? 'ما في أصوات عربية. نزّل صوت عربي من إعدادات الموبايل.'
                                    : voices
                                        .map((v) =>
                                            '${v['name']}  (${v['locale']}${v['gender'] != null ? ', ${v['gender']}' : ''}${v['network'] == true ? ', بده نت' : ''}${v['installed'] == false ? ', مش منزّل' : ''})')
                                        .join('\n'),
                              ),
                            ),
                          ),
                        );
                      } catch (e) {
                        debugPrint('voices: $e');
                      }
                    },
                    child: const Text('أصوات الموبايل'),
                  ),
                  TextButton(
                    onPressed: () async {
                      await c.tts.retryLocal();
                      final msg = await c.testVoice();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                    },
                    child: const Text('جرّب الصوت'),
                  ),
                  TextButton(onPressed: c.manualPlay, child: const Text('شغّل يدوي')),
                  TextButton(onPressed: c.toggleDev, child: const Text('سكّر')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
