package com.example.paisa_pulse

import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.example.paisa_pulse/shortcuts"
        private const val EXTRA_SHORTCUT_ACTION = "shortcut_action"
        private const val ACTION_ADD_EXPENSE = "add_expense"
        private const val PIN_SHORTCUT_ID = "pin_add_expense"
    }

    private var methodChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialShortcutAction" -> {
                        val action = intent?.getStringExtra(EXTRA_SHORTCUT_ACTION)
                        if (action != null) {
                            intent?.removeExtra(EXTRA_SHORTCUT_ACTION)
                        }
                        result.success(action)
                    }
                    "pinAddExpenseShortcut" -> {
                        result.success(requestPinAddExpenseShortcut())
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = intent.getStringExtra(EXTRA_SHORTCUT_ACTION)
        if (action != null) {
            intent.removeExtra(EXTRA_SHORTCUT_ACTION)
            methodChannel?.invokeMethod("onShortcutAction", action)
        }
    }

    private fun requestPinAddExpenseShortcut(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return false
        }
        val shortcutManager = getSystemService(ShortcutManager::class.java) ?: return false
        if (!shortcutManager.isRequestPinShortcutSupported) {
            return false
        }

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            putExtra(EXTRA_SHORTCUT_ACTION, ACTION_ADD_EXPENSE)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }

        val pinShortcutInfo = ShortcutInfo.Builder(this, PIN_SHORTCUT_ID)
            .setShortLabel("Add Expense")
            .setLongLabel("Add a new expense")
            .setIcon(Icon.createWithResource(this, R.drawable.add_icon))
            .setIntent(launchIntent)
            .build()

        return shortcutManager.requestPinShortcut(pinShortcutInfo, null)
    }
}
