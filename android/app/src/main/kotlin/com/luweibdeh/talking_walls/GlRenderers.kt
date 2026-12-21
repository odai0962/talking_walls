package com.luweibdeh.talking_walls

import android.graphics.Bitmap
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.GLES30
import android.opengl.GLUtils
import com.google.ar.core.Coordinates2d
import com.google.ar.core.Frame
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

internal object Gl {
    fun floats(vararg v: Float): FloatBuffer =
        ByteBuffer.allocateDirect(v.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().apply {
            put(v)
            position(0)
        }

    private fun compile(type: Int, src: String): Int {
        val shader = GLES20.glCreateShader(type)
        GLES20.glShaderSource(shader, src)
        GLES20.glCompileShader(shader)
        val ok = IntArray(1)
        GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, ok, 0)
        if (ok[0] == 0) {
            val log = GLES20.glGetShaderInfoLog(shader)
            GLES20.glDeleteShader(shader)
            throw RuntimeException("Shader compile failed: $log")
        }
        return shader
    }

    fun program(vs: String, fs: String): Int {
        val p = GLES20.glCreateProgram()
        GLES20.glAttachShader(p, compile(GLES20.GL_VERTEX_SHADER, vs))
        GLES20.glAttachShader(p, compile(GLES20.GL_FRAGMENT_SHADER, fs))
        GLES20.glLinkProgram(p)
        val ok = IntArray(1)
        GLES20.glGetProgramiv(p, GLES20.GL_LINK_STATUS, ok, 0)
        if (ok[0] == 0) throw RuntimeException("Program link failed: ${GLES20.glGetProgramInfoLog(p)}")
        return p
    }

    /** بيرفع صورة كـ texture مع mipmaps (الصورة بتضل ناعمة لما تصغر على البعد). */
    fun texture(bitmap: Bitmap): Int {
        val ids = IntArray(1)
        GLES20.glGenTextures(1, ids, 0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, ids[0])
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR_MIPMAP_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, bitmap, 0)
        GLES30.glGenerateMipmap(GLES20.GL_TEXTURE_2D)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 0)
        return ids[0]
    }
}

/** بيرسم صورة الكاميرا كخلفية (نفس طريقة أمثلة ARCore الرسمية). */
internal class BackgroundRenderer {
    var textureId = -1
        private set
    private var program = 0
    private var aPos = 0
    private var aUv = 0
    private val ndcQuad = Gl.floats(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)
    private val uvQuad = Gl.floats(0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f)

    fun create() {
        val ids = IntArray(1)
        GLES20.glGenTextures(1, ids, 0)
        textureId = ids[0]
        val target = GLES11Ext.GL_TEXTURE_EXTERNAL_OES
        GLES20.glBindTexture(target, textureId)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        program = Gl.program(
            """
            attribute vec4 a_Position;
            attribute vec2 a_TexCoord;
            varying vec2 v_TexCoord;
            void main() {
              gl_Position = a_Position;
              v_TexCoord = a_TexCoord;
            }
            """.trimIndent(),
            """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying vec2 v_TexCoord;
            uniform samplerExternalOES sTexture;
            void main() {
              gl_FragColor = texture2D(sTexture, v_TexCoord);
            }
            """.trimIndent(),
        )
        aPos = GLES20.glGetAttribLocation(program, "a_Position")
        aUv = GLES20.glGetAttribLocation(program, "a_TexCoord")
    }

    fun draw(frame: Frame) {
        if (frame.hasDisplayGeometryChanged()) {
            ndcQuad.position(0)
            uvQuad.position(0)
            frame.transformCoordinates2d(
                Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES, ndcQuad,
                Coordinates2d.TEXTURE_NORMALIZED, uvQuad,
            )
            ndcQuad.position(0)
            uvQuad.position(0)
        }
        if (frame.timestamp == 0L) return

        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDepthMask(false)
        GLES20.glDisable(GLES20.GL_BLEND)
        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
        GLES20.glVertexAttribPointer(aPos, 2, GLES20.GL_FLOAT, false, 0, ndcQuad)
        GLES20.glVertexAttribPointer(aUv, 2, GLES20.GL_FLOAT, false, 0, uvQuad)
        GLES20.glEnableVertexAttribArray(aPos)
        GLES20.glEnableVertexAttribArray(aUv)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(aPos)
        GLES20.glDisableVertexAttribArray(aUv)
        GLES20.glDepthMask(true)
    }
}

