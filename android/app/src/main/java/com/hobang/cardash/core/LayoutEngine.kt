package com.hobang.cardash.core

import android.graphics.Rect
import kotlin.math.max
import kotlin.math.roundToInt

data class LayoutComputation(
    val paneRects: List<Rect>,
    val hasPrimaryDivider: Boolean,
    val primaryDividerVertical: Boolean,
    val primaryDividerRect: Rect
)

object LayoutEngine {

    fun nextLayout(current: LayoutMode, maxPanes: Int): LayoutMode {
        val all = LayoutMode.values()
        for (step in 1..all.size) {
            val candidate = all[(current.ordinal + step) % all.size]
            if (candidate.paneCount <= maxPanes) {
                return candidate
            }
        }
        return LayoutMode.SINGLE_FULL
    }

    fun compute(
        mode: LayoutMode,
        bounds: Rect,
        primaryRatio: Float,
        secondaryRatio: Float,
        gapPx: Int,
        dividerHitSlopPx: Int
    ): LayoutComputation {
        val x = bounds.left
        val y = bounds.top
        val w = max(1, bounds.width())
        val h = max(1, bounds.height())

        val pRatio = primaryRatio.coerceIn(0.22f, 0.78f)
        val sRatio = secondaryRatio.coerceIn(0.25f, 0.75f)
        val rects = ArrayList<Rect>(4)

        var hasDivider = false
        var dividerVertical = true
        var dividerRect = Rect()

        when (mode) {
            LayoutMode.SINGLE_FULL -> {
                rects.add(Rect(x, y, x + w, y + h))
            }

            LayoutMode.SPLIT_HORIZONTAL -> {
                val usableW = max(1, w - gapPx)
                val leftW = (usableW * pRatio).roundToInt()
                rects.add(Rect(x, y, x + leftW, y + h))
                rects.add(Rect(x + leftW + gapPx, y, x + w, y + h))

                hasDivider = true
                dividerVertical = true
                dividerRect = Rect(
                    x + leftW - dividerHitSlopPx,
                    y,
                    x + leftW + gapPx + dividerHitSlopPx,
                    y + h
                )
            }

            LayoutMode.SPLIT_TOP_BOTTOM -> {
                val usableH = max(1, h - gapPx)
                val topH = (usableH * pRatio).roundToInt()
                rects.add(Rect(x, y, x + w, y + topH))
                rects.add(Rect(x, y + topH + gapPx, x + w, y + h))

                hasDivider = true
                dividerVertical = false
                dividerRect = Rect(
                    x,
                    y + topH - dividerHitSlopPx,
                    x + w,
                    y + topH + gapPx + dividerHitSlopPx
                )
            }

            LayoutMode.TRIPLE_LEFT_MAIN -> {
                val usableW = max(1, w - gapPx)
                val leftW = (usableW * pRatio).roundToInt()
                val usableH = max(1, h - gapPx)
                val rightTopH = (usableH * sRatio).roundToInt()

                rects.add(Rect(x, y, x + leftW, y + h))
                rects.add(Rect(x + leftW + gapPx, y, x + w, y + rightTopH))
                rects.add(Rect(x + leftW + gapPx, y + rightTopH + gapPx, x + w, y + h))

                hasDivider = true
                dividerVertical = true
                dividerRect = Rect(
                    x + leftW - dividerHitSlopPx,
                    y,
                    x + leftW + gapPx + dividerHitSlopPx,
                    y + h
                )
            }

            LayoutMode.TRIPLE_TOP_MAIN -> {
                val usableH = max(1, h - gapPx)
                val topH = (usableH * pRatio).roundToInt()
                val usableW = max(1, w - gapPx)
                val bottomLeftW = (usableW * sRatio).roundToInt()

                rects.add(Rect(x, y, x + w, y + topH))
                rects.add(Rect(x, y + topH + gapPx, x + bottomLeftW, y + h))
                rects.add(Rect(x + bottomLeftW + gapPx, y + topH + gapPx, x + w, y + h))

                hasDivider = true
                dividerVertical = false
                dividerRect = Rect(
                    x,
                    y + topH - dividerHitSlopPx,
                    x + w,
                    y + topH + gapPx + dividerHitSlopPx
                )
            }

            LayoutMode.QUAD_GRID -> {
                val usableW = max(1, w - gapPx)
                val leftW = (usableW * pRatio).roundToInt()
                val usableH = max(1, h - gapPx)
                val topH = (usableH * sRatio).roundToInt()

                rects.add(Rect(x, y, x + leftW, y + topH))
                rects.add(Rect(x + leftW + gapPx, y, x + w, y + topH))
                rects.add(Rect(x, y + topH + gapPx, x + leftW, y + h))
                rects.add(Rect(x + leftW + gapPx, y + topH + gapPx, x + w, y + h))

                hasDivider = true
                dividerVertical = true
                dividerRect = Rect(
                    x + leftW - dividerHitSlopPx,
                    y,
                    x + leftW + gapPx + dividerHitSlopPx,
                    y + h
                )
            }
        }

        return LayoutComputation(rects, hasDivider, dividerVertical, dividerRect)
    }
}
