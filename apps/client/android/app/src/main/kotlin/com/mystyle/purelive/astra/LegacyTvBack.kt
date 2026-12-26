package com.mystyle.purelive.astra

import android.view.InputDevice
import android.view.KeyEvent

/**
 * One owner for both edges of a legacy Android TV Back press. No timeout
 * debounce: two different physical presses can occur in the same frame.
 */
internal class LegacyTvBack {
    enum class Result { ANDROID, CONSUMED, POP }

    private data class Press(val device: Int, val down: Long, val code: Int)
    private fun identity(event: KeyEvent) = Press(event.deviceId, event.downTime, event.keyCode)

    private val heldBack = mutableMapOf<Int, Press>()
    private val delegatedBack = mutableMapOf<Int, Press>()
    private val shortcuts = mutableMapOf<Pair<Int, Int>, Press>()
    // Keep an opaque window marker, never the Dialog, editor, or Activity.
    // A null entry is complete. A window with no owner yet was seen only
    // by the inactive Activity and can still reach its actual dialog.
    private class DialogPress(var owner: Any?, var forwarded: Boolean = false, var released: Boolean = false)
    private val finished = linkedMapOf<Press, DialogPress?>()
    private var pairedBack: Press? = null

    private fun remember(press: Press) = finish(press, null)

    private fun finish(press: Press, window: DialogPress?) {
        if (pairedBack == press) pairedBack = null
        // Some virtual remotes always send zero. A subsequent initial down on
        // that device represents a new press; an unpaired up never navigates.
        if (press.down <= 0L) return
        if (press !in finished) finished[press] = window
        if (finished.size > 32) finished.remove(finished.keys.first())
    }

    // An editor sees a key before the IME and may see the same edge again
    // in Dialog.dispatchKeyEvent. Only the latter can consume a duplicate.
    fun observeDialog(event: KeyEvent, owner: Any, preIme: Boolean): Boolean {
        val up = event.action == KeyEvent.ACTION_UP
        if (!up && event.action != KeyEvent.ACTION_DOWN) return false
        val press = identity(event)
        val key = press.device to press.code
        val held = heldBack[press.device] == press
        val delegated = delegatedBack[press.device] == press
        val shortcut = shortcuts[key] == press
        if (held) heldBack.remove(press.device)
        if (delegated) delegatedBack.remove(press.device)
        if (shortcut) shortcuts.remove(key)
        if (held || delegated || shortcut) remember(press)
        if (press.down <= 0L) return false
        if (press !in finished) finish(press, DialogPress(owner))
        val window = finished[press] ?: return !preIme
        if (window.owner == null) window.owner = owner
        if (window.owner !== owner) return !preIme
        if (preIme) {
            if (up) window.released = true
            return false
        }
        if (up || event.isCanceled || (event.flags and KeyEvent.FLAG_CANCELED_LONG_PRESS) != 0) {
            finished[press] = null
            return false
        }
        if (window.released) return true
        if (event.repeatCount == 0 && !event.isLongPress) {
            if (window.forwarded) return true
            window.forwarded = true
        }
        return false
    }

    // Escape and controller B are handled on Down by the focused Flutter
    // widget. A second copy can otherwise land on the newly exposed route.
    // Forward the original Down and Up through the embedding, never synthesize
    // a system Back here. These keys are independent even on the same remote.
    fun consumeShortcut(event: KeyEvent, flutterHasFocus: Boolean, activeWindow: Boolean): Boolean {
        val press = identity(event)
        if (press in finished) return true
        val key = press.device to press.code
        if (!activeWindow) {
            if (!flutterHasFocus && shortcuts[key] != press) return false
            if (shortcuts[key] == press) {
                shortcuts.remove(key)
                remember(press)
            } else {
                finish(press, DialogPress(null))
            }
            return true
        }
        // With no timestamp there is no evidence that two Downs are copies.
        if (press.down <= 0L || (event.source != InputDevice.SOURCE_UNKNOWN &&
            !event.isFromSource(InputDevice.SOURCE_CLASS_BUTTON))) return false
        val current = shortcuts[key]
        if (current != null && press.down < current.down) {
            remember(press)
            return true
        }
        if (event.action == KeyEvent.ACTION_UP) {
            if (current == press) {
                shortcuts.remove(key)
                remember(press)
            }
            return false
        }
        if (event.action != KeyEvent.ACTION_DOWN) return false
        // The first Down can move focus between Flutter and a native view.
        // Track either origin so a duplicate initial Down cannot activate
        // the new target. Native controls still receive genuine repeats.
        val initial = event.repeatCount == 0 && !event.isLongPress && !event.isCanceled &&
            (event.flags and KeyEvent.FLAG_CANCELED_LONG_PRESS) == 0
        if (current == press) return flutterHasFocus || initial
        if (!initial) {
            if (!flutterHasFocus) return false
            remember(press)
            return true
        }
        if (current != null) remember(current)
        shortcuts[key] = press
        return false
    }

