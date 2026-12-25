package com.luweibdeh.talking_walls

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import com.google.ar.core.ArCoreApk
import com.google.ar.core.exceptions.UnavailableUserDeclinedInstallationException
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import android.content.Context

/** صورة مرجع لحيط: ملفها وعرض الجزء المتعرّف عليه بالمتر. */
data class RefImage(val asset: String, val widthMeters: Float)

/**
 * جزء من الوجه فوق الرسمة. x وy مركز الجزء، وw وh حجمه، كلهم كنسبة من
 * عرض وطول صورة المرجع (0..1).
 * kind: eye / mouth / hand / restore
 */
data class FacePart(
    val kind: String,
    val asset: String,
    val x: Float,
    val y: Float,
    val w: Float,
    val h: Float,
    val flipX: Boolean,
    /** sticker: صورة فوق الرسمة. warp: الرسمة نفسها بتتحرك (عين أو تم). */
    val style: String = "sticker",
    /** ميلان خط العين أو الشفايف بالرسمة (للـ 3D). */
    val tilt: Float = 0f,
    /** قوس خط الشفايف: قديش الزوايا أوطى من النص. */
    val bow: Float = 0f,
    /** بؤبؤ كبير بيتحرك لحاله فوق بياض العين: x, y, w, h (فاضي = العين كلها بتنمدّ). */
    val iris: List<Float> = emptyList(),
    /** التم مغطّى بالشنب: ما بينفتح، الشنب بيرتفع واللحية بتنزل. */
    val covered: Boolean = false,
) {
    val isWarp: Boolean get() = style == "warp"
}

/** الرسمة بتطلع 3D: ملف العمق، وقديش بتطلع (نسبة من عرضها)، ومكان الرقبة. */
data class Relief(
    val asset: String,
    val depth: Float,
    val neckX: Float,
    val neckY: Float,
    val light: Float,
    /** الحروف حوالين التم بتلمع وهو بيحكي (0 = بلا). */
    val glint: Float = 0f,
    /** جفن من حروف: قديش تحت العين بناخد جلده (بطول العين). 0 = جفن ممدود عادي. */
    val lid: Float = 0f,
    /** الهوا بالقماش اللي برا الوجه (نسبة من العرض). */
    val wind: Float = 0f,
    /** وين بيطلّع عشان عيونه تيجي بعيون اللي قدّامه (-1..1). */
    val front: Float = 0f,
    /** إشي جنبه بيطلّع عليه لما يسكت (-1 شمال، 1 يمين، 0 = ما في). */
    val glance: Float = 0f,
    /** عمود واقف قدّام الرسمة: x، بُعده عن الحيط، نص عرضه (نسبة من عرضها). فاضي = ما في. */
    val post: List<Float> = emptyList(),
) {
    /**
     * قديش الجزء [p] مكشوف للكاميرا (1 = كله، 0 = العمود قدّامه).
     * eyeX: مكان الكاميرا على عرض الرسمة (0..1)، eyeOut: بُعدها عن الحيط، نسبة من العرض.
     * نفس الحساب بـ tools/relief_preview.py (in_view) وبالآيفون.
     */
    fun inView(p: FacePart, eyeX: Float, eyeOut: Float): Float {
        if (post.size < 3 || eyeOut <= post[1]) return 1f
        val s = post[1] / eyeOut
        val gap = kotlin.math.abs(p.x + (eyeX - p.x) * s - post[0]) - post[2] - 0.5f * p.w * (1f - s)
        val t = ((gap - 0.01f) / 0.03f).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }
}

data class WallSpec(
    val id: String,
    val images: List<RefImage>,
    val parts: List<FacePart>,
    val relief: Relief? = null,
)

/** حالة الوجه اللي بتبعتها Flutter كل شوي، والرسّام بيقرأها كل فريم. */
class FaceState {
    @Volatile var wallId: String? = null
    @Volatile var visible: Boolean = false
    @Volatile var face: Float = 0f
    @Volatile var restore: Float = 0f
    @Volatile var mouth: Float = 0f
    @Volatile var thinking: Boolean = false
    @Volatile var glance: Boolean = false
}

