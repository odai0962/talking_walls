package com.luweibdeh.talking_walls

import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/**
 * صوت الموبايل (Text-to-Speech).
 *
 * الطريقة الأساسية: نكتب الصوت لملف WAV، عشان نحسب علو الصوت ونحرّك التم
 * معه، والصوت يطلع من تطبيقنا فيتسجّل مع تسجيل الشاشة.
 * الاحتياط: إذا الكتابة لملف ما زبطت (بعض المحرّكات ما بتردّ أبداً)، بنحكي
 * النص مباشرة.
 *
 * كل طلب إله وقت أقصى، فالتطبيق ما بيضل يستنى للأبد.
 */
class TtsSynth(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        private const val TAG = "TalkingWallsTts"
        private const val GOOGLE_TTS = "com.google.android.tts"
        private const val SYNTH_TIMEOUT_MS = 15_000L
    }

    private var tts: TextToSpeech? = null
    private var engine: String? = null
    private var ready = false
    private var failed = false
    private val waiting = mutableListOf<() -> Unit>()
    private val callbacks = ConcurrentHashMap<String, (Boolean, String?) -> Unit>()
    private val main = Handler(Looper.getMainLooper())

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) {}

        override fun onDone(utteranceId: String?) {
            utteranceId?.let { callbacks.remove(it)?.invoke(true, null) }
        }

        override fun onStop(utteranceId: String?, interrupted: Boolean) {
            utteranceId?.let { callbacks.remove(it)?.invoke(false, "stopped") }
        }

        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String?) {
            utteranceId?.let { callbacks.remove(it)?.invoke(false, "tts error") }
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            utteranceId?.let { callbacks.remove(it)?.invoke(false, "tts error $errorCode") }
        }
    }

    /** محرّكات الصوت المنزّلة على الموبايل. */
    private fun installedEngines(): List<String> = try {
        context.packageManager
            .queryIntentServices(Intent(TextToSpeech.Engine.INTENT_ACTION_TTS_SERVICE), 0)
            .map { it.serviceInfo.packageName }
    } catch (_: Exception) {
        emptyList()
    }

    private fun whenReady(action: () -> Unit) {
        if (ready || failed) {
            action()
            return
        }
        waiting.add(action)
        if (tts != null) return
        // محرّك Google أثبت مع الكتابة لملف وفيه أصوات عربي منيحة، فبنفضّله إذا موجود
        val preferred = if (GOOGLE_TTS in installedEngines()) GOOGLE_TTS else null
        engine = preferred
        val onInit = TextToSpeech.OnInitListener { status ->
            main.post {
                ready = status == TextToSpeech.SUCCESS
                failed = !ready
                Log.i(TAG, "init engine=${engine ?: "default"} ok=$ready")
                tts?.let { t ->
                    if (ready) {
                        t.setOnUtteranceProgressListener(listener)
                        t.setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                .build(),
                        )
                        if (engine == null) engine = t.defaultEngine
                    }
                }
                val queued = waiting.toList()
                waiting.clear()
                queued.forEach { it() }
            }
        }
        tts = if (preferred != null) TextToSpeech(context, onInit, preferred) else TextToSpeech(context, onInit)
    }

    fun shutdown() {
        try {
            tts?.shutdown()
        } catch (_: Exception) {
        }
        tts = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "voices" -> whenReady { result.success(voiceList()) }
            "status" -> whenReady { result.success(status()) }
            "synthesize" -> whenReady { synthesize(call, result) }
            "speak" -> whenReady { speak(call, result) }
            "stop" -> {
                try {
                    tts?.stop()
                } catch (_: Exception) {
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // ---------------------------------------------------------------- الأصوات

    private fun isInstalled(v: Voice): Boolean =
        !v.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)

    private fun arabicVoices(t: TextToSpeech, language: String = "ar"): List<Voice> = try {
        (t.voices ?: emptySet()).filter { it.locale.language == language.substringBefore('-') }
    } catch (_: Exception) {
        emptyList()
    }

    private fun voiceList(): List<Map<String, Any?>> {
        val t = tts ?: return emptyList()
        if (!ready) return emptyList()
        return arabicVoices(t).map {
            mapOf(
                "name" to it.name,
                "locale" to it.locale.toLanguageTag(),
                "network" to it.isNetworkConnectionRequired,
                "installed" to isInstalled(it),
                "quality" to it.quality,
            )
        }
    }

    private fun status(): Map<String, Any?> {
        val t = tts
        val voices = if (t != null && ready) arabicVoices(t) else emptyList()
        val langStatus = try {
            if (t != null && ready) t.isLanguageAvailable(Locale("ar")) else TextToSpeech.LANG_NOT_SUPPORTED
        } catch (_: Exception) {
            TextToSpeech.LANG_NOT_SUPPORTED
        }
        return mapOf(
            "ready" to ready,
            "engine" to engine,
            "engines" to installedEngines(),
            "arabicVoices" to voices.size,
            "arabicInstalled" to voices.count { isInstalled(it) && !it.isNetworkConnectionRequired },
            "arabicLanguage" to when (langStatus) {
                TextToSpeech.LANG_MISSING_DATA -> "missing_data"
                TextToSpeech.LANG_NOT_SUPPORTED -> "not_supported"
                else -> "available"
            },
        )
    }

    private fun pickVoice(t: TextToSpeech, language: String, preferred: List<String>): Voice? {
        val all = arabicVoices(t, language)
        if (all.isEmpty()) return null
        val usable = all.filter { isInstalled(it) }.ifEmpty { all }
        for (p in preferred) {
            usable.firstOrNull { it.name.equals(p, ignoreCase = true) }?.let { return it }
            usable.firstOrNull { it.name.contains(p, ignoreCase = true) }?.let { return it }
        }
        // الأفضل صوت منزّل وشغّال بدون نت (عشان جمل "النت مقطوع" تشتغل)
        return usable.sortedWith(
            compareBy<Voice> { it.isNetworkConnectionRequired }.thenByDescending { it.quality },
        ).first()
    }

    /** بيجهّز المحرّك للصوت المطلوب. بيرجّع اسم الصوت، أو null إذا ما في عربي. */
    private fun prepare(t: TextToSpeech, call: MethodCall): String? {
        val language = call.argument<String>("language") ?: "ar"
        val preferred = call.argument<List<String>>("voices") ?: emptyList()
        val pitch = (call.argument<Double>("pitch") ?: 1.0).toFloat()
        val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
        val voice = pickVoice(t, language, preferred)
        val ok = if (voice != null) {
            t.setVoice(voice) == TextToSpeech.SUCCESS
        } else {
            t.setLanguage(Locale.forLanguageTag(language)) >= TextToSpeech.LANG_AVAILABLE
        }
        t.setPitch(pitch)
        t.setSpeechRate(rate)
        if (!ok) return null
        return voice?.name ?: language
    }

    private fun noArabic(result: MethodChannel.Result) {
        result.error(
            "no_arabic_voice",
            "ما في صوت عربي منزّل على الموبايل. نزّله من الإعدادات ← تحويل النص إلى كلام",
            null,
        )
    }

    // ---------------------------------------------------------------- لملف

    private fun synthesize(call: MethodCall, result: MethodChannel.Result) {
        val t = tts
        if (!ready || t == null) {
            result.error("tts_unavailable", "خدمة تحويل النص لصوت مش شغالة على هاد الموبايل", null)
            return
        }
        val text = call.argument<String>("text") ?: ""
        val path = call.argument<String>("path") ?: run {
            result.error("bad_args", "path missing", null)
            return
        }
        val voiceName = prepare(t, call) ?: run {
            noArabic(result)
            return
        }

        val file = File(path)
        file.parentFile?.mkdirs()
        val partial = File("$path.part")
        partial.delete()
        val id = UUID.randomUUID().toString()
        var answered = false

        fun finish(ok: Boolean, err: String?) {
            if (answered) return
            answered = true
            callbacks.remove(id)
            if (ok && partial.exists() && partial.length() > 44 && partial.renameTo(file)) {
                result.success(mapOf("path" to file.absolutePath, "voice" to voiceName, "engine" to engine))
            } else {
                partial.delete()
                Log.w(TAG, "synthesize failed: ${err ?: "empty output"}")
                result.error("tts_failed", err ?: "empty output", null)
            }
        }

        callbacks[id] = { ok, err -> main.post { finish(ok, err) } }
        main.postDelayed({
            if (!answered) {
                // بعض المحرّكات بتكتب الملف وما بتقول إنها خلصت
                val looksDone = partial.exists() && partial.length() > 44
                finish(looksDone, "timeout")
            }
        }, SYNTH_TIMEOUT_MS)

        val status = try {
            t.synthesizeToFile(text, Bundle(), partial, id)
        } catch (e: Exception) {
            Log.w(TAG, "synthesizeToFile threw", e)
            TextToSpeech.ERROR
        }
        if (status != TextToSpeech.SUCCESS) finish(false, "synthesizeToFile returned $status")
    }

    // ---------------------------------------------------------------- مباشرة

    /** بيحكي النص مباشرة، وبيرد لما يخلص (true) أو يفشل (false). */
    private fun speak(call: MethodCall, result: MethodChannel.Result) {
        val t = tts
        if (!ready || t == null) {
            result.success(false)
            return
        }
        val text = call.argument<String>("text") ?: ""
        if (prepare(t, call) == null) {
            result.success(false)
            return
        }
        val id = UUID.randomUUID().toString()
        var answered = false
        fun finish(ok: Boolean) {
            if (answered) return
            answered = true
            callbacks.remove(id)
            result.success(ok)
        }
        callbacks[id] = { ok, _ -> main.post { finish(ok) } }
        // الوقت الأقصى حسب طول النص
        main.postDelayed({ finish(false) }, 8_000L + text.length * 150L)
        val params = Bundle().apply { putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1f) }
        val status = try {
            t.speak(text, TextToSpeech.QUEUE_FLUSH, params, id)
        } catch (_: Exception) {
            TextToSpeech.ERROR
        }
        if (status != TextToSpeech.SUCCESS) finish(false)
    }
}