/**
 * بيرسم مربع عليه صورة (عين، تم، إيد) نايم على سطح الرسمة.
 * المربع بمستوى XZ (Y هو العمودي على الحيط)، وهاد نفس اتجاه صورة ARCore:
 * X لليمين وZ لتحت الصورة.
 */
internal class QuadRenderer {
    private var program = 0
    private var aPos = 0
    private var aUv = 0
    private var uMvp = 0
    private var uAlpha = 0
    private var uFlip = 0
    private var uTex = 0
    private val positions = Gl.floats(
        -0.5f, 0f, -0.5f,
        -0.5f, 0f, 0.5f,
        0.5f, 0f, -0.5f,
        0.5f, 0f, 0.5f,
    )
    private val uvs = Gl.floats(
        0f, 0f,
        0f, 1f,
        1f, 0f,
        1f, 1f,
    )

    fun create() {
        program = Gl.program(
            """
            uniform mat4 u_Mvp;
            uniform float u_Flip;
            attribute vec4 a_Position;
            attribute vec2 a_TexCoord;
            varying vec2 v_Uv;
            void main() {
              gl_Position = u_Mvp * a_Position;
              v_Uv = vec2(mix(a_TexCoord.x, 1.0 - a_TexCoord.x, u_Flip), a_TexCoord.y);
            }
            """.trimIndent(),
            """
            precision mediump float;
            uniform sampler2D u_Tex;
            uniform float u_Alpha;
            varying vec2 v_Uv;
            void main() {
              gl_FragColor = texture2D(u_Tex, v_Uv) * u_Alpha;
            }
            """.trimIndent(),
        )
        aPos = GLES20.glGetAttribLocation(program, "a_Position")
        aUv = GLES20.glGetAttribLocation(program, "a_TexCoord")
        uMvp = GLES20.glGetUniformLocation(program, "u_Mvp")
        uAlpha = GLES20.glGetUniformLocation(program, "u_Alpha")
        uFlip = GLES20.glGetUniformLocation(program, "u_Flip")
        uTex = GLES20.glGetUniformLocation(program, "u_Tex")
    }

    fun begin() {
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glEnable(GLES20.GL_BLEND)
        // صور أندرويد alpha فيها مضروبة مسبقاً (premultiplied)
        GLES20.glBlendFunc(GLES20.GL_ONE, GLES20.GL_ONE_MINUS_SRC_ALPHA)
        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glUniform1i(uTex, 0)
        GLES20.glVertexAttribPointer(aPos, 3, GLES20.GL_FLOAT, false, 0, positions)
        GLES20.glVertexAttribPointer(aUv, 2, GLES20.GL_FLOAT, false, 0, uvs)
        GLES20.glEnableVertexAttribArray(aPos)
        GLES20.glEnableVertexAttribArray(aUv)
    }

    fun draw(texture: Int, mvp: FloatArray, alpha: Float, flipX: Boolean) {
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
        GLES20.glUniformMatrix4fv(uMvp, 1, false, mvp, 0)
        GLES20.glUniform1f(uAlpha, alpha)
        GLES20.glUniform1f(uFlip, if (flipX) 1f else 0f)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
    }

    fun end() {
        GLES20.glDisableVertexAttribArray(aPos)
        GLES20.glDisableVertexAttribArray(aUv)
        GLES20.glDisable(GLES20.GL_BLEND)
    }
}

/**
 * بيحرّك الرسمة نفسها: بيرسم مستطيل فوق العين أو التم، وكل بكسل فيه بياخذ
 * لونه من صورة الكاميرا الحية بس من مكان مزاح شوي. هيك الجفن الحقيقي
 * بينزل على العين، والشفة التحتانية بتنزل وبيبيّن التم من جوّا.
 *
 * على أطراف المستطيل الإزاحة صفر، فما في أي حدود ظاهرة، والألوان والضو
 * نفس الكاميرا بالضبط.
 *
 * نفس المعادلات بـ tools/warp_preview.py (للتجربة على صورة) وبنسخة آيفون.
 */
internal class WarpRenderer {
    private var program = 0
    private var aCorner = 0
    private var uMvpV = 0
    private var uExtentV = 0
    private var uRegion = 0
    private var uMvpF = 0
    private var uExtentF = 0
    private var uNdcToUv = 0
    private var uKind = 0
    private var uBox = 0
    private var uAnim = 0
    private var uAlpha = 0
    private var uCam = 0
    private val corners = Gl.floats(0f, 0f, 0f, 1f, 1f, 0f, 1f, 1f)

