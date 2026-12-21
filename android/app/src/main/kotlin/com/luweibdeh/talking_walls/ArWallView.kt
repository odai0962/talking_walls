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

    /** رمشة + تضييق العيون وهو بيفكّر. */
    val eyeClose: Float get() = maxOf(blink, 0.22f * think)

    private fun approach(v: Float, target: Float, step: Float): Float =
        if (v < target) min(target, v + step) else maxOf(target, v - step)

    fun update(nowMs: Long, s: FaceState) {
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
        }
        val tx = gazeTargetX * (1f - think) + (-0.5f) * think
        val ty = gazeTargetY * (1f - think) + (-0.9f) * think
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
    private var warpReady = false

    private val background = BackgroundRenderer()
    private val quads = QuadRenderer()
    private val warp = WarpRenderer()
    private val textures = HashMap<String, Int>()
    private val imageToWall = ConcurrentHashMap<String, String>()
    private val tracked = HashMap<String, Boolean>()
    private val fullImages = HashMap<String, AugmentedImage>()
    private val lastKnownImages = HashMap<String, AugmentedImage>()
    private val orderedParts = HashMap<String, List<FacePart>>()
    private val animator = FaceAnimator()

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
        try {
            warp.create()
            warpReady = true
        } catch (e: Exception) {
            // إذا الموبايل ما قدر يشغّل التحريك، بنكمّل بدونه (والصوت شغّال)
            warpReady = false
            plugin.sendWarning("تحريك الرسمة مش شغّال على هاد الموبايل: ${e.message}")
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

        animator.update(SystemClock.uptimeMillis(), plugin.face)
        val wallId = plugin.face.wallId ?: return
        if (animator.vis <= 0.001f) return
        val img = fullImages[wallId] ?: lastKnownImages[wallId] ?: return
        val wall = plugin.walls.firstOrNull { it.id == wallId } ?: return
        drawFace(frame, img, wall)
    }

    private fun partsFor(wall: WallSpec): List<FacePart> = orderedParts.getOrPut(wall.id) {
        val order = mapOf("restore" to 0, "mouth" to 1, "eye" to 2, "hand" to 3)
        wall.parts.filter { !it.isWarp }.sortedBy { order[it.kind] ?: 4 }
    }

    private fun drawFace(frame: com.google.ar.core.Frame, img: AugmentedImage, wall: WallSpec) {
        frame.camera.getProjectionMatrix(proj, 0, 0.05f, 300f)
        frame.camera.getViewMatrix(viewM, 0)
        img.centerPose.toMatrix(anchor, 0)
        val ex = img.extentX
        val ez = img.extentZ
        val a = animator

        // أول إشي: الرسمة نفسها بتتحرك (من صورة الكاميرا الحية)
        val warpAlpha = (a.vis * a.face).coerceIn(0f, 1f)
        if (warpReady && warpAlpha > 0.003f && wall.parts.any { it.isWarp }) {
            Matrix.multiplyMM(tmp, 0, viewM, 0, anchor, 0)
            Matrix.multiplyMM(mvp, 0, proj, 0, tmp, 0)
            warp.updateCameraMapping(frame)
            warp.begin(background.textureId, mvp, ex, ez)
            for (part in wall.parts) {
                if (!part.isWarp) continue
                if (part.kind == "eye") {
                    warp.draw(0, part.x, part.y, part.w, part.h, a.eyeClose, a.gazeX, a.gazeY, warpAlpha)
                } else if (part.kind == "mouth") {
                    warp.draw(1, part.x, part.y, part.w, part.h, a.mouth, 0f, 0f, warpAlpha)
                }
            }
            warp.end()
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
