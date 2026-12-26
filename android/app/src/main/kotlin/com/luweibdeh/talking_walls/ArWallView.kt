package com.luweibdeh.talking_walls

import android.app.Activity
import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.Build
import android.os.SystemClock
import android.view.Surface
import android.view.View
import io.flutter.plugin.platform.PlatformView
import java.util.Random
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.min
import kotlin.math.sin

/** الرمش، نعومة حركة التم، ظهور واختفاء الوجه، وحركة إيد "بفكّر". */
internal class FaceAnimator {
    private val rnd = Random()
    private var last = 0L
    private var nextBlink = 0L
    private var blinkStart = -1L
    private var secondBlink = false

    var vis = 0f
        private set
    var face = 0f
        private set
    var restore = 0f
        private set
    var mouth = 0f
        private set
    var think = 0f
        private set
    var blink = 0f
        private set
    var time = 0f
        private set

    // وين العيون بتطلّع (-1..1). للرسمة اللي بتتحرك بنفسها (warp)
    var gazeX = 0f
        private set
    var gazeY = 0f
        private set
    private var gazeTargetX = 0f
    private var gazeTargetY = 0f
    private var nextGaze = 0L

    // للرسمة اللي بتطلع 3D: قديش طالعة (0 = مستوية تماماً)، والنفَس، وحركة الراس بالراديان
    var rise = 0f
        private set
    var breath = 0f
        private set
    var headPitch = 0f
        private set
    var headYaw = 0f
        private set
    var headRoll = 0f
        private set
    private var riseLinear = 0f
    private var lookDown = 0f

    /** قديش بيحكي هلق (0..1، ناعم)، وموجة اللمعة على الحروف حوالين تمه. */
    var talk = 0f
        private set
    val glintPhase: Float get() = (7f * time) % 6.2831855f

    /** الهوا بالحطة: موجة بتمشي، ومرة أقوى ومرة أخف. */
    val windPhase: Float get() = (1.5f * time) % 6.2831855f
    val gust: Float get() = 0.7f + 0.3f * sin(0.37f * time)
    private var glancing = false
    private var viewer = 0f
    private var viewerUp = 0f
    private var aside = 0f

    /** مكان الكاميرا بالنسبة لنص الرسمة، بالمتر: يمين، ولبرا. */
    var eyeX = 0f
        private set
    var eyeOut = 100f
        private set

    /** من وين الشخص بيطلّع على الحيط، بالمتر من نص الرسمة: يمين، ولبرا، وتحت. */
    fun look(x: Float, out: Float, z: Float) {
        val side = atan2(x, out)
        val down = atan2(z, out)
        eyeX = x
        eyeOut = out
        viewer = side.coerceIn(-0.7f, 0.7f)
        viewerUp = down.coerceIn(-0.7f, 0.7f)
    }

    /** لحيط الـ 3D: بيطلع بثانية ونص، وبيرجع أسرع. وعيونه وراسه بيلحقوا الشخص شوي. */
    fun updateRelief(dt: Float, awake: Boolean) {
        riseLinear = approach(riseLinear, if (awake) 1f else 0f, if (awake) dt / 1.5f else dt / 0.7f)
        rise = riseLinear * riseLinear * (3f - 2f * riseLinear)
        talk += ((if (mouth > 0.06f) 1f else 0f) - talk) * min(1f, dt * 3f)
        breath = 0.05f * sin(1.5f * time)
        // إذا الرسمة عالية والشخص تحت، الراس بينزل شوي لعنده
        lookDown += (0.08f * viewerUp - lookDown) * min(1f, dt * 3f)
        headPitch = 0.012f * sin(0.9f * time) + talk * (0.020f * sin(5.1f * time) + 0.012f * sin(8.3f * time + 1f)) -
            0.05f * think + lookDown
        val yaw = 0.014f * sin(0.6f * time + 0.7f) + talk * 0.014f * sin(2.3f * time) + 0.10f * viewer
        headYaw += (yaw + 0.05f * aside - headYaw) * min(1f, dt * 5f)
        headRoll = 0.008f * sin(0.5f * time + 2f) + talk * 0.008f * sin(3.1f * time)
    }

