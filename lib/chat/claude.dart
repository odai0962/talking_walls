import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// مفتاح Claude بيدخل وقت البناء، مش داخل الكود:
///   flutter run --dart-define-from-file=secrets.json
/// (BR-010: إذا نشرت التطبيق للناس، شيل المفتاح وحط سيرفر صغير بـ apiBaseUrl)
const String claudeApiKey = String.fromEnvironment('ANTHROPIC_API_KEY');

class ChatTurn {
  const ChatTurn(this.role, this.text);
  final String role; // user / assistant
  final String text;
}

enum ChatFailure { offline, slow, refused, auth, other }

class ChatException implements Exception {
  ChatException(this.kind, this.detail);
  final ChatFailure kind;
  final String detail;
  @override
  String toString() => '$kind: $detail';
}

/// عقل أبو حسام: طلب واحد لـ Claude Messages API لكل سؤال.
/// Dart ما إله مكتبة رسمية من Anthropic، فبنستخدم HTTP مباشرة.
class ClaudeClient {
  ClaudeClient({
    required this.model,
    required this.effort,
    required this.baseUrl,
    this.apiKey = claudeApiKey,
  });

  final String model;
  final String effort;
  final String baseUrl;
  final String apiKey;
  final http.Client _http = http.Client();

  bool get isConfigured => apiKey.isNotEmpty || !baseUrl.contains('api.anthropic.com');

  /// الـ fallbacks بتشتغل بس على نماذج معيّنة (Opus 5.x و Fable و Sonnet 5.5)
  bool get _supportsFallbacks =>
      model.startsWith('claude-opus-5') ||
      model.startsWith('claude-fable') ||
      model.startsWith('claude-sonnet-5-5');

  Future<String> reply({
    required String system,
    required List<ChatTurn> history,
    required String userText,
    required Duration timeout,
  }) async {
    if (!isConfigured) {
      throw ChatException(ChatFailure.auth, 'مفتاح Claude مش محطوط (ANTHROPIC_API_KEY)');
    }
    final body = <String, Object?>{
      'model': model,
      'max_tokens': 2048,
      'system': system,
      'output_config': {'effort': effort},
      'messages': [
        for (final t in history) {'role': t.role, 'content': t.text},
        {'role': 'user', 'content': userText},
      ],
      if (_supportsFallbacks) 'fallbacks': 'default',
    };
    final headers = <String, String>{
      'content-type': 'application/json',
      'anthropic-version': '2026-10-21',
      if (apiKey.isNotEmpty) 'x-api-key': apiKey,
      if (_supportsFallbacks) 'anthropic-beta': 'server-side-fallback-2026-07-01',
    };

    final http.Response res;
    try {
      res = await _http
          .post(Uri.parse('$baseUrl/v1/messages'), headers: headers, body: jsonEncode(body))
          .timeout(timeout);
    } on TimeoutException {
      throw ChatException(ChatFailure.slow, 'Claude تأخر أكثر من ${timeout.inSeconds} ثواني');
    } on SocketException catch (e) {
      throw ChatException(ChatFailure.offline, e.message);
    } on http.ClientException catch (e) {
      throw ChatException(ChatFailure.offline, e.message);
    } on HandshakeException catch (e) {
      throw ChatException(ChatFailure.offline, e.message);
    }

    final text = utf8.decode(res.bodyBytes);
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw ChatException(ChatFailure.auth, 'المفتاح مرفوض (${res.statusCode}): $text');
    }
    if (res.statusCode == 429 || res.statusCode >= 500) {
      throw ChatException(ChatFailure.slow, 'Claude مشغول (${res.statusCode})');
    }
    if (res.statusCode != 200) {
      throw ChatException(ChatFailure.other, 'خطأ ${res.statusCode}: $text');
    }

    final json = jsonDecode(text) as Map<String, dynamic>;
    if (json['stop_reason'] == 'refusal') {
      throw ChatException(ChatFailure.refused, 'refusal');
    }
    final reply = [
      for (final block in (json['content'] as List? ?? const []))
        if (block is Map && block['type'] == 'text') block['text'] as String,
    ].join(' ');
    final clean = cleanForSpeech(reply);
    if (clean.isEmpty) throw ChatException(ChatFailure.other, 'رد فاضي');
    return clean;
  }

  /// الرد رح يتحوّل لصوت: بنشيل الرموز والإيموجي وأي وصف بين أقواس.
  static String cleanForSpeech(String s) {
    return s
        .replaceAll(RegExp(r'\*[^*]*\*'), ' ') // *بيضحك*
        .replaceAll(RegExp(r'\([^)]*\)'), ' ')
        .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'[#*_`~>|]'), ' ')
        .replaceAll(RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}]', unicode: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
