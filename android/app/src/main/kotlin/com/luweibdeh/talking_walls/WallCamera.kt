package com.luweibdeh.talking_walls

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.graphics.ImageFormat
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.Image
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Range
import android.util.Size
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.max
import kotlin.math.sqrt

/**
 * الكاميرا الخلفية مباشرة (Camera2). ما بدنا غير الصورة وعدسة الكاميرا، لأن WallTracker
 * بيعرف مكان الحيط من الصورة نفسها. فالتطبيق بيشتغل على أي موبايل، بدون خدمة AR.
 */
internal class WallCamera(
    private val activity: Activity,
    private val onError: (code: String, message: String) -> Unit,
) {
    private val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    private val gyro = Gyro(activity)
    private var thread: HandlerThread? = null
    private var handler: Handler? = null

    // onOpened ممكن يوصل بعد ما سكّرنا: كل فتحة إلها رقم، والقديم بينتسى
    private val lock = Any()
    private var opening = 0
    private var device: CameraDevice? = null
    private var reader: ImageReader? = null

    /** fx, fy, cx, cy ببكسلات الصورة. */
    val lens = FloatArray(4)

    /** قديش لازم تلفّ الصورة (مع عقارب الساعة) عشان تطلع واقفة والتلفون بوضعه الطبيعي. */
    var sensorTurn = 90
        private set
    private var realtime = true
    private val inPhone = FloatArray(9) // محاور الصورة (x يمين، y لتحت، z لقدّام) بمحاور التلفون
    private var lastTurn: FloatArray? = null
    private var lastTime = 0L

    /** قديش لفّ التلفون بين آخر صورتين (صف صف)، أو null إذا ما بنعرف. */
    var turn: FloatArray? = null
        private set

    /** سرعة اللفّ، راديان بالثانية. */
    var speed = 0f
        private set

    @SuppressLint("MissingPermission") // شاشة البداية بتطلب الإذن قبل ما نوصل لهون
    fun open() {
        close()
        val id: String
        val size: Size
        val c: CameraCharacteristics
        try {
            id = pick() ?: return onError("no_camera", "ما لقيت كاميرا خلفية")
            c = manager.getCameraCharacteristics(id)
            size = pickSize(c)
            measure(c, size)
        } catch (e: Exception) {
            onError("camera_unavailable", e.toString())
            return
        }
        gyro.start()
        val t = HandlerThread("walls-camera").also { it.start() }
        val h = Handler(t.looper)
        thread = t
        handler = h
        val r = ImageReader.newInstance(size.width, size.height, ImageFormat.YUV_420_888, 3)
        val mine: Int
        synchronized(lock) {
            mine = ++opening
            reader = r
        }
        try {
            manager.openCamera(
                id,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(d: CameraDevice) {
                        synchronized(lock) {
                            if (mine != opening) {
                                d.close()
                                return
                            }
                            device = d
                        }
                        begin(d, r, c, h, mine)
                    }

                    override fun onDisconnected(d: CameraDevice) = lost(d, "الكاميرا انأخذت")

                    override fun onError(d: CameraDevice, error: Int) = lost(d, "camera error $error")

                    private fun lost(d: CameraDevice, why: String) {
                        d.close()
                        val current = synchronized(lock) {
                            if (device === d) device = null
                            mine == opening
                        }
                        if (current) onError("camera_unavailable", why)
                    }
                },
                h,
            )
        } catch (e: Exception) {
            onError("camera_unavailable", e.toString())
        }
    }

    @Suppress("DEPRECATION") // الطريقة الجديدة بدها أندرويد 9، وهاي بتشتغل على الكل
    private fun begin(d: CameraDevice, r: ImageReader, c: CameraCharacteristics, h: Handler, mine: Int) {
        try {
            val request = d.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(r.surface)
                val af = c.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES) ?: IntArray(0)
                for (mode in intArrayOf(
                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO,
                    CaptureRequest.CONTROL_AF_MODE_AUTO,
                )) {
                    if (mode in af) {
                        set(CaptureRequest.CONTROL_AF_MODE, mode)
                        break
                    }
                }
                // تثبيت الفيديو بيقصّ الصورة وبيحرّكها، فبيخرّب الحساب
                set(CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE, CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE_OFF)
                pickRate(c)?.let { set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, it) }
            }.build()
            d.createCaptureSession(
                listOf(r.surface),
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(s: CameraCaptureSession) {
                        try {
                            synchronized(lock) {
                                if (mine == opening) s.setRepeatingRequest(request, null, h)
                            }
                        } catch (e: Exception) {
                            failed(e.toString())
                        }
                    }

                    override fun onConfigureFailed(s: CameraCaptureSession) = failed("configure failed")
                },
                h,
            )
        } catch (e: Exception) {
            failed(e.toString())
        }
    }

    private fun failed(why: String) {
        // سكّرناها إحنا وهي عم تفتح؟ مش غلط
        if (synchronized(lock) { device != null }) onError("camera_unavailable", why)
    }

    /** بس بعد ما خيط الرسم يوقف: هو اللي بيقرأ الصور. */
    fun close() {
        val d: CameraDevice?
        val r: ImageReader?
        synchronized(lock) {
            opening++
            d = device
            r = reader
            device = null
            reader = null
        }
        try {
            d?.close()
        } catch (_: Exception) {
        }
        r?.close()
        thread?.quitSafely()
        thread = null
        handler = null
        gyro.stop()
        turn = null
        lastTurn = null
        lastTime = 0L
        speed = 0f
    }

    /** أحدث صورة إذا في إشي جديد. اللي بياخدها لازم يسكّرها. */
    fun latest(): Image? {
        val image = try {
            synchronized(lock) { reader }?.acquireLatestImage()
        } catch (_: IllegalStateException) {
            null
        } ?: return null
        // وقت الصورة بنفس ساعة الحسّاس
        val shift = if (realtime) 0L else SystemClock.elapsedRealtimeNanos() - System.nanoTime()
        val now = gyro.at(image.timestamp + shift)?.let { times(it, inPhone) }
        val old = lastTurn
        val seconds = (image.timestamp - lastTime) / 1e9f
        turn = null
        speed = 0f
        if (now != null && old != null && seconds > 0f && seconds < 0.5f) {
            val t = fromTo(old, now)
            turn = t
            speed = acos(((t[0] + t[4] + t[8] - 1f) / 2f).coerceIn(-1f, 1f)) / seconds
        }
        lastTurn = now
        lastTime = image.timestamp
        return image
    }

    // ---------------------------------------------------------------- اختيار الكاميرا

    private fun pick(): String? {
        val back = manager.cameraIdList.filter {
            manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
        }
        return back.firstOrNull() ?: manager.cameraIdList.firstOrNull()
    }

    /** 1920x1080 إذا بتقدر الكاميرا عليها بـ 30 صورة بالثانية، وإلا أقرب إشي. */
    private fun pickSize(c: CameraCharacteristics): Size {
        val map = c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: throw IllegalStateException("no sizes")
        val all = map.getOutputSizes(ImageFormat.YUV_420_888).filter { it.width >= it.height }
        val fast = all.filter {
            val step = map.getOutputMinFrameDuration(ImageFormat.YUV_420_888, it)
            step <= 34_000_000L
        }.ifEmpty { all }
        fun cost(s: Size): Double {
            val area = s.width.toDouble() * s.height / (1920.0 * 1080.0)
            val shape = s.width.toDouble() / s.height / (16.0 / 9.0)
            return (if (area > 1) 2 * (area - 1) else 1 - area) + abs(shape - 1)
        }
        return fast.minByOrNull { cost(it) } ?: throw IllegalStateException("no sizes")
    }

    /** لحد 30 صورة بالثانية، وبالعتمة بتبطّئ شوي عشان الصورة تضل مضوية. */
    private fun pickRate(c: CameraCharacteristics): Range<Int>? {
        val all = c.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES) ?: return null
        return all.filter { it.upper == 30 }.minByOrNull { abs(it.lower - 15) }
    }

    /** عدسة الكاميرا بالبكسل: من معايرة المصنع إذا موجودة، وإلا من بُعد العدسة وحجم الحسّاس. */
    private fun measure(c: CameraCharacteristics, size: Size) {
        sensorTurn = c.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        realtime = c.get(CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE) ==
            CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE_REALTIME
        val pixels = c.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
        val active = c.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
        val aw = (active?.width() ?: pixels?.width ?: size.width).toFloat()
        val ah = (active?.height() ?: pixels?.height ?: size.height).toFloat()
        var fx = 0f
        var fy = 0f
        var cx = aw / 2
        var cy = ah / 2
        val known = if (Build.VERSION.SDK_INT >= 28) c.get(CameraCharacteristics.LENS_INTRINSIC_CALIBRATION) else null
        if (known != null && known.size >= 4 && known[0] > 0.3f * aw && known[0] < 4f * aw &&
            abs(known[0] / known[1] - 1f) < 0.05f && abs(known[2] / cx - 1f) < 0.1f && abs(known[3] / cy - 1f) < 0.1f
        ) {
            fx = known[0]
            fy = known[1]
            cx = known[2]
            cy = known[3]
        } else {
            val f = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.firstOrNull() ?: 0f
            val mm = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
            if (f > 0f && mm != null && mm.width > 0f && pixels != null) fx = f / mm.width * pixels.width
            if (fx < 0.3f * aw || fx > 4f * aw) fx = 0.75f * aw // كاميرا موبايل عادية
            fy = fx
        }
        // الصورة هي نص الحسّاس، مقصوصة لشكلها
        val scale = max(size.width / aw, size.height / ah)
        lens[0] = fx * scale
        lens[1] = fy * scale
        lens[2] = (cx - aw / 2) * scale + size.width / 2f
        lens[3] = (cy - ah / 2) * scale + size.height / 2f

        // محاور التلفون: x يمين، y لفوق، z لعند الشخص
        val (rx, ry) = when (sensorTurn) {
            0 -> floatArrayOf(1f, 0f) to floatArrayOf(0f, -1f)
            180 -> floatArrayOf(-1f, 0f) to floatArrayOf(0f, 1f)
            270 -> floatArrayOf(0f, 1f) to floatArrayOf(1f, 0f)
            else -> floatArrayOf(0f, -1f) to floatArrayOf(-1f, 0f)
        }
        inPhone[0] = rx[0]; inPhone[1] = ry[0]; inPhone[2] = 0f
        inPhone[3] = rx[1]; inPhone[4] = ry[1]; inPhone[5] = 0f
        inPhone[6] = 0f; inPhone[7] = 0f; inPhone[8] = -1f
    }

    companion object {
        fun available(context: Context): Boolean = try {
            (context.getSystemService(Context.CAMERA_SERVICE) as CameraManager).cameraIdList.isNotEmpty()
        } catch (_: Exception) {
            false
        }

        private fun times(a: FloatArray, b: FloatArray): FloatArray {
            val o = FloatArray(9)
            for (i in 0..2) for (j in 0..2) o[i * 3 + j] = a[i * 3] * b[j] + a[i * 3 + 1] * b[3 + j] + a[i * 3 + 2] * b[6 + j]
            return o
        }

        /** nowᵀ · old: نقطة بمحاور الصورة القديمة، وين صارت بمحاور الجديدة. */
        private fun fromTo(old: FloatArray, now: FloatArray): FloatArray {
            val o = FloatArray(9)
            for (i in 0..2) for (j in 0..2) o[i * 3 + j] = now[i] * old[j] + now[3 + i] * old[3 + j] + now[6 + i] * old[6 + j]
            return o
        }
    }
}