    // تحويل من إحداثيات الشاشة (NDC) لإحداثيات صورة الكاميرا، بيتحدّث كل فريم
    private val ndcPts = Gl.floats(0f, 0f, 1f, 0f, 0f, 1f)
    private val uvPts = Gl.floats(0f, 0f, 0f, 0f, 0f, 0f)
    private val ndcToUv = FloatArray(9)

    fun create() {
        program = Gl.program(
            """
            uniform mat4 u_MvpV;
            uniform vec2 u_ExtentV;
            uniform vec4 u_Region;
            attribute vec2 a_Corner;
            varying vec2 v_Ref;
            void main() {
              vec2 r = mix(u_Region.xy, u_Region.zw, a_Corner);
              v_Ref = r;
              gl_Position = u_MvpV * vec4((r.x - 0.5) * u_ExtentV.x, 0.0, (r.y - 0.5) * u_ExtentV.y, 1.0);
            }
            """.trimIndent(),
            """
            #extension GL_OES_EGL_image_external : require
            #ifdef GL_FRAGMENT_PRECISION_HIGH
            precision highp float;
            #else
            precision mediump float;
            #endif
            uniform samplerExternalOES u_Cam;
            uniform mat4 u_MvpF;
            uniform vec2 u_ExtentF;
            uniform mat3 u_NdcToUv;
            uniform float u_Kind;
            uniform vec4 u_Box;
            uniform vec4 u_Anim;
            uniform float u_Alpha;
            varying vec2 v_Ref;

            void main() {
              float u = v_Ref.x;
              float v = v_Ref.y;
              float cx = u_Box.x;
              float cy = u_Box.y;
              float su = u;
              float sv = v;
              float shade = 1.0;
              if (u_Kind < 0.5) {
                // eye: upper lid comes down (u_Anim.x), gaze shifts the inside (u_Anim.yz)
                float a = u_Box.z * 0.5;
                float c = u_Box.w * 0.5;
                float dx = (u - cx) / a;
                float k = sqrt(clamp(1.0 - dx * dx, 0.0, 1.0));
                float T = cy - 2.6 * c;
                float L = cy - c;
                float B = cy + c;
                float Lo = L + 1.9 * c * u_Anim.x * k;
                if (v >= T && v < Lo) {
                  sv = T + (v - T) * (L - T) / max(Lo - T, 1e-6);
                } else if (v >= Lo && v <= B) {
                  sv = L + (v - Lo) * (B - L) / max(B - Lo, 1e-6);
                }
                float dy = (v - cy) / c;
                float f = clamp(1.0 - sqrt(dx * dx + dy * dy), 0.0, 1.0);
                f = f * f * (3.0 - 2.0 * f);
                su = u - u_Anim.y * 0.22 * a * f;
                sv = sv - u_Anim.z * 0.15 * c * f;
              } else {
                // mouth: lower lip drops, upper lip lifts a little (u_Anim.x)
                float a = u_Box.z * 0.5;
                float h = u_Box.w;
                float U = 1.2 * h;
                float D = 3.0 * h;
                float dx = (u - cx) / (1.15 * a);
                float k = abs(dx) < 1.0 ? 0.5 * (1.0 + cos(3.14159265 * dx)) : 0.0;
                float d = u_Anim.x * h * k;
                float e = 0.25 * d;
                if (v >= cy - U && v < cy - e) {
                  sv = (cy - U) + (v - (cy - U)) * U / max(U - e, 1e-6);
                } else if (v >= cy - e && v < cy + d) {
                  // inside the mouth: the dark line between the lips, darker in the middle
                  su = cx + (u - cx) * 0.15;
                  sv = cy;
                  float g = clamp((v - (cy - e)) / max(d + e, 1e-6), 0.0, 1.0);
                  shade = 0.42 - 0.22 * sin(3.14159265 * g);
                } else if (v >= cy + d && v <= cy + D) {
                  sv = cy + (v - cy - d) * D / max(D - d, 1e-6);
                }
              }
              vec4 clip = u_MvpF * vec4((su - 0.5) * u_ExtentF.x, 0.0, (sv - 0.5) * u_ExtentF.y, 1.0);
              vec2 ndc = clip.xy / clip.w;
              vec2 uv = (u_NdcToUv * vec3(ndc, 1.0)).xy;
              gl_FragColor = vec4(texture2D(u_Cam, uv).rgb * shade, 1.0) * u_Alpha;
            }
            """.trimIndent(),
        )
        aCorner = GLES20.glGetAttribLocation(program, "a_Corner")
        uMvpV = GLES20.glGetUniformLocation(program, "u_MvpV")
        uExtentV = GLES20.glGetUniformLocation(program, "u_ExtentV")
        uRegion = GLES20.glGetUniformLocation(program, "u_Region")
        uMvpF = GLES20.glGetUniformLocation(program, "u_MvpF")
        uExtentF = GLES20.glGetUniformLocation(program, "u_ExtentF")
        uNdcToUv = GLES20.glGetUniformLocation(program, "u_NdcToUv")
        uKind = GLES20.glGetUniformLocation(program, "u_Kind")
        uBox = GLES20.glGetUniformLocation(program, "u_Box")
        uAnim = GLES20.glGetUniformLocation(program, "u_Anim")
        uAlpha = GLES20.glGetUniformLocation(program, "u_Alpha")
        uCam = GLES20.glGetUniformLocation(program, "u_Cam")
    }