    /** رمشة + تضييق العيون وهو بيفكّر. */
    val eyeClose: Float get() = maxOf(blink, 0.22f * think)

    private fun approach(v: Float, target: Float, step: Float): Float =
        if (v < target) min(target, v + step) else maxOf(target, v - step)

    /** relief: شكل الحيط إذا بيطلع 3D، أو null. */
    fun update(nowMs: Long, s: FaceState, relief: Relief? = null) {
        val dt = if (last == 0L) 0f else ((nowMs - last) / 1000f).coerceIn(0f, 0.1f)
        last = nowMs
        time += dt
        vis = approach(vis, if (s.visible) 1f else 0f, dt * 5f)
        face = s.face.coerceIn(0f, 1f)
        restore = s.restore.coerceIn(0f, 1f)
        mouth += (s.mouth.coerceIn(0f, 1f) - mouth) * min(1f, dt * 22f)
        think = approach(think, if (s.thinking) 1f else 0f, dt * 4f)

        // النظرة: نقلات صغيرة كل كم ثانية، وبيطلّع لفوق وهو بيفكّر
        if (nextGaze == 0L || nowMs >= nextGaze) {
            if (rnd.nextFloat() < 0.4f) {
                gazeTargetX = 0f
                gazeTargetY = 0f
            } else {
                gazeTargetX = (rnd.nextFloat() * 2f - 1f) * 0.6f
                gazeTargetY = (rnd.nextFloat() * 2f - 1f) * 0.3f
            }
            nextGaze = nowMs + 1500 + rnd.nextInt(2500)
            // وهو ساكت، كل شوي بيطلّع عاللي جنبه (الجمل)
            glancing = !glancing && relief != null && relief.glance != 0f && talk < 0.1f && think <= 0f && rnd.nextFloat() < 0.5f
        }
        if (talk > 0.3f || think > 0f) glancing = false
        aside = if (relief != null && (glancing || s.glance)) relief.glance else 0f
        // بالـ 3D العيون بتلحق الشخص وين ما راح، مع نقلات أصغر
        val lookX = when {
            relief == null -> gazeTargetX
            aside != 0f -> aside
            else -> (relief.front + 1.2f * viewer + 0.35f * gazeTargetX).coerceIn(-1f, 1f)
        }
        val lookY = if (relief != null) (0.6f * viewerUp + 0.35f * gazeTargetY).coerceIn(-1f, 1f) else gazeTargetY
        val tx = lookX * (1f - think) + (-0.5f) * think
        val ty = lookY * (1f - think) + (-0.9f) * think
        gazeX += (tx - gazeX) * min(1f, dt * 8f)
        gazeY += (ty - gazeY) * min(1f, dt * 8f)

        if (nextBlink == 0L) nextBlink = nowMs + 1500 + rnd.nextInt(3500)
        if (blinkStart < 0 && nowMs >= nextBlink) blinkStart = nowMs
        if (blinkStart >= 0) {
            val t = (nowMs - blinkStart) / 170f
            if (t >= 1f) {
                blink = 0f
                blinkStart = -1
                if (!secondBlink && rnd.nextFloat() < 0.2f) {
                    secondBlink = true
                    nextBlink = nowMs + 110
                } else {
                    secondBlink = false
                    nextBlink = nowMs + 1800 + rnd.nextInt(4200)
                }
            } else {
                blink = if (t < 0.5f) t * 2f else (1f - t) * 2f
            }
        }
        if (relief != null) updateRelief(dt, s.visible && s.face > 0.5f)
    }

    /** لما ينتقل لحيط تاني، بيبلّش من مستوي. */
    fun resetRelief() {
        riseLinear = 0f
        rise = 0f
        headYaw = 0f
        lookDown = 0f
    }
}

/**
 * شاشة الكاميرا: WallCamera بتجيب الصورة، و WallTracker بيعرف الحيط ومكانه من نفس
 * الصورة اللي بتنعرض، فالوجه بيضل ملزوق بالرسمة بدون تأخير.
 */