/** كيف التلفون ملفوف بأي لحظة (من حسّاس الحركة). بيساعد بس لما الحركة سريعة، فإذا مش موجود عادي. */
private class Gyro(context: Context) : SensorEventListener {
    private val manager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val sensor = manager?.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
        ?: manager?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
    private val times = LongArray(SIZE)
    private val turns = Array(SIZE) { FloatArray(4) }
    private var count = 0
    private val q = FloatArray(4)
    private val matrix = FloatArray(9)
    private var thread: HandlerThread? = null

    fun start() {
        val s = sensor ?: return
        val t = HandlerThread("walls-gyro").also { it.start() }
        thread = t
        synchronized(this) { count = 0 }
        manager?.registerListener(this, s, 5000, Handler(t.looper))
    }

    fun stop() {
        manager?.unregisterListener(this)
        thread?.quitSafely()
        thread = null
    }

    override fun onSensorChanged(e: SensorEvent) {
        synchronized(this) {
            val i = count % SIZE
            SensorManager.getQuaternionFromVector(turns[i], e.values)
            times[i] = e.timestamp
            count++
        }
    }

    override fun onAccuracyChanged(s: Sensor?, accuracy: Int) = Unit

    /** من محاور التلفون للأرض (صف صف)، أو null إذا ما في قراءة قريبة من هاللحظة. */
    fun at(time: Long): FloatArray? = synchronized(this) {
        if (count < 2) return null
        var after = -1
        for (k in count - 1 downTo max(0, count - SIZE)) {
            val i = k % SIZE
            if (times[i] > time) {
                after = i
                continue
            }
            val gap = time - times[i]
            if (after < 0) {
                if (gap > 30_000_000L) return null
                for (n in 0..3) q[n] = turns[i][n]
            } else {
                val f = gap.toFloat() / max(1L, times[after] - times[i])
                val a = turns[i]
                val b = turns[after]
                val s = if (a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3] < 0f) -1f else 1f
                for (n in 0..3) q[n] = a[n] * (1f - f) + s * b[n] * f
            }
            val len = sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3])
            if (len < 1e-6f) return null
            val w = q[0] / len
            val x = q[1] / len
            val y = q[2] / len
            val z = q[3] / len
            matrix[0] = 1 - 2 * (y * y + z * z); matrix[1] = 2 * (x * y - w * z); matrix[2] = 2 * (x * z + w * y)
            matrix[3] = 2 * (x * y + w * z); matrix[4] = 1 - 2 * (x * x + z * z); matrix[5] = 2 * (y * z - w * x)
            matrix[6] = 2 * (x * z - w * y); matrix[7] = 2 * (y * z + w * x); matrix[8] = 1 - 2 * (x * x + y * y)
            return matrix
        }
        return null
    }

    private companion object {
        const val SIZE = 128
    }
}
