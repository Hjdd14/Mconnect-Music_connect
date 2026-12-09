package com.mconnect.mconnect

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.graphics.Rect
import android.view.animation.AccelerateDecelerateInterpolator
import android.view.animation.DecelerateInterpolator
import android.view.animation.Interpolator
import android.view.animation.LinearInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.TextView
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.random.Random

/**
 * 悬浮歌词的行切换动画（Android 侧）。
 *
 * 与 Windows 版同一个协议表（docs/desktop-lyrics-protocol.md 第 3 节）：
 * 19 个 transition id 只在 *_frame_ 里分支，其余全部走"算出一帧 -> 应用到视图"，
 * 这样两边加 id 时不会各写一套时间线。
 *
 * 与 Windows 渲染器的一处有意差别：桌面端能同时画"旧行 + 新行"（scene.previous_text），
 * Android 只有一套 TextView，换行时旧文本已经被替换掉了。所以这里只驱动**新行**的
 * 入场（alpha/位移/缩放/擦除），旧行的淡出用"新行淡入"替代（见 frameFor 注释）。
 * 视觉上仍是"渐变出现"，不会瞬间跳字——这正是本类要修的东西。
 */
internal class FloatingLyricsLineAnimator {

    /** 一帧的形态，数值语义与 lyrics_animation.cpp 的 LineTransitionFrame 一致。 */
    private data class Frame(
        val alpha: Float = 1f,
        /** 横向位移，单位是文字宽度的倍数。 */
        val dx: Float = 0f,
        /** 纵向位移，单位是行高的倍数。 */
        val dy: Float = 0f,
        val scaleX: Float = 1f,
        val scaleY: Float = 1f,
        /** 擦除进度 0..1，1 表示不裁切。 */
        val clip: Float = 1f,
        val clipFromLeft: Boolean = true,
    )

    private var animator: ValueAnimator? = null
    private var animated: List<TextView> = emptyList()

    val isAnimating: Boolean
        get() = animator?.isRunning == true

