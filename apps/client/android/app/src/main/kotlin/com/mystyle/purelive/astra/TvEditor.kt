package com.mystyle.purelive.astra

import android.app.Activity
import android.app.AlertDialog
import android.content.DialogInterface
import android.text.InputFilter
import android.text.InputType
import android.view.KeyEvent
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** One local editor per activity. A remote may only fill the active search
 * field. Confirmation is a separate action and follows the dialog's buttons.
 */
internal class TvEditor(private val activity: Activity) {
    private class Entry(
        val id: Long,
        val field: EditText,
        val dialog: AlertDialog,
        val limit: Int,
        val remote: Boolean,
        val result: MethodChannel.Result
    )
    private var active: Entry? = null

    fun close() {
        active?.let { finish(it, null) }
    }

    private fun finish(entry: Entry, value: String?) {
        if (active !== entry) return
        active = null
        entry.dialog.setOnDismissListener(null)
        if (entry.dialog.isShowing) entry.dialog.dismiss()
        entry.result.success(value)
    }

    fun begin(call: MethodCall, reply: MethodChannel.Result) {
        val id = call.argument<Number>("id")?.toLong()
        if (id == null || id <= 0L || active != null || activity.isFinishing || activity.isDestroyed) {
            reply.success(null)
            return
        }
        val limit = (call.argument<Int>("limit") ?: 200).coerceIn(1, 16384)
        val multiline = call.argument<Boolean>("multiline") == true
        val field = EditText(activity).apply {
            hint = call.argument<String>("hint")
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            if (multiline) {
                inputType = inputType or InputType.TYPE_TEXT_FLAG_MULTI_LINE
                minLines = 2
                maxLines = 5
                imeOptions = EditorInfo.IME_ACTION_NONE
            } else {
                setSingleLine(true)
                imeOptions = EditorInfo.IME_ACTION_DONE
            }
            filters = arrayOf(InputFilter.LengthFilter(maxOf(limit, call.argument<String>("value")?.length ?: 0)))
            setText(call.argument<String>("value").orEmpty())
            setSelection(length())
        }
        val margin = (24 * activity.resources.displayMetrics.density).toInt()
        val dialog = AlertDialog.Builder(activity)
            .setTitle(call.argument<String>("title"))
            .setView(field, margin, margin / 2, margin, 0)
            .setPositiveButton("确定", null)
            .setNegativeButton("取消", null)
            .create()
        val entry = Entry(id, field, dialog, limit, call.argument<Boolean>("remote") == true, reply)
        active = entry
        dialog.setOnDismissListener { finish(entry, null) }
        try {
            dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE or
                WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
            dialog.show()
            fun confirm() = finish(entry, field.text.toString().trim())
            dialog.getButton(DialogInterface.BUTTON_POSITIVE).setOnClickListener { confirm() }
            dialog.getButton(DialogInterface.BUTTON_NEGATIVE).setOnClickListener { finish(entry, null) }
            field.setOnEditorActionListener { _, action, _ ->
                when (action) {
                    EditorInfo.IME_ACTION_DONE, EditorInfo.IME_ACTION_SEARCH -> { confirm(); true }
                    else -> false
                }
            }
            field.requestFocus()
        } catch (_: RuntimeException) {
            if (active !== entry) return
            active = null
            dialog.setOnDismissListener(null)
            if (dialog.isShowing) dialog.dismiss()
            reply.error("editor", "TV input unavailable", null)
        }
    }

    fun control(call: MethodCall): Boolean {
        val entry = active ?: return false
        if (!entry.remote || !entry.dialog.isShowing ||
            call.argument<Number>("id")?.toLong() != entry.id) return false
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
        val down = entry.dialog.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
        val up = entry.dialog.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
        return down || up
    }
}
