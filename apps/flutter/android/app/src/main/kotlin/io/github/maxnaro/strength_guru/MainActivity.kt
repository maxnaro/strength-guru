package io.github.maxnaro.strength_guru

import android.content.Context
import android.text.InputType
import android.util.TypedValue
import android.view.inputmethod.InputMethodManager
import io.flutter.plugin.common.BinaryMessenger
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory("sg/editor", EditorFactory(flutterEngine.dartExecutor.binaryMessenger))
    }
}

private class EditorFactory(private val messenger: BinaryMessenger) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        NativeEditor(context, messenger, viewId, (args as? Map<*, *>) ?: emptyMap<Any, Any>())
}

private class NativeEditor(context: Context, messenger: BinaryMessenger, id: Int, args: Map<*, *>) : PlatformView {
    private val channel = MethodChannel(messenger, "sg/editor/$id")
    private val edit = EditText(context)

    init {
        val lines = (args["lines"] as? Number)?.toInt() ?: 1
        edit.background = null
        edit.setPadding(0, 0, 0, 0)
        edit.includeFontPadding = false
        edit.setSingleLine(lines == 1)
        edit.inputType = when {
            args["decimal"] == true -> InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL
            args["numeric"] == true -> InputType.TYPE_CLASS_NUMBER
            lines > 1 -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
            else -> InputType.TYPE_CLASS_TEXT
        }
        edit.gravity = when {
            args["center"] == true -> Gravity.CENTER
            lines > 1 -> Gravity.TOP or Gravity.START
            else -> Gravity.CENTER_VERTICAL or Gravity.START
        }
        if (lines == 1) edit.imeOptions = EditorInfo.IME_ACTION_DONE
        update(args)
        edit.setOnFocusChangeListener { _, focused -> channel.invokeMethod("focus", focused) }
        edit.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) { channel.invokeMethod("change", s?.toString() ?: "") }
            override fun afterTextChanged(s: android.text.Editable?) {}
        })
        edit.setOnEditorActionListener { _, action, _ ->
            if (action == EditorInfo.IME_ACTION_DONE || action == EditorInfo.IME_ACTION_GO || action == EditorInfo.IME_ACTION_SEND) {
                edit.clearFocus()
                context.getSystemService(InputMethodManager::class.java)?.hideSoftInputFromWindow(edit.windowToken, 0)
                channel.invokeMethod("submit", edit.text.toString())
                true
            } else false
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "focus" -> {
                    showKeyboard()
                    result.success(null)
                }
                "update" -> {
                    update(call.arguments as Map<*, *>)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        if (args["autofocus"] == true) edit.post {
            showKeyboard()
            if (args["selectAll"] == true) edit.selectAll() else edit.setSelection(edit.text.length)
        }
    }

    private fun showKeyboard() {
        if (edit.requestFocus()) {
            edit.context.getSystemService(InputMethodManager::class.java)?.showSoftInput(edit, 0)
        }
    }

    private fun update(values: Map<*, *>) {
        edit.contentDescription = values["label"] as? String
        edit.setTextColor((values["color"] as Number).toInt())
        edit.setTextSize(TypedValue.COMPLEX_UNIT_DIP, (values["size"] as Number).toFloat())
        edit.paint.isFakeBoldText = values["bold"] == true
        (values["text"] as? String)?.let { if (it != edit.text.toString()) edit.setText(it) }
    }

    override fun getView(): View = edit
    override fun dispose() { channel.setMethodCallHandler(null) }
}
