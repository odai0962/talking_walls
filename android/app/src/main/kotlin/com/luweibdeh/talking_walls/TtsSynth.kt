package com.luweibdeh.talking_walls

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/**
 * بيحوّل نص لملف WAV بصوت الموبايل. بنكتب لملف بدل ما نحكي مباشرة عشان:
 *  1) نحسب علو الصوت ونحرّك التم معه،
 *  2) الصوت يطلع من تطبيقنا فيتسجّل مع تسجيل الشاشة.
 */
class TtsSynth(private val context: Context) : MethodChannel.MethodCallHandler {
    private var tts: TextToSpeech? = null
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

        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String?) {
            utteranceId?.let { callbacks.remove(it)?.invoke(false, "tts error") }
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            utteranceId?.let { callbacks.remove(it)?.invoke(false, "tts error $errorCode") }
        }
    }

    private fun whenReady(action: () -> Unit) {
        if (ready || failed) {
            action()
            return
        }
        waiting.add(action)
        if (tts == null) {
            tts = TextToSpeech(context) { status ->
                main.post {
                    ready = status == TextToSpeech.SUCCESS
                    failed = !ready
                    if (ready) tts?.setOnUtteranceProgressListener(listener)
                    val queued = waiting.toList()
                    waiting.clear()
                    queued.forEach { it() }
                }
            }
        }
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
            "voices" -> whenReady {
                val t = tts
                if (!ready || t == null) {
                    result.success(emptyList<Map<String, Any?>>())
                } else {
                    result.success(
                        (t.voices ?: emptySet()).filter { it.locale.language == "ar" }.map {
                            mapOf(
                                "name" to it.name,
                                "locale" to it.locale.toLanguageTag(),
                                "network" to it.isNetworkConnectionRequired,
                                "quality" to it.quality,
                            )
                        },
                    )
                }
            }
            "synthesize" -> whenReady { synthesize(call, result) }
            else -> result.notImplemented()
        }
    }

    private fun pickVoice(t: TextToSpeech, language: String, preferred: List<String>): Voice? {
        val all = (t.voices ?: emptySet()).filter { it.locale.language == language.substringBefore('-') }
        if (all.isEmpty()) return null
        for (p in preferred) {
            all.firstOrNull { it.name.equals(p, ignoreCase = true) }?.let { return it }
            all.firstOrNull { it.name.contains(p, ignoreCase = true) }?.let { return it }
        }
        // الأفضل صوت شغّال بدون نت (عشان جمل "النت مقطوع" تشتغل)
        return all.sortedWith(
            compareBy<Voice> { it.isNetworkConnectionRequired }.thenByDescending { it.quality },
        ).first()
    }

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
        val language = call.argument<String>("language") ?: "ar"
        val preferred = call.argument<List<String>>("voices") ?: emptyList()
        val pitch = (call.argument<Double>("pitch") ?: 1.0).toFloat()
        val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()

        val voice = pickVoice(t, language, preferred)
        if (voice != null) {
            t.voice = voice
        } else {
            t.language = Locale.forLanguageTag(language)
        }
        t.setPitch(pitch)
        t.setSpeechRate(rate)

        val file = File(path)
        file.parentFile?.mkdirs()
        val id = UUID.randomUUID().toString()
        callbacks[id] = { ok, err ->
            main.post {
                if (ok && file.exists() && file.length() > 44) {
                    result.success(mapOf("path" to file.absolutePath, "voice" to (voice?.name ?: language)))
                } else {
                    result.error("tts_failed", err ?: "empty output", null)
                }
            }
        }
        val status = t.synthesizeToFile(text, Bundle(), file, id)
        if (status != TextToSpeech.SUCCESS) {
            callbacks.remove(id)
            result.error("tts_failed", "synthesizeToFile returned $status", null)
        }
    }
}