    // A system callback may arrive while a remote key is still down.
    // It has no device id, so only associate it with a single unambiguous
    // Flutter press. Its eventual Up is consumed just like a duplicate Up.
    // A new Down, even in this frame, must still be accepted.
    fun finishForSystem(): Result {
        if (delegatedBack.isNotEmpty() || heldBack.size != 1) return Result.ANDROID
        val current = heldBack.values.single()
        // Keep the pairing until release. A second callback during this
        // same press must not pop the route exposed by the first callback.
        if (pairedBack == current) return Result.CONSUMED
        pairedBack = current
        return Result.POP
    }

    fun cancel() {
        heldBack.values.forEach(::remember)
        delegatedBack.values.forEach(::remember)
        shortcuts.values.forEach(::remember)
        heldBack.clear()
        delegatedBack.clear()
        shortcuts.clear()
    }

    fun handle(event: KeyEvent, flutterHasFocus: Boolean, activeWindow: Boolean): Result {
        val device = event.deviceId
        val press = identity(event)
        val button = event.source == InputDevice.SOURCE_UNKNOWN ||
            event.isFromSource(InputDevice.SOURCE_CLASS_BUTTON)
        if (!activeWindow) {
            // Do not hand a late button to Activity.onKeyUp: it can dispatch
            // system Back even if the Flutter route has lost its window.
            if (!button) return Result.ANDROID
            cancel()
            finish(press, DialogPress(null))
            return Result.CONSUMED
        }
        val down = event.action == KeyEvent.ACTION_DOWN
        val up = event.action == KeyEvent.ACTION_UP
        val canceled = event.isCanceled || (event.flags and KeyEvent.FLAG_CANCELED_LONG_PRESS) != 0
        val initial = down && !canceled && event.repeatCount == 0
        if (press in finished) return Result.CONSUMED

        // A delayed second copy of an older key must not evict the newer
        // key that is currently down, even if one copy previously went missing.
        val current = heldBack[device] ?: delegatedBack[device]
        if (current != null && press.down > 0L && press.down < current.down) {
            remember(press)
            return Result.CONSUMED
        }

        if (delegatedBack[device] == press) {
            // A focus change does not make a redelivered initial Down a
            // new press. Leave real repeats and the original Up to Android.
            if (initial && press.down > 0L && !event.isLongPress) return Result.CONSUMED
            if (up || canceled) {
                delegatedBack.remove(device)
                remember(press)
            }
            return Result.ANDROID
        }
        val paired = pairedBack
        if (initial && paired != null && (paired != press || press.down <= 0L)) {
            // A new physical press, even on a second remote, is independent.
            // Retire the already dispatched one if its release went missing.
            heldBack.remove(paired.device)
            remember(paired)
        }
        if (heldBack[device] == press) {
            if (!flutterHasFocus || canceled || event.isLongPress) {
                heldBack.remove(device)
                remember(press)
            } else if (up) {
                val dispatched = pairedBack == press
                heldBack.remove(device)
                remember(press)
                return if (dispatched) Result.CONSUMED else Result.POP
            }
            return Result.CONSUMED
        }

        if (initial) {
            heldBack.remove(device)?.let(::remember)
            delegatedBack.remove(device)?.let(::remember)
        }
        if (!button || !flutterHasFocus) {
            if (initial) delegatedBack[device] = press
            return Result.ANDROID
        }
        // Some remotes mark the first delivered Down as a long press
        // without increasing repeatCount. Its release must not navigate.
        if (initial && !event.isLongPress) {
            heldBack[device] = press
        } else {
            remember(press)
        }
        return Result.CONSUMED
    }
}