class ArWallView(
    private val activity: Activity,
    private val plugin: WallsNativePlugin,
) : PlatformView, GLSurfaceView.Renderer {

    private val glView = GLSurfaceView(activity)
    private val camera = WallCamera(activity, plugin::sendError)

    @Volatile private var configured = false
    @Volatile private var running = false
    @Volatile private var destroyed = false

    private var viewW = 1
    private var viewH = 1
    private var rotation = Surface.ROTATION_0
    private var reliefReady = false
    private var statueReady = false

    private val picture = CameraPicture()
    private val quads = QuadRenderer()
    private val relief = ReliefRenderer()
    private val statues = StatueRenderer()
    private val textures = HashMap<String, Int>()
    private val tracked = HashMap<String, Boolean>()
    private val orderedParts = HashMap<String, List<FacePart>>()
    private val animator = FaceAnimator()

    // وين الحيط: المتعرّف، وآخر جواب منه
    @Volatile private var tracker: WallTracker? = null
    private var trackerWalls: List<WallSpec> = emptyList()
    private val shapes = HashMap<String, Float>() // طول صورة المرجع على عرضها
    private var seen: WallSpec? = null
    private var shown: String? = null
    private var light = 128f
    private val seenPart = floatArrayOf(-1f, -1f, 2f, 2f)

    private var reportedAt = 0L

    private val proj = FloatArray(16)
    private val anchor = FloatArray(16)
    private val model = FloatArray(16)
    private val wallMvp = FloatArray(16)
    private val mvp = FloatArray(16)

    init {
        glView.preserveEGLContextOnPause = true
        glView.setEGLContextClientVersion(3)
        glView.setEGLConfigChooser(8, 8, 8, 8, 16, 0)
        glView.setRenderer(this)
        glView.renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
        plugin.attachView(this)
        studyWalls()
    }

    override fun getView(): View = glView

    override fun dispose() {
        destroyed = true
        pauseSession()
        tracker?.close() // خيط الرسم وقف (pauseSession)، فما حدا بيستخدمه
        tracker = null
        plugin.detachView(this)
    }

    // ---------------------------------------------------------------- session

    private fun studyWalls() {
        // المتعرّف بيدرس صور المرجع: بياخذ وقت، فبنعمله برا الخيط الرئيسي
        Thread {
            val walls = plugin.walls
            var count = 0
            val made = try {
                WallTracker()
            } catch (e: Throwable) {
                plugin.sendError("tracker", e.toString())
                return@Thread
            }
            for ((index, wall) in walls.withIndex()) {
                wall.statue?.let { statue ->
                    val data = plugin.loadAssetBytes(statue.views)
                    if (data != null && made.add(index, data)) {
                        count++
                    } else {
                        plugin.sendWarning("${statue.views} مش مزبوط، فالكاميرا ما رح تعرف ${wall.id}")
                    }
                }
                for (ref in wall.images) {
                    val bmp = plugin.loadAssetBitmap(ref.asset, 1280) ?: continue
                    if (made.add(index, bmp)) {
                        count++
                        shapes[wall.id] = bmp.height.toFloat() / bmp.width
                    } else {
                        plugin.sendWarning("صورة المرجع ${ref.asset} ما فيها تفاصيل كفاية للتعرّف عليها")
                    }
                    bmp.recycle()
                }
            }
            activity.runOnUiThread {
                if (destroyed) {
                    made.close()
                    return@runOnUiThread
                }
                trackerWalls = walls
                tracker = made
                configured = true
                plugin.sendEvent(mapOf("type" to "ready", "images" to count))
                resumeSession()
            }
        }.start()
    }

    fun resumeSession() {
        if (!configured || running || destroyed || !plugin.hostResumed) return
        running = true
        camera.open()
        glView.onResume()
    }

    fun pauseSession() {
        glView.onPause() // بيستنى لحد ما خيط الرسم يوقف
        if (running) camera.close()
        running = false
        resetTrackingState()
    }

    fun restartTracking() {
        glView.queueEvent { resetTrackingState() }
    }

    private fun resetTrackingState() {
        for ((id, isTracked) in tracked) {
            if (isTracked) plugin.sendEvent(mapOf("type" to "tracking", "wall" to id, "tracked" to false))
        }
        tracked.clear()
        seen = null
        shown = null
        tracker?.reset()
    }

    // ---------------------------------------------------------------- GL

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        textures.clear()
        try {
            picture.create()
            quads.create()
        } catch (e: Exception) {
            plugin.sendError("gl", e.toString())
        }
        reliefReady = false
        try {
            val vs = plugin.loadAssetBytes("assets/shaders/relief.vert")
            val fs = plugin.loadAssetBytes("assets/shaders/relief.frag")
            if (vs != null && fs != null) {
                relief.create(String(vs, Charsets.UTF_8), String(fs, Charsets.UTF_8))
                reliefReady = true
            }
        } catch (e: Exception) {
            // إذا الموبايل ما قدر يشغّل التحريك، بنكمّل بدونه (والصوت شغّال)
            plugin.sendWarning("تحريك الرسمة مش شغّال على هاد الموبايل: ${e.message}")
        }
        if (reliefReady) {
            for (wall in plugin.walls) {
                val shape = wall.relief ?: continue
                try {
                    relief.load(shape.asset, plugin::loadAssetBytes)
                } catch (e: Exception) {
                    plugin.sendWarning("${shape.asset}: ${e.message}. الرسمة رح تضل مستوية")
                }
            }
        }
        statueReady = false
        if (plugin.walls.any { it.statue != null }) {
            try {
                statues.create(plugin::loadAssetBytes)
                for (wall in plugin.walls) wall.statue?.let { statues.load(it.asset, plugin::loadAssetBytes) }
                statueReady = true
            } catch (e: Exception) {
                plugin.sendWarning("تحريك المجسّم مش شغّال على هاد الموبايل: ${e.message}")
            }
        }
        for (wall in plugin.walls) for (part in wall.parts) if (!part.isWarp) textureFor(part.asset)
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
        GLES20.glViewport(0, 0, width, height)
        viewW = width
        viewH = height
        rotation = try {
            if (Build.VERSION.SDK_INT >= 30) {
                activity.display?.rotation ?: Surface.ROTATION_0
            } else {
                @Suppress("DEPRECATION")
                activity.windowManager.defaultDisplay.rotation
            }
        } catch (_: Exception) {
            Surface.ROTATION_0
        }
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)
        if (!running || destroyed) return
        val t = tracker ?: return
        // الشاشة أسرع من الكاميرا: إذا ما في صورة جديدة، بتضل آخر وحدة ومكان الحيط فيها
        val fresh = camera.latest()?.use { picture.upload(it, viewW, viewH) } ?: false
        if (fresh) look(t)
        val upright = when (rotation) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
        picture.fit((camera.sensorTurn - upright + 360) % 360, viewW, viewH)
        picture.draw()

        // مين من الحيطان شايفينه هلق
        for (wall in trackerWalls) {
            val now = seen === wall && !t.guessing
            if ((tracked[wall.id] ?: false) != now) {
                tracked[wall.id] = now
                plugin.sendEvent(
                    mapOf("type" to "tracking", "wall" to wall.id, "tracked" to now, "facing" to if (now) facing(wall, t) else -1),
                )
            }
        }

        val nowMs = SystemClock.uptimeMillis()
        report(t, nowMs)
        val wall = seen?.takeIf { it.id == plugin.face.wallId }
        if (wall == null || wall.id != shown) {
            shown = wall?.id
            animator.resetRelief()
            statues.forget()
        }
        if (wall != null && wall.statue == null) stand(wall, t.pose)
        animator.update(nowMs, plugin.face, wall?.let { shapeOf(it) })
        if (wall == null) return
        if (wall.statue != null) {
            if (statueReady && statues.has(wall.statue.asset)) drawStatue(wall.statue, t.pose, nowMs, fresh)
            return
        }
        if (animator.vis <= 0.001f && animator.rise <= 0f) return
        drawFace(wall, t.pose)
    }

    private fun drawStatue(statue: StatueSpec, pose: FloatArray, nowMs: Long, fresh: Boolean) {
        val gray = picture.gray ?: return
        if (fresh) statues.light(statue.asset, gray, picture.width, picture.height, tracker?.lens ?: camera.lens, pose)
        toScreen()
        try {
            statues.draw(statue.asset, picture, pose, proj, plugin.face.acts, nowMs / 1000.0, viewW, viewH)
        } catch (e: Exception) {
            statueReady = false
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
            GLES20.glViewport(0, 0, viewW, viewH)
            plugin.sendWarning("تحريك المجسّم وقف: ${e.message}")
        }
    }

    /** أي وحدة من بنات المجسّم قدّام الكاميرا، أو -1. */
    private fun facing(wall: WallSpec?, t: WallTracker): Int =
        wall?.statue?.takeIf { statueReady }?.let { statues.facing(it.asset, t.pose) } ?: -1

    /** صورة الكاميرا للمتعرّف. */
    private fun look(t: WallTracker) {
        val gray = picture.gray ?: return
        val w = picture.width
        val h = picture.height
        val index = t.look(gray, w, h, w, camera.lens, camera.turn)
        seen = trackerWalls.getOrNull(index)
        t.part(seenPart)
        // قديش الدنيا مضوية: كم نقطة من الصورة بتكفي
        var sum = 0
        for (y in 0 until 12) for (x in 0 until 16) {
            sum += gray.get((2 * y + 1) * h / 24 * w + (2 * x + 1) * w / 32).toInt() and 255
        }
        light += (sum / 192f - light) * 0.2f
    }

    /** كل نص ثانية: شو الكاميرا شايفة، عشان الشاشة تعرف تساعد الشخص، وشاشة المطوّر تبيّن السبب. */
    private fun report(t: WallTracker, nowMs: Long) {
        if (nowMs - reportedAt < 500) return
        reportedAt = nowMs
        plugin.sendEvent(
            mapOf(
                "type" to "status",
                "reason" to when {
                    picture.width == 0 -> "starting"
                    light < 28f -> "insufficient_light"
                    camera.speed > 1.5f -> "excessive_motion"
                    else -> "none"
                },
                "wall" to seen?.id,
                "share" to t.pose[12].toDouble(),
                "matches" to t.search[0],
                "fits" to t.search[1],
                "near" to trackerWalls.getOrNull(t.search[2])?.id,
                "ms" to t.search[3],
                "facing" to facing(seen, t),
            ),
        )
    }

    /** عرض الرسمة بالمتر. تقريبي: كل إشي بيكبر ويصغر معه، فالصورة على شاشة بتطلع مزبوطة كمان. */
    private fun widthOf(wall: WallSpec): Float = wall.images.firstOrNull()?.widthMeters?.takeIf { it > 0f } ?: 3f

    /** وين الشخص واقف بالنسبة للحيط: x يمين، y لبرا، z لتحت. */
    private fun stand(wall: WallSpec, p: FloatArray) {
        val ex = widthOf(wall)
        fun eye(c: Int) = -(p[c] * p[3] + p[4 + c] * p[7] + p[8 + c] * p[11]) * ex
        animator.look(eye(0), maxOf(-eye(2), 0.05f), eye(1))
    }

    /** من نقطة على الحيط (x يمين، y لبرا، z لتحت، بالمتر) لمكانها على الشاشة. */
    private fun project(p: FloatArray, ex: Float) {
        // الكاميرا من الحيط
        for (row in 0..2) {
            anchor[row] = p[row * 4]
            anchor[4 + row] = -p[row * 4 + 2]
            anchor[8 + row] = p[row * 4 + 1]
            anchor[12 + row] = p[row * 4 + 3] * ex
        }
        anchor[3] = 0f
        anchor[7] = 0f
        anchor[11] = 0f
        anchor[15] = 1f
        toScreen()
        Matrix.multiplyMM(wallMvp, 0, proj, 0, anchor, 0)
    }

    /** proj: من محاور الكاميرا للشاشة، بنفس القصّة اللي معروضة فيها صورة الكاميرا. */
    private fun toScreen() {
        // من بكسلات صورة الكاميرا للشاشة، بنفس القصّة اللي معروضة فيها
        val near = 0.05f
        val far = 300f
        val lens = tracker?.lens ?: camera.lens
        for (row in 0..1) {
            val u = picture.uvToNdc[3 * row] / picture.width
            val v = picture.uvToNdc[3 * row + 1] / picture.height
            proj[row] = u * lens[0]
            proj[4 + row] = v * lens[1]
            proj[8 + row] = u * lens[2] + v * lens[3] + picture.uvToNdc[3 * row + 2]
            proj[12 + row] = 0f
        }
        proj[2] = 0f
        proj[6] = 0f
        proj[10] = (far + near) / (far - near)
        proj[14] = -2f * far * near / (far - near)
        proj[3] = 0f
        proj[7] = 0f
        proj[11] = 1f
        proj[15] = 0f
    }

    /** شكل الحيط الـ 3D إذا الموبايل بيقدر يرسمه، وإلا null (بترجع الرسمة المستوية). */
    private fun shapeOf(wall: WallSpec): Relief? =
        wall.relief?.takeIf { reliefReady && relief.has(it.asset) }

    private fun partsFor(wall: WallSpec): List<FacePart> = orderedParts.getOrPut(wall.id) {
        val order = mapOf("restore" to 0, "mouth" to 1, "eye" to 2, "hand" to 3)
        wall.parts.filter { !it.isWarp }.sortedBy { order[it.kind] ?: 4 }
    }

    private fun drawFace(wall: WallSpec, pose: FloatArray) {
        val ex = widthOf(wall)
        val ez = ex * (shapes[wall.id] ?: 1f)
        project(pose, ex)
        val a = animator

        // أول إشي: الرسمة نفسها بتتحرك (من صورة الكاميرا الحية)
        val warpAlpha = (a.vis * a.face).coerceIn(0f, 1f)
        val shape = shapeOf(wall)
        val moving = if (shape != null) a.rise > 0f else reliefReady && warpAlpha > 0.003f && wall.parts.any { it.isWarp }
        if (moving) {
            relief.draw(shape, wall.parts, picture.textureId, picture.ndcToUv, wallMvp, ex, ez, a, seenPart)
        }

        quads.begin()
        for (part in partsFor(wall)) {
            val tex = textureFor(part.asset)
            if (tex <= 0) continue
            var alpha = a.vis
            var cx = (part.x - 0.5f) * ex
            var cz = (part.y - 0.5f) * ez
            val w = part.w * ex
            var h = part.h * ez
            when (part.kind) {
                "restore" -> alpha *= a.restore
                "eye" -> {
                    alpha *= a.face
                    h *= (1f - 0.92f * a.blink)
                }
                "mouth" -> {
                    alpha *= a.face
                    h *= (0.12f + 0.88f * a.mouth)
                }
                "hand" -> {
                    alpha *= a.face * a.think
                    cx += (sin(a.time * 2f * PI.toFloat() * 2.2f) * 0.10f * w)
                    cz += (sin(a.time * 2f * PI.toFloat() * 4.4f) * 0.05f * h)
                }
                else -> alpha *= a.face
            }
            if (alpha <= 0.003f || h <= 0f) continue
            Matrix.setIdentityM(model, 0)
            Matrix.translateM(model, 0, cx, 0.002f, cz)
            Matrix.scaleM(model, 0, w, 1f, h)
            Matrix.multiplyMM(mvp, 0, wallMvp, 0, model, 0)
            quads.draw(tex, mvp, alpha.coerceIn(0f, 1f), part.flipX)
        }
        quads.end()
    }

    private fun textureFor(asset: String): Int {
        textures[asset]?.let { return it }
        val bmp = plugin.loadAssetBitmap(asset, 1024)
        val id = if (bmp == null) {
            -1
        } else {
            val t = Gl.texture(bmp)
            bmp.recycle()
            t
        }
        textures[asset] = id
        return id
    }
}