    /** لازم ينعمل كل فريم قبل draw: الشاشة ممكن تلف أو تتغير. */
    fun updateCameraMapping(frame: Frame) {
        ndcPts.position(0)
        uvPts.position(0)
        frame.transformCoordinates2d(
            Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES, ndcPts,
            Coordinates2d.TEXTURE_NORMALIZED, uvPts,
        )
        val u0 = uvPts.get(0)
        val v0 = uvPts.get(1)
        // الأعمدة (column-major): uv = A * ndc + b
        ndcToUv[0] = uvPts.get(2) - u0
        ndcToUv[1] = uvPts.get(3) - v0
        ndcToUv[2] = 0f
        ndcToUv[3] = uvPts.get(4) - u0
        ndcToUv[4] = uvPts.get(5) - v0
        ndcToUv[5] = 0f
        ndcToUv[6] = u0
        ndcToUv[7] = v0
        ndcToUv[8] = 1f
    }

    fun begin(cameraTexture: Int, mvp: FloatArray, extentX: Float, extentZ: Float) {
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glEnable(GLES20.GL_BLEND)
        GLES20.glBlendFunc(GLES20.GL_ONE, GLES20.GL_ONE_MINUS_SRC_ALPHA)
        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, cameraTexture)
        GLES20.glUniform1i(uCam, 0)
        GLES20.glUniformMatrix4fv(uMvpV, 1, false, mvp, 0)
        GLES20.glUniformMatrix4fv(uMvpF, 1, false, mvp, 0)
        GLES20.glUniform2f(uExtentV, extentX, extentZ)
        GLES20.glUniform2f(uExtentF, extentX, extentZ)
        GLES20.glUniformMatrix3fv(uNdcToUv, 1, false, ndcToUv, 0)
        corners.position(0)
        GLES20.glVertexAttribPointer(aCorner, 2, GLES20.GL_FLOAT, false, 0, corners)
        GLES20.glEnableVertexAttribArray(aCorner)
    }

    /**
     * kind: 0 عين، 1 تم. x,y,w,h من ملف الحيطان (نسبة من صورة المرجع).
     * عين: anim = (رمشة 0..1، النظرة يمين/يسار، النظرة فوق/تحت). تم: anim.x = فتحته.
     */
    fun draw(kind: Int, x: Float, y: Float, w: Float, h: Float, a0: Float, a1: Float, a2: Float, alpha: Float) {
        // المنطقة اللي بتتحرك (أكبر من العين أو التم عشان الحركة تذوب بالأطراف)
        if (kind == 0) {
            val a = w * 0.5f
            val c = h * 0.5f
            GLES20.glUniform4f(uRegion, x - 1.5f * a, y - 2.6f * c, x + 1.5f * a, y + 1.6f * c)
        } else {
            val a = w * 0.5f
            GLES20.glUniform4f(uRegion, x - 1.35f * a, y - 1.2f * h, x + 1.35f * a, y + 3.0f * h)
        }
        GLES20.glUniform1f(uKind, kind.toFloat())
        GLES20.glUniform4f(uBox, x, y, w, h)
        GLES20.glUniform4f(uAnim, a0, a1, a2, 0f)
        GLES20.glUniform1f(uAlpha, alpha)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
    }

    fun end() {
        GLES20.glDisableVertexAttribArray(aCorner)
        GLES20.glDisable(GLES20.GL_BLEND)
    }
}
