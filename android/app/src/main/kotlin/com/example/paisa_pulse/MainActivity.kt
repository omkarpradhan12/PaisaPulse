package com.example.paisa_pulse

import android.app.Activity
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
        private const val SHORTCUT_CHANNEL = "com.example.paisa_pulse/shortcuts"
        private const val BACKUP_CHANNEL = "com.example.paisa_pulse/backup"
        private const val EXTRA_SHORTCUT_ACTION = "shortcut_action"
        private const val ACTION_ADD_EXPENSE = "add_expense"
        private const val PIN_SHORTCUT_ID = "pin_add_expense"
        private const val REQUEST_CREATE_BACKUP = 4101
        private const val REQUEST_OPEN_BACKUP = 4102
    }

    private var shortcutChannel: MethodChannel? = null
    private var pendingBackupResult: MethodChannel.Result? = null
    private var pendingSaveContent: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shortcutChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHORTCUT_CHANNEL).apply {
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BACKUP_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                if (pendingBackupResult != null) {
                    result.error("BUSY", "Another file operation is in progress", null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "saveBackupFile" -> {
                        val fileName = call.argument<String>("fileName") ?: "paisapulse_backup.json"
                        val content = call.argument<String>("content")
                        if (content == null) {
                            result.error("INVALID_ARGS", "Backup content is required", null)
                            return@setMethodCallHandler
                        }
                        pendingBackupResult = result
                        pendingSaveContent = content
                        val createIntent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/json"
                            putExtra(Intent.EXTRA_TITLE, fileName)
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(createIntent, REQUEST_CREATE_BACKUP)
                        } catch (e: Exception) {
                            pendingBackupResult = null
                            pendingSaveContent = null
                            result.error("NO_HANDLER", e.message ?: "Unable to open file saver", null)
                        }
                    }
                    "pickBackupFile" -> {
                        pendingBackupResult = result
                        val openIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf("application/json", "text/plain", "application/octet-stream")
                            )
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(openIntent, REQUEST_OPEN_BACKUP)
                        } catch (e: Exception) {
                            pendingBackupResult = null
                            result.error("NO_HANDLER", e.message ?: "Unable to open file picker", null)
                        }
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
            shortcutChannel?.invokeMethod("onShortcutAction", action)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_CREATE_BACKUP) {
            val result = pendingBackupResult
            val content = pendingSaveContent
            pendingBackupResult = null
            pendingSaveContent = null
            if (result == null) return

            if (resultCode != Activity.RESULT_OK || data?.data == null || content == null) {
                result.success(false)
                return
            }
            try {
                contentResolver.openOutputStream(data.data!!)?.use { stream ->
                    stream.write(content.toByteArray(Charsets.UTF_8))
                    stream.flush()
                }
                result.success(true)
            } catch (e: Exception) {
                result.error("WRITE_FAILED", e.message ?: "Failed to write backup file", null)
            }
            return
        }

        if (requestCode == REQUEST_OPEN_BACKUP) {
            val result = pendingBackupResult
            pendingBackupResult = null
            if (result == null) return

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                result.success(null)
                return
            }
            try {
                val text = contentResolver.openInputStream(data.data!!)?.use { stream ->
                    stream.bufferedReader(Charsets.UTF_8).readText()
                }
                result.success(text)
            } catch (e: Exception) {
                result.error("READ_FAILED", e.message ?: "Failed to read backup file", null)
            }
            return
        }

        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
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
