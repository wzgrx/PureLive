package com.mystyle.purelive.astra

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.DialogInterface
import android.text.InputFilter
import android.text.InputType
import android.view.KeyEvent
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** One local editor per activity. A remote may only fill the active search
 * field. Confirmation is a separate action and follows the dialog's buttons.
 */
internal class TvEditor(
    private val activity: Activity,
    private val observeBack: (KeyEvent, Any, Boolean) -> Boolean,
    private val resumed: () -> Boolean
) {
    private class Entry(
        val id: Long,
        val field: EditText,
        val dialog: AlertDialog,
        val limit: Int,
        val remote: Boolean,
        val result: MethodChannel.Result
    ) {
        var showKeyboard: Runnable? = null
    }
    private var active: Entry? = null
    val showing: Boolean get() = active != null

    // The dialog has a separate window. Its Activity loses window focus
    // while it is open, but an overlaid system prompt can hide it in turn.
    private fun ownsWindow(entry: Entry) = active === entry && resumed() &&
        !activity.isFinishing && !activity.isDestroyed && entry.dialog.isShowing &&
        entry.field.hasWindowFocus() && entry.field.isAttachedToWindow

    fun close() {
        active?.let { finish(it, null) }
    }

    private fun requestId(call: MethodCall): Long? = when (val id = call.argument<Any>("id")) {
        is Int -> id.toLong()
        is Long -> id
        else -> null
    }

    fun close(call: MethodCall): Boolean {
        val entry = active ?: return false
        if (entry.id != requestId(call)) return false
        finish(entry, null)
        return true
    }

    private fun release(entry: Entry) {
        active = null
        entry.showKeyboard?.let { entry.field.removeCallbacks(it) }
        entry.showKeyboard = null
        entry.dialog.setOnDismissListener(null)
        // Activity teardown can have detached the window already.
        if (entry.dialog.isShowing) runCatching { entry.dialog.dismiss() }
    }

    private fun finish(entry: Entry, value: String?) {
        if (active !== entry) return
        release(entry)
        entry.result.success(value)
    }

    fun begin(call: MethodCall, reply: MethodChannel.Result) {
        val id = requestId(call)
        if (id == null || id <= 0L || active != null || activity.isFinishing || activity.isDestroyed) {
            reply.success(null)
            return
        }
        val limit = (call.argument<Int>("limit") ?: 200).coerceIn(1, 16384)
        val multiline = call.argument<Boolean>("multiline") == true
        val builder = AlertDialog.Builder(activity, android.R.style.Theme_DeviceDefault_Dialog_Alert)
        var backWindow = Any()
        var enter: Pair<Int, Long>? = null
        val field = object : EditText(builder.context) {
            override fun onKeyPreIme(keyCode: Int, event: KeyEvent): Boolean {
                // The IME can consume Back without passing it to the dialog.
                observeBack(event, backWindow, true)
                return super.onKeyPreIme(keyCode, event)
            }

            override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
                if (!hasWindowFocus) {
                    enter = null
                    // A system overlay can take focus between Down and Up.
                    // The old release must not dismiss the restored editor.
                    backWindow = Any()
                }
                super.onWindowFocusChanged(hasWindowFocus)
            }
        }.apply {
            hint = call.argument<String>("hint")
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            if (multiline) {
                inputType = inputType or InputType.TYPE_TEXT_FLAG_MULTI_LINE
                minLines = 2
                maxLines = 5
                imeOptions = EditorInfo.IME_ACTION_NONE or EditorInfo.IME_FLAG_NO_EXTRACT_UI
            } else {
                setSingleLine(true)
                imeOptions = EditorInfo.IME_ACTION_DONE or EditorInfo.IME_FLAG_NO_EXTRACT_UI
            }
            // Preserve an older, longer value intact, but do not let it
            // enlarge the limit for a new draft after the user clears it.
            val initial = call.argument<String>("value").orEmpty()
            filters = arrayOf(InputFilter.LengthFilter(maxOf(limit, initial.length)))
            setText(initial)
            if (initial.length > limit) filters = arrayOf(InputFilter.LengthFilter(limit))
            setSelection(length())
        }
        val margin = (24 * activity.resources.displayMetrics.density).toInt()
        val dialog = builder
            .setOnKeyListener { _, _, event -> observeBack(event, backWindow, false) }
            .setTitle(call.argument<String>("title"))
            .setPositiveButton(SystemLabels["确定"], null)
            .setNegativeButton(SystemLabels["取消"], null)
            .create()
        // Only the dialog itself exposes the overload with content insets.
        dialog.setView(field, margin, margin / 2, margin, 0)
        val entry = Entry(id, field, dialog, limit, call.argument<Boolean>("remote") == true, reply)
        active = entry
        dialog.setOnDismissListener { finish(entry, null) }
        try {
            dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE or
                WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
            dialog.show()
            fun confirm() {
                if (ownsWindow(entry)) finish(entry, field.text.toString().trim())
            }
            dialog.getButton(DialogInterface.BUTTON_POSITIVE).setOnClickListener { confirm() }
            dialog.getButton(DialogInterface.BUTTON_NEGATIVE).setOnClickListener { finish(entry, null) }
            field.setOnEditorActionListener { _, action, _ ->
                when (action) {
                    EditorInfo.IME_ACTION_DONE, EditorInfo.IME_ACTION_SEARCH,
                    EditorInfo.IME_ACTION_GO -> { confirm(); true }
                    else -> false
                }
            }
            if (!multiline) {
                // Hardware Enter can arrive as IME_NULL on older TVs. An
                // orphan Up from the button that opened this dialog is not OK.
                field.setOnKeyListener { _, code, event ->
                    if (code != KeyEvent.KEYCODE_ENTER && code != KeyEvent.KEYCODE_NUMPAD_ENTER) {
                        return@setOnKeyListener false
                    }
                    val press = event.deviceId to event.downTime
                    if (event.isCanceled || event.isLongPress ||
                        (event.flags and KeyEvent.FLAG_CANCELED_LONG_PRESS) != 0 || !ownsWindow(entry)) {
                        enter = null
                    } else if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                        enter = press
                    } else if (event.action == KeyEvent.ACTION_UP && enter == press) {
                        enter = null
                        confirm()
                    }
                    true
                }
                field.setOnFocusChangeListener { _, focused -> if (!focused) enter = null }
            }
            field.requestFocus()
            // Some TV boxes ignore SOFT_INPUT_STATE_ALWAYS_VISIBLE while
            // attaching the dialog. Only retry for the original focused field.
            val show = Runnable {
                entry.showKeyboard = null
                if (ownsWindow(entry) && field.hasFocus()) {
                    val keyboard = activity.getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
                    runCatching { keyboard?.showSoftInput(field, InputMethodManager.SHOW_IMPLICIT) }
                }
            }
            entry.showKeyboard = show
            field.postDelayed(show, 120L)
        } catch (_: RuntimeException) {
            if (active !== entry) return
            release(entry)
            reply.error("editor", "TV input unavailable", null)
        }
    }

    fun control(call: MethodCall): Boolean {
        val entry = active ?: return false
        if (!entry.remote || !ownsWindow(entry) ||
            requestId(call) != entry.id) return false
        if (call.method == "fillTvEditor") {
            val value = call.argument<String>("value") ?: return false
            if (value.length > minOf(512, entry.limit) || value.any { it.isISOControl() }) return false
            entry.field.setText(value)
            entry.field.setSelection(entry.field.length())
            return true
        }
        val code = when (call.argument<String>("key")) {
            "back" -> { finish(entry, null); return true }
            "ok" -> {
                if (entry.field.hasFocus()) {
                    finish(entry, entry.field.text.toString().trim())
                    return true
                }
                KeyEvent.KEYCODE_DPAD_CENTER
            }
            "left" -> KeyEvent.KEYCODE_DPAD_LEFT
            "right" -> KeyEvent.KEYCODE_DPAD_RIGHT
            "up" -> KeyEvent.KEYCODE_DPAD_UP
            "down" -> KeyEvent.KEYCODE_DPAD_DOWN
            else -> return false
        }
        val event = KeyEvent(KeyEvent.ACTION_DOWN, code)
        val down = entry.dialog.dispatchKeyEvent(event)
        val up = ownsWindow(entry) &&
            entry.dialog.dispatchKeyEvent(KeyEvent.changeAction(event, KeyEvent.ACTION_UP))
        return down || up
    }
}