/**
 * الجسر بين Flutter والكود الأصلي على أندرويد:
 *  - talking_walls/ar        : أوامر (دعم الـ AR، إذن الكاميرا، إعداد الحيطان، حالة الوجه)
 *  - talking_walls/ar_events : أحداث (حيط انعرف/ضاع، أخطاء)
 *  - talking_walls/tts       : تحويل نص لملف صوت
 *  - talking_walls/ar_view   : شاشة الكاميرا
 */
class WallsNativePlugin(private val activity: Activity, engine: FlutterEngine) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        private const val TAG = "TalkingWalls"
        private const val CAMERA_REQUEST = 4711
    }

    private val messenger = engine.dartExecutor.binaryMessenger
    private val arChannel = MethodChannel(messenger, "talking_walls/ar")
    private val eventChannel = EventChannel(messenger, "talking_walls/ar_events")
    private val ttsChannel = MethodChannel(messenger, "talking_walls/tts")
    private val tts = TtsSynth(activity.applicationContext)
    private val main = Handler(Looper.getMainLooper())

    private var events: EventChannel.EventSink? = null
    private var pendingCamera: MethodChannel.Result? = null

    @Volatile var walls: List<WallSpec> = emptyList()
        private set
    val face = FaceState()
    var hostResumed = true
        private set
    private var view: ArWallView? = null

    init {
        arChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        ttsChannel.setMethodCallHandler(tts)
        engine.platformViewsController.registry.registerViewFactory(
            "talking_walls/ar_view",
            object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                    return ArWallView(activity, this@WallsNativePlugin)
                }
            },
        )
    }

    // ---------------------------------------------------------------- lifecycle

    fun onHostResume() {
        hostResumed = true
        view?.resumeSession()
    }

    fun onHostPause() {
        hostResumed = false
        view?.pauseSession()
    }

    fun dispose() {
        arChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        ttsChannel.setMethodCallHandler(null)
        tts.shutdown()
    }

    fun attachView(v: ArWallView) {
        view = v
    }

    fun detachView(v: ArWallView) {
        if (view === v) view = null
    }

    // ---------------------------------------------------------------- events

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
        events = sink
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    fun sendEvent(map: Map<String, Any?>) {
        main.post { events?.success(map) }
    }

    fun sendError(code: String, message: String) {
        Log.e(TAG, "$code: $message")
        sendEvent(mapOf("type" to "error", "code" to code, "message" to message))
    }

    fun sendWarning(message: String) {
        Log.w(TAG, message)
        sendEvent(mapOf("type" to "warning", "message" to message))
    }

    // ---------------------------------------------------------------- methods

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkSupport" -> checkSupport(result, 0)
            "requestInstall" -> requestInstall(result)
            "cameraPermission" -> cameraPermission(result)
            "openSettings" -> {
                val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                intent.data = Uri.fromParts("package", activity.packageName, null)
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                activity.startActivity(intent)
                result.success(true)
            }
            "configure" -> {
                try {
                    walls = parseWalls(call.argument<List<Map<String, Any?>>>("walls") ?: emptyList())
                    result.success(walls.size)
                } catch (e: Exception) {
                    result.error("bad_config", e.toString(), null)
                }
            }
            "setFace" -> {
                face.wallId = call.argument<String>("wall")
                face.visible = call.argument<Boolean>("visible") ?: false
                face.face = (call.argument<Double>("face") ?: 0.0).toFloat()
                face.restore = (call.argument<Double>("restore") ?: 0.0).toFloat()
                face.mouth = (call.argument<Double>("mouth") ?: 0.0).toFloat()
                face.thinking = call.argument<Boolean>("thinking") ?: false
                face.glance = call.argument<Boolean>("glance") ?: false
                result.success(null)
            }
            "restartTracking" -> {
                view?.restartTracking()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun checkSupport(result: MethodChannel.Result, attempt: Int) {
        val availability = try {
            ArCoreApk.getInstance().checkAvailability(activity)
        } catch (e: Exception) {
            result.success("unsupported")
            return
        }
        if (availability.isTransient && attempt < 15) {
            main.postDelayed({ checkSupport(result, attempt + 1) }, 200)
            return
        }
        result.success(
            when (availability) {
                ArCoreApk.Availability.SUPPORTED_INSTALLED -> "supported"
                ArCoreApk.Availability.SUPPORTED_APK_TOO_OLD,
                ArCoreApk.Availability.SUPPORTED_NOT_INSTALLED -> "needs_install"
                else -> "unsupported"
            },
        )
    }

    private fun requestInstall(result: MethodChannel.Result) {
        try {
            when (ArCoreApk.getInstance().requestInstall(activity, true)) {
                ArCoreApk.InstallStatus.INSTALLED -> result.success("installed")
                ArCoreApk.InstallStatus.INSTALL_REQUESTED -> result.success("requested")
                else -> result.success("unsupported")
            }
        } catch (e: UnavailableUserDeclinedInstallationException) {
            result.success("declined")
        } catch (e: Exception) {
            result.success("unsupported")
        }
    }

    private fun cameraPermission(result: MethodChannel.Result) {
        if (activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        pendingCamera?.success(false)
        pendingCamera = result
        activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), CAMERA_REQUEST)
    }

    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != CAMERA_REQUEST) return
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingCamera?.success(granted)
        pendingCamera = null
    }

    // ---------------------------------------------------------------- helpers

    private fun parseWalls(raw: List<Map<String, Any?>>): List<WallSpec> = raw.map { w ->
        @Suppress("UNCHECKED_CAST")
        val images = (w["images"] as? List<Map<String, Any?>> ?: emptyList()).map {
            RefImage(it["asset"] as String, ((it["widthMeters"] as? Number) ?: 0).toFloat())
        }
        @Suppress("UNCHECKED_CAST")
        val parts = (w["parts"] as? List<Map<String, Any?>> ?: emptyList()).map {
            FacePart(
                kind = it["kind"] as String,
                asset = it["asset"] as String,
                x = (it["x"] as Number).toFloat(),
                y = (it["y"] as Number).toFloat(),
                w = (it["w"] as Number).toFloat(),
                h = (it["h"] as Number).toFloat(),
                flipX = it["flipX"] as? Boolean ?: false,
                style = it["style"] as? String ?: "sticker",
                tilt = ((it["tilt"] as? Number) ?: 0).toFloat(),
                bow = ((it["bow"] as? Number) ?: 0).toFloat(),
                iris = (it["iris"] as? List<*>)?.map { v -> (v as Number).toFloat() }?.takeIf { v -> v.size == 4 } ?: emptyList(),
                covered = it["covered"] as? Boolean ?: false,
            )
        }
        val relief = (w["relief"] as? Map<*, *>)?.let {
            Relief(
                asset = it["asset"] as String,
                depth = (it["depth"] as Number).toFloat(),
                neckX = (it["neckX"] as Number).toFloat(),
                neckY = (it["neckY"] as Number).toFloat(),
                light = (it["light"] as Number).toFloat(),
                glint = ((it["glint"] as? Number) ?: 0).toFloat(),
                lid = ((it["lid"] as? Number) ?: 0).toFloat(),
                wind = ((it["wind"] as? Number) ?: 0).toFloat(),
                front = ((it["front"] as? Number) ?: 0).toFloat(),
                glance = ((it["glance"] as? Number) ?: 0).toFloat(),
                post = (it["post"] as? List<*>)?.map { v -> (v as Number).toFloat() } ?: emptyList(),
            )
        }
        WallSpec(w["id"] as String, images, parts, relief)
    }

    /** بيقرأ أي ملف من ملفات Flutter (assets). */
    fun loadAssetBytes(asset: String): ByteArray? {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
        return try {
            activity.assets.open(key).use { it.readBytes() }
        } catch (e: Exception) {
            sendWarning("ما قدرت أفتح الملف $asset: ${e.message}")
            null
        }
    }

    /** بيقرأ صورة من ملفات Flutter (assets) وبيصغّرها لحد maxDim. */
    fun loadAssetBitmap(asset: String, maxDim: Int): Bitmap? {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            activity.assets.open(key).use { BitmapFactory.decodeStream(it, null, bounds) }
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= maxDim || bounds.outHeight / (sample * 2) >= maxDim) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val bmp = activity.assets.open(key).use { BitmapFactory.decodeStream(it, null, opts) }
                ?: return null
            val largest = maxOf(bmp.width, bmp.height)
            if (largest <= maxDim) {
                bmp
            } else {
                val scale = maxDim.toFloat() / largest
                Bitmap.createScaledBitmap(bmp, (bmp.width * scale).toInt(), (bmp.height * scale).toInt(), true)
            }
        } catch (e: Exception) {
            sendWarning("ما قدرت أفتح الصورة $asset: ${e.message}")
            null
        }
    }
}
