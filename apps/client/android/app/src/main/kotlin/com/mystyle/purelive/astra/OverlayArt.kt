package com.mystyle.purelive.astra

import android.animation.ValueAnimator
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.os.Build
import android.text.Layout
import android.text.SpannableString
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import android.text.style.ReplacementSpan
import java.nio.ByteBuffer
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/** One set of pixels per displayed image, even when the same reaction is
 * repeated across rows. No URI resolution, image files or player ownership. */
internal class OverlayArt {
    private companion object {
        const val POSTERS=48
        const val MAX_BYTES=8*1024*1024
        const val FRAME_BYTES=256*96*4
        const val MAX_FRAMES=256
    }

    private class Movie {
        val frames=ArrayList<Bitmap>()
        val ends=ArrayList<Int>()
        var complete=false
        var start=0L
        var index=0
        var next=Long.MAX_VALUE

        fun update(now: Long) {
            if (!complete || frames.size<2 || next>now) return
            val phase=((now-start)%ends.last()).toInt()
            var n=0
            while (n<ends.lastIndex && ends[n]<=phase) n++
            index=n
            next=now+ends[n]-phase
        }
    }

    private val clips=linkedMapOf<Long,Movie>()
    private var bytes=0
    private var count=0
    private var posterOnly=false
    private val bitmapPaint=Paint(Paint.FILTER_BITMAP_FLAG)
    private val destination=RectF()

    fun clear() {
        // A recorded render command may still refer to an old bitmap.
        // Drop ownership rather than recycling it under the compositor.
        clips.clear()
        posterOnly=false
        bytes=0
        count=0
    }

    fun trim() {
        // Keep existing text and one poster. Until the window is reset,
        // no additional animation can refill the released pixel budget.
        posterOnly=true
        for (movie in clips.values) {
            if (movie.frames.isNotEmpty()) still(movie)
        }
    }

    private fun discard(movie: Movie,keep: Int) {
        while (movie.frames.size>keep) {
            bytes-=movie.frames.removeAt(movie.frames.lastIndex).byteCount
            movie.ends.removeAt(movie.ends.lastIndex)
            count--
        }
    }

    fun retain(visible: Set<Long>) {
        val entries=clips.entries.iterator()
        while (entries.hasNext()) {
            val row=entries.next()
            if (row.key !in visible) {
                discard(row.value,0)
                entries.remove()
            }
        }
        for (id in visible) {
            if (clips.size>=POSTERS) break
            if (!clips.containsKey(id)) clips[id]=Movie()
        }
    }

    fun missing(frame: Long?): List<Long> {
        if (frame!=null) {
            val movie=clips[frame]
            return if (movie!=null && !movie.complete && movie.frames.isNotEmpty()) listOf(frame)
                else emptyList()
        }
        return clips.filterValues { !it.complete }.keys.toList()
    }

    private fun still(movie: Movie): Boolean {
        discard(movie,1)
        movie.index=0
        movie.next=Long.MAX_VALUE
        movie.complete=true
        return movie.frames.isNotEmpty()
    }

