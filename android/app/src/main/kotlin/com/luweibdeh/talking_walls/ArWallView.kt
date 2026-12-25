package com.luweibdeh.talking_walls

import android.app.Activity
import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.Build
import android.os.SystemClock
import android.view.Surface
import android.view.View
import com.google.ar.core.AugmentedImage
import com.google.ar.core.AugmentedImageDatabase
import com.google.ar.core.CameraConfig
import com.google.ar.core.CameraConfigFilter
import com.google.ar.core.Config
import com.google.ar.core.Pose
import com.google.ar.core.Session
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.CameraNotAvailableException
import com.google.ar.core.exceptions.ImageInsufficientQualityException
import com.google.ar.core.exceptions.UnavailableArcoreNotInstalledException
import com.google.ar.core.exceptions.UnavailableDeviceNotCompatibleException
import io.flutter.plugin.platform.PlatformView
import java.util.Random
import java.util.concurrent.ConcurrentHashMap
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
 * شاشة الكاميرا: جلسة ARCore بتدوّر على صور المرجع (Augmented Images)،
 * ولما تلاقي الحيط النشط بترسم فوقه العيون والتم بنفس الفريم، فالوجه
 * بيضل ملزوق بالرسمة بدون تأخير.
 */
class ArWallView(
    private val activity: Activity,
    private val plugin: WallsNativePlugin,
) : PlatformView, GLSurfaceView.Renderer {

    private val glView = GLSurfaceView(activity)
    private var session: Session? = null

    @Volatile private var configured = false
    @Volatile private var running = false
    @Volatile private var destroyed = false
    @Volatile private var displayChanged = true

    private var viewW = 1
    private var viewH = 1
    private var rotation = Surface.ROTATION_0
    private var cameraTextureSet = false
    private var reliefReady = false

    private val background = BackgroundRenderer()
    private val quads = QuadRenderer()
    private val relief = ReliefRenderer()
    private val mapping = CameraMapping()
    private val textures = HashMap<String, Int>()
    private val imageToWall = ConcurrentHashMap<String, String>()
    private val tracked = HashMap<String, Boolean>()
    private val fullImages = HashMap<String, AugmentedImage>()
    private val lastKnownImages = HashMap<String, AugmentedImage>()
    private val orderedParts = HashMap<String, List<FacePart>>()
    private val animator = FaceAnimator()

    // مكان الحيط بينعّم مع الوقت: بالـ 3D أي رجفة صغيرة بتبيّن
    private var steadyWall: String? = null
    private var steadyPose: Pose? = null
    private var steadyX = 0f
    private var steadyZ = 0f
    private var steadyAt = 0L

    private val proj = FloatArray(16)
    private val viewM = FloatArray(16)
    private val anchor = FloatArray(16)
    private val model = FloatArray(16)
    private val tmp = FloatArray(16)
    private val tmp2 = FloatArray(16)
    private val mvp = FloatArray(16)

    init {
        glView.preserveEGLContextOnPause = true
        glView.setEGLContextClientVersion(3)
        glView.setEGLConfigChooser(8, 8, 8, 8, 16, 0)
        glView.setRenderer(this)
        glView.renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
        plugin.attachView(this)
        createSession()
    }

    override fun getView(): View = glView

    override fun dispose() {
        destroyed = true
        pauseSession()
        try {
            session?.close()
        } catch (_: Exception) {
        }
        session = null
        plugin.detachView(this)
    }

    // ---------------------------------------------------------------- session

    private fun createSession() {
        val s = try {
            Session(activity)
        } catch (e: UnavailableArcoreNotInstalledException) {
            plugin.sendError("arcore_missing", "خدمة Google Play للـ AR مش منزّلة")
            return
        } catch (e: UnavailableDeviceNotCompatibleException) {
            plugin.sendError("unsupported", "الجهاز ما بيدعم الـ AR")
            return
        } catch (e: Exception) {
            plugin.sendError("session", e.toString())
            return
        }
        session = s

        // بناء قاعدة صور المرجع بياخذ وقت، فبنعمله برا الخيط الرئيسي
        Thread {
            val db = AugmentedImageDatabase(s)
            var count = 0
            for (wall in plugin.walls) {
                for ((i, ref) in wall.images.withIndex()) {
                    val bmp = plugin.loadAssetBitmap(ref.asset, 1280) ?: continue
                    val name = "${wall.id}#$i"
                    try {
                        if (ref.widthMeters > 0f) db.addImage(name, bmp, ref.widthMeters) else db.addImage(name, bmp)
                        imageToWall[name] = wall.id
                        count++
                    } catch (e: ImageInsufficientQualityException) {
                        plugin.sendWarning("صورة المرجع ${ref.asset} ما فيها تفاصيل كفاية للتعرّف عليها")
                    } catch (e: Exception) {
                        plugin.sendWarning("ما قدرت أضيف ${ref.asset}: ${e.message}")
                    }
                }
            }
            val config = Config(s).apply {
                augmentedImageDatabase = db
                focusMode = Config.FocusMode.AUTO
                updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
                planeFindingMode = Config.PlaneFindingMode.DISABLED
                lightEstimationMode = Config.LightEstimationMode.DISABLED
                depthMode = Config.DepthMode.DISABLED
            }
            activity.runOnUiThread {
                if (destroyed) return@runOnUiThread
                try {
                    pickBestCameraConfig(s)
                    s.configure(config)
                    configured = true
                    plugin.sendEvent(mapOf("type" to "ready", "images" to count))
                    resumeSession()
                } catch (e: Exception) {
                    plugin.sendError("configure", e.toString())
                }
            }
        }.start()
    }

    /** أعلى دقة للكاميرا عشان تسجيل الشاشة يطلع واضح. */
    private fun pickBestCameraConfig(s: Session) {
        try {
            val filter = CameraConfigFilter(s).setFacingDirection(CameraConfig.FacingDirection.BACK)
            val best = s.getSupportedCameraConfigs(filter).maxByOrNull { it.textureSize.width * it.textureSize.height }
            if (best != null) s.cameraConfig = best
        } catch (_: Exception) {
        }
    }

    fun resumeSession() {
        val s = session ?: return
        if (!configured || running || destroyed || !plugin.hostResumed) return
        try {
            s.resume()
            running = true
            displayChanged = true
            glView.onResume()
        } catch (e: CameraNotAvailableException) {
            plugin.sendError("camera_unavailable", "الكاميرا مش متاحة، سكّر أي تطبيق تاني بيستخدمها")
        } catch (e: Exception) {
            plugin.sendError("session_resume", e.toString())
        }
    }

    fun pauseSession() {
        glView.onPause() // بيستنى لحد ما خيط الرسم يوقف
        if (running) {
            try {
                session?.pause()
            } catch (_: Exception) {
            }
            running = false
        }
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
    }

    // ---------------------------------------------------------------- GL

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        textures.clear()
        cameraTextureSet = false
        try {
            background.create()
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
        displayChanged = true
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)
        val s = session ?: return
        if (!running || destroyed) return
        if (!cameraTextureSet) {
            s.setCameraTextureName(background.textureId)
            cameraTextureSet = true
        }
        if (displayChanged) {
            s.setDisplayGeometry(rotation, viewW, viewH)
            displayChanged = false
        }
        val frame = try {
            s.update()
        } catch (e: Throwable) {
            return
        }
        background.draw(frame)

        // مين من الحيطان شايفينه هلق
        val cameraTracking = frame.camera.trackingState == TrackingState.TRACKING
        fullImages.clear()
        lastKnownImages.clear()
        for (img in s.getAllTrackables(AugmentedImage::class.java)) {
            val wallId = imageToWall[img.name] ?: continue
            if (img.trackingState != TrackingState.TRACKING) continue
            if (cameraTracking && img.trackingMethod == AugmentedImage.TrackingMethod.FULL_TRACKING) {
                if (!fullImages.containsKey(wallId)) fullImages[wallId] = img
            } else if (!lastKnownImages.containsKey(wallId)) {
                lastKnownImages[wallId] = img
            }
        }
        for (wall in plugin.walls) {
            val now = fullImages.containsKey(wall.id)
            if ((tracked[wall.id] ?: false) != now) {
                tracked[wall.id] = now
                plugin.sendEvent(mapOf("type" to "tracking", "wall" to wall.id, "tracked" to now))
            }
        }

        val nowMs = SystemClock.uptimeMillis()
        val wallId = plugin.face.wallId
        val wall = plugin.walls.firstOrNull { it.id == wallId }
        val img = if (wallId == null) null else fullImages[wallId] ?: lastKnownImages[wallId]
        val shape = wall?.let { shapeOf(it) }
        if (img == null || wallId != steadyWall) {
            steadyPose = null
            steadyWall = wallId
            animator.resetRelief()
        }
        if (img != null) steady(img, nowMs, frame)
        animator.update(nowMs, plugin.face, if (img != null) shape else null)
        if (wall == null || img == null) return
        if (animator.vis <= 0.001f && animator.rise <= 0f) return
        drawFace(frame, wall)
    }

    private fun steady(img: AugmentedImage, nowMs: Long, frame: com.google.ar.core.Frame) {
        val pose = img.centerPose
        val old = steadyPose
        val dt = ((nowMs - steadyAt) / 1000f).coerceIn(0f, 0.1f)
        steadyAt = nowMs
        val far = old == null || run {
            val d = old.inverse().compose(pose)
            val move = d.tx() * d.tx() + d.ty() * d.ty() + d.tz() * d.tz()
            // إذا تغيّر كتير مرة وحدة (ARCore صحّح حاله)، بننقل فوراً
            move > (0.12f * img.extentX) * (0.12f * img.extentX) || kotlin.math.abs(d.qw()) < 0.996f
        }
        if (far || old == null) {
            steadyPose = pose
            steadyX = img.extentX
            steadyZ = img.extentZ
        } else {
            val t = min(1f, dt * 6f)
            steadyPose = Pose.makeInterpolated(old, pose, t)
            steadyX += (img.extentX - steadyX) * t
            steadyZ += (img.extentZ - steadyZ) * t
        }
        // مكان الكاميرا بالنسبة للحيط: x يمين، y لبرا، z لتحت
        val eye = steadyPose!!.inverse().compose(frame.camera.pose)
        val out = maxOf(eye.ty(), 0.05f)
        animator.look(eye.tx(), out, eye.tz())
    }

    /** شكل الحيط الـ 3D إذا الموبايل بيقدر يرسمه، وإلا null (بترجع الرسمة المستوية). */
    private fun shapeOf(wall: WallSpec): Relief? =
        wall.relief?.takeIf { reliefReady && relief.has(it.asset) }

    private fun partsFor(wall: WallSpec): List<FacePart> = orderedParts.getOrPut(wall.id) {
        val order = mapOf("restore" to 0, "mouth" to 1, "eye" to 2, "hand" to 3)
        wall.parts.filter { !it.isWarp }.sortedBy { order[it.kind] ?: 4 }
    }

    private fun drawFace(frame: com.google.ar.core.Frame, wall: WallSpec) {
        frame.camera.getProjectionMatrix(proj, 0, 0.05f, 300f)
        frame.camera.getViewMatrix(viewM, 0)
        steadyPose?.toMatrix(anchor, 0) ?: return
        val ex = steadyX
        val ez = steadyZ
        val a = animator

        // أول إشي: الرسمة نفسها بتتحرك (من صورة الكاميرا الحية)
        val warpAlpha = (a.vis * a.face).coerceIn(0f, 1f)
        val shape = shapeOf(wall)
        val moving = if (shape != null) a.rise > 0f else reliefReady && warpAlpha > 0.003f && wall.parts.any { it.isWarp }
        if (moving) {
            Matrix.multiplyMM(tmp, 0, viewM, 0, anchor, 0)
            Matrix.multiplyMM(mvp, 0, proj, 0, tmp, 0)
            mapping.update(frame)
            relief.draw(shape, wall.parts, background.textureId, mapping.ndcToUv, mvp, ex, ez, a)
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
            Matrix.multiplyMM(tmp, 0, anchor, 0, model, 0)
            Matrix.multiplyMM(tmp2, 0, viewM, 0, tmp, 0)
            Matrix.multiplyMM(mvp, 0, proj, 0, tmp2, 0)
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