    /**
     * 播一次换行动画。
     *
     * 返回 false 表示"这一帧不播动画"，调用方不需要额外处理：文本已经 setText 完了。
     * 所有被改过的属性都会在结束/取消时复位，否则下一行会继承上一行的形变。
     */
    fun play(
        targets: List<TextView>,
        transitionId: String,
        durationMs: Int,
        easingId: String,
        reduceMotion: Boolean,
        widthPx: Int,
        heightPx: Int,
    ): Boolean {
        cancel()
        if (targets.isEmpty()) return false
        val transition = resolve(transitionId)
        if (reduceMotion || durationMs <= 0 || transition == NONE) {
            reset(targets)
            return false
        }

        animated = targets
        val width = widthPx.coerceAtLeast(1)
        val height = heightPx.coerceAtLeast(1)
        val running = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = durationMs.toLong()
            interpolator = interpolatorFor(easingId)
            addUpdateListener { animation ->
                val progress = (animation.animatedValue as Float).coerceIn(0f, 1f)
                applyFrame(frameFor(transition, progress), targets, width, height)
            }
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    // 即使是被 cancel 结束，也要复位：半截的 alpha/位移留在
                    // 下一行上，用户会看到"文字莫名偏了一截"。
                    reset(targets)
                    if (this@FloatingLyricsLineAnimator.animator === animation) {
                        this@FloatingLyricsLineAnimator.animator = null
                        animated = emptyList()
                    }
                }
            })
        }
        // 先落一帧 t=0，否则 setText 之后到第一次 onUpdate 之间会闪一帧完整文字。
        applyFrame(frameFor(transition, 0f), targets, width, height)
        animator = running
        running.start()
        return true
    }

    /** 取消并在取消后复位（窗口隐藏 / 关闭 / 重建时调用）。 */
    fun cancel() {
        val running = animator
        animator = null
        val views = animated
        animated = emptyList()
        // cancel() 会同步回调 onAnimationEnd（Android 的实现），那里也会复位；
        // 这里再复位一次是幂等的，可以覆盖 "cancel 前 listener 已摘掉" 的边缘情况。
        running?.cancel()
        reset(views)
    }

    private fun reset(targets: List<TextView>) {
        for (view in targets) {
            view.alpha = 1f
            view.translationX = 0f
            view.translationY = 0f
            view.scaleX = 1f
            view.scaleY = 1f
            view.rotationY = 0f
            view.clipBounds = null
        }
    }

    private fun applyFrame(
        frame: Frame,
        targets: List<TextView>,
        width: Int,
        height: Int,
    ) {
        for (view in targets) {
            view.alpha = frame.alpha
            view.translationX = frame.dx * width
            view.translationY = frame.dy * height
            view.scaleX = frame.scaleX
            view.scaleY = frame.scaleY
            if (frame.clip >= 1f) {
                view.clipBounds = null
                continue
            }
            val viewWidth = if (view.width > 0) view.width else width
            val viewHeight = if (view.height > 0) view.height else height
            val revealed = (viewWidth * frame.clip.coerceIn(0f, 1f)).roundToInt()
            // 上下各放一个行高：TextView 的阴影画在字外，裁到字框会把阴影切掉。
            view.clipBounds = if (frame.clipFromLeft) {
                Rect(0, -viewHeight, revealed, viewHeight * 2)
            } else {
                Rect(viewWidth - revealed, -viewHeight, viewWidth, viewHeight * 2)
            }
        }
    }

    /**
     * id -> 一帧形态。与 windows/runner/lyrics/lyrics_animation.cpp 的
     * ComputeLineTransition 逐行对应（那边同时算旧行，这里只算新行）。
     */
    private fun frameFor(transition: String, progress: Float): Frame {
        val t = progress.coerceIn(0f, 1f)
        val remaining = 1f - t
        return when (transition) {
            FADE -> Frame(alpha = t)
            // 旧行先退场（前 35%）再让新行进场：桌面端用两段拿这个节奏，
            // 这里单 TextView 只能在"进场"这一段延迟到 35% 之后再开始。
            FADE_THROUGH -> Frame(alpha = smoothStep(0.35f, 1f, t))
            SLIDE_LEFT -> Frame(alpha = min(1f, t * 3f), dx = remaining)
            SLIDE_RIGHT -> Frame(alpha = min(1f, t * 3f), dx = -remaining)
            SLIDE_UP -> Frame(alpha = min(1f, t * 3f), dy = remaining)
            SLIDE_DOWN -> Frame(alpha = min(1f, t * 3f), dy = -remaining)
            PUSH_LEFT -> Frame(dx = remaining)
            PUSH_RIGHT -> Frame(dx = -remaining)
            SCALE_IN -> Frame(
                alpha = t,
                scaleX = 0.86f + 0.14f * t,
                scaleY = 0.86f + 0.14f * t,
            )
            SCALE_OUT -> Frame(
                alpha = min(1f, t * 1.4f),
                scaleX = 1.14f - 0.14f * t,
                scaleY = 1.14f - 0.14f * t,
            )
            WIPE_LEFT -> Frame(clip = t, clipFromLeft = true)
            WIPE_RIGHT -> Frame(clip = t, clipFromLeft = false)
            FLIP_X -> Frame(alpha = t, scaleX = max(0.04f, abs(2f * t - 1f)))
            FLIP_Y -> Frame(alpha = t, scaleY = max(0.04f, abs(2f * t - 1f)))
            DROP_BOUNCE -> Frame(
                alpha = min(1f, t * 4f),
                dy = -0.35f * remaining * remaining,
            )
            SPRING_UP -> Frame(
                alpha = min(1f, t * 4f),
                dy = 0.30f * remaining * remaining,
                scaleX = 0.94f + 0.06f * t,
                scaleY = 0.94f + 0.06f * t,
            )
            // 桌面端在这里叠一层发光；Android 没有对应的低开销实现（图层化
            // shadow 会把整行变成软件绘制），用"淡入 + 轻微回缩"替代。
            GLOW_SOFT -> Frame(
                alpha = t,
                scaleX = 1f + 0.03f * remaining,
                scaleY = 1f + 0.03f * remaining,
            )
            else -> Frame(alpha = 1f)
        }
    }

    private fun smoothStep(edge0: Float, edge1: Float, value: Float): Float {
        if (edge1 <= edge0) return if (value >= edge1) 1f else 0f
        val t = ((value - edge0) / (edge1 - edge0)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }

    private fun interpolatorFor(easingId: String): Interpolator {
        return when (easingId) {
            EASING_LINEAR -> LinearInterpolator()
            EASING_EASE_IN_OUT -> AccelerateDecelerateInterpolator()
            EASING_OVERSHOOT -> OvershootInterpolator(1.2f)
            // easeOut 是协议默认，也是 Dart 侧默认。
            else -> DecelerateInterpolator()
        }
    }

    /** 未知 id 回落到 fade，与原生 ParseLineTransition 的行为一致。 */
    private fun resolve(transitionId: String): String {
        if (transitionId == RANDOM) {
            return CONCRETE_TRANSITIONS[Random.nextInt(CONCRETE_TRANSITIONS.size)]
        }
        return if (TRANSITIONS.contains(transitionId)) transitionId else FADE
    }

    private companion object {
        const val NONE = "none"
        const val FADE = "fade"
        const val FADE_THROUGH = "fadeThrough"
        const val SLIDE_LEFT = "slideLeft"
        const val SLIDE_RIGHT = "slideRight"
        const val SLIDE_UP = "slideUp"
        const val SLIDE_DOWN = "slideDown"
        const val PUSH_LEFT = "pushLeft"
        const val PUSH_RIGHT = "pushRight"
        const val SCALE_IN = "scaleIn"
        const val SCALE_OUT = "scaleOut"
        const val WIPE_LEFT = "wipeLeft"
        const val WIPE_RIGHT = "wipeRight"
        const val FLIP_X = "flipX"
        const val FLIP_Y = "flipY"
        const val DROP_BOUNCE = "dropBounce"
        const val SPRING_UP = "springUp"
        const val GLOW_SOFT = "glowSoft"
        const val RANDOM = "random"

        const val EASING_LINEAR = "linear"
        const val EASING_EASE_IN_OUT = "easeInOut"
        const val EASING_OVERSHOOT = "overshoot"

        val TRANSITIONS = setOf(
            NONE,
            FADE,
            FADE_THROUGH,
            SLIDE_LEFT,
            SLIDE_RIGHT,
            SLIDE_UP,
            SLIDE_DOWN,
            PUSH_LEFT,
            PUSH_RIGHT,
            SCALE_IN,
            SCALE_OUT,
            WIPE_LEFT,
            WIPE_RIGHT,
            FLIP_X,
            FLIP_Y,
            DROP_BOUNCE,
            SPRING_UP,
            GLOW_SOFT,
            RANDOM,
        )

        /** random 的抽取池：具体效果，不含 none / random。 */
        val CONCRETE_TRANSITIONS = listOf(
            FADE,
            FADE_THROUGH,
            SLIDE_LEFT,
            SLIDE_RIGHT,
            SLIDE_UP,
            SLIDE_DOWN,
            PUSH_LEFT,
            PUSH_RIGHT,
            SCALE_IN,
            SCALE_OUT,
            WIPE_LEFT,
            WIPE_RIGHT,
            FLIP_X,
            FLIP_Y,
            DROP_BOUNCE,
            SPRING_UP,
            GLOW_SOFT,
        )
    }
}