    /** True when the canvas has newly visible pixels. Partial animation
     * frames are held off screen until the entire timeline is committed. */
    fun accept(id: Long,data: Map<*,*>,now: Long): Boolean {
        val movie=clips[id] ?: return false
        if (movie.complete) return false
        if (data["stop"]==true) return still(movie)
        fun int(name: String)=(data[name] as? Int) ?: -1
        val w=int("w")
        val h=int("h")
        val step=int("index")
        val end=int("end")
        val pixels=data["rgba"] as? ByteArray ?: return still(movie)
        val previous=movie.ends.lastOrNull() ?: 0
        // A resize can retire an old row and admit another occurrence of
        // this reaction while an animation frame is in flight. Keep a new
        // request for the poster live, never complete a blank movie.
        if (step>0 && movie.frames.isEmpty()) return false
        if (w !in 1..256 || h !in 1..96 || pixels.size!=w*h*4 ||
            step !in 0..119 || movie.frames.size!=step ||
            end !in (previous+24)..(previous+10000)) return still(movie)
        val first=movie.frames.firstOrNull()
        if (first!=null && (first.width!=w || first.height!=h)) return still(movie)
        // A long animation cannot consume the space reserved for posters.
        val reserve=if (step==0) 0 else POSTERS-clips.values.count { it.frames.isNotEmpty() }
        if (bytes+pixels.size>MAX_BYTES-reserve*FRAME_BYTES ||
            count>=MAX_FRAMES-reserve) return still(movie)
        val image=try {
            // The Flutter readback is premultiplied RGBA, matching the
            // native 8888 storage of an Android software bitmap.
            Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888).apply {
                copyPixelsFromBuffer(ByteBuffer.wrap(pixels))
            }
        } catch (_: IllegalArgumentException) {
            return still(movie)
        } catch (_: OutOfMemoryError) {
            return still(movie)
        }
        movie.frames.add(image)
        movie.ends.add(end)
        count++
        bytes+=image.byteCount
        if (posterOnly || Build.VERSION.SDK_INT>=26 && !ValueAnimator.areAnimatorsEnabled()) return still(movie)
        if (data["last"]==true) {
            movie.complete=true
            movie.start=now
            if (step>0) movie.next=now+movie.ends.first()
            return true
        }
        return step==0
    }

    /** A stationary pin needs no periodic wakeup for a still or missing image. */
    fun advance(now: Long): Long {
        var delay=Long.MAX_VALUE
        for (clip in clips.values) {
            clip.update(now)
            if (clip.next!=Long.MAX_VALUE) delay=min(delay,max(1L,clip.next-now))
        }
        return delay
    }

    private inner class Picture(val id: Long,val code: String,ink: Paint) : ReplacementSpan() {
        private val fallback=ink.measureText(code)
        private val height=ink.textSize*1.25f
        private val width=ceil(fallback.coerceIn(height,height*2.5f)).toInt()
        private val center=(ink.ascent()+ink.descent())/2f

        override fun getSize(paint: Paint,text: CharSequence,start: Int,end: Int,
                             fm: Paint.FontMetricsInt?): Int {
            if (fm!=null) paint.getFontMetricsInt(fm)
            return width
        }

        override fun draw(canvas: Canvas,text: CharSequence,start: Int,end: Int,x: Float,
                          top: Int,y: Int,bottom: Int,paint: Paint) {
            val movie=clips[id]
            val image=movie?.let { it.frames.getOrNull(it.index) }
            val cx=x+width/2f
            val cy=y+center
            if (image==null) {
                if (fallback<=0f) return
                val fit=min(1f,width/fallback)
                val saved=canvas.save()
                canvas.translate(cx,cy)
                canvas.scale(fit,fit)
                canvas.drawText(code,-fallback/2f,-center,paint)
                canvas.restoreToCount(saved)
                return
            }
            if (paint.style==Paint.Style.STROKE) return
            val fit=min(width.toFloat()/image.width,height/image.height)
            val dx=image.width*fit/2f
            val dy=image.height*fit/2f
            destination.set(cx-dx,cy-dy,cx+dx,cy+dy)
            bitmapPaint.alpha=paint.alpha
            canvas.drawBitmap(image,null,destination,bitmapPaint)
        }
    }

    fun decorate(raw: String,slots: List<*>?,paint: TextPaint): CharSequence {
        if (slots.isNullOrEmpty() || slots.size>24) return raw
        val text=SpannableString(raw)
        var previous=-1
        for (item in slots) {
            val slot=item as? Map<*,*> ?: continue
            val offset=slot["offset"] as? Int ?: continue
            val id=(slot["asset"] as? Number)?.toLong() ?: continue
            val code=slot["fallback"] as? String ?: continue
            if (offset<=previous || offset !in raw.indices || raw[offset]!='\ufffc' ||
                id<=0 || code.isEmpty() || code.length>64) continue
            text.setSpan(Picture(id,code,paint),offset,offset+1,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            previous=offset
        }
        return text
    }

    // Measure the spans only once. Uploading a late frame never changes
    // this width, so the next line cannot overlap it or push it sideways.
    fun layout(text: CharSequence,ink: TextPaint,limit: Float): OverlayLabel? {
        val cropped=TextUtils.ellipsize(text,ink,limit,TextUtils.TruncateAt.END)
        if (cropped.isEmpty()) return null
        if (cropped !is Spanned) {
            val plain=cropped.toString()
            return OverlayLabel(plain,ink.measureText(plain),null,emptyList())
        }
        val ids=cropped.getSpans(0,cropped.length,Picture::class.java).map { it.id }
        val width=ceil(Layout.getDesiredWidth(cropped,ink)).toInt().coerceAtLeast(1)
        val layout=StaticLayout.Builder.obtain(cropped,0,cropped.length,ink,width)
            .setIncludePad(false).setMaxLines(1).build()
        return OverlayLabel("",width.toFloat(),layout,ids)
    }
}

internal class OverlayLabel(
    private val plain: String,val width: Float,private val layout: StaticLayout?,val ids: List<Long>,
) {
    fun draw(canvas: Canvas,x: Float,y: Float,paint: TextPaint) {
        if (layout==null) {
            canvas.drawText(plain,x,y,paint)
            return
        }
        val saved=canvas.save()
        canvas.translate(x,y-layout.getLineBaseline(0))
        layout.draw(canvas)
        canvas.restoreToCount(saved)
    }
}
