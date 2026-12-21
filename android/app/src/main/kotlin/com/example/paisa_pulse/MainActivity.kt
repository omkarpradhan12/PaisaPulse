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
        const val EXTRA_SHORTCUT_ACTION = "shortcut_action"
        private const val EXTRA_SHORTCUT_TRIP_ID = "shortcut_trip_id"
        const val ACTION_ADD_EXPENSE = "add_expense"
        private const val ACTION_ADD_TRIP_EXPENSE = "add_trip_expense"
        private const val PIN_SHORTCUT_ID = "pin_add_expense"
        private const val PIN_TRIP_SHORTCUT_ID = "pin_add_trip_expense"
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
                    "getInitialShortcutPayload" -> {
                        result.success(consumeShortcutPayload(intent))
                    }
                    "getInitialShortcutAction" -> {
                        val payload = consumeShortcutPayload(intent)
                        result.success(payload?.get("action"))
                    }
                    "pinAddExpenseShortcut" -> {
                        result.success(
                            requestPinShortcut(
                                shortcutId = PIN_SHORTCUT_ID,
                                shortLabel = "Add Expense",
                                longLabel = "Add a new expense",
                                iconRes = R.drawable.add_icon,
                                action = ACTION_ADD_EXPENSE,
                                tripId = null
                            )
                        )
                    }
                    "pinAddTripExpenseShortcut" -> {
                        val tripId = call.argument<Int>("tripId")
                        val tripName = call.argument<String>("tripName")?.trim()
                        val hasTrip = tripId != null && !tripName.isNullOrEmpty()
                        val shortcutId = if (hasTrip) "pin_trip_$tripId" else PIN_TRIP_SHORTCUT_ID
                        val shortLabel = if (hasTrip) tripName!!.take(25) else "Trip Expense"
                        val longLabel = if (hasTrip) "Add expense to $tripName" else "Add a trip expense"
                        result.success(
                            requestPinShortcut(
                                shortcutId = shortcutId,
                                shortLabel = shortLabel,
                                longLabel = longLabel,
                                iconRes = R.drawable.trip_add_icon,
                                action = ACTION_ADD_TRIP_EXPENSE,
                                tripId = tripId
                            )
                        )
                    }
                    "updateGlanceWidget" -> {
                        PaisaPulseWidgetProvider.updateAllWidgets(this@MainActivity)
                        result.success(true)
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
        val payload = consumeShortcutPayload(intent)
        if (payload != null) {
            shortcutChannel?.invokeMethod("onShortcutAction", payload)
        }
    }

    private fun consumeShortcutPayload(targetIntent: Intent?): Map<String, Any?>? {
        val action = targetIntent?.getStringExtra(EXTRA_SHORTCUT_ACTION) ?: return null
        val tripId = if (targetIntent.hasExtra(EXTRA_SHORTCUT_TRIP_ID)) {
            targetIntent.getIntExtra(EXTRA_SHORTCUT_TRIP_ID, -1).takeIf { it >= 0 }
        } else {
            null
        }
        targetIntent.removeExtra(EXTRA_SHORTCUT_ACTION)
        targetIntent.removeExtra(EXTRA_SHORTCUT_TRIP_ID)
        return mapOf(
            "action" to action,
            "tripId" to tripId
        )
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

    private fun requestPinShortcut(
        shortcutId: String,
        shortLabel: String,
        longLabel: String,
        iconRes: Int,
        action: String,
        tripId: Int?
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return false
        }
        val shortcutManager = getSystemService(ShortcutManager::class.java) ?: return false
        if (!shortcutManager.isRequestPinShortcutSupported) {
            return false
        }

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            this.action = Intent.ACTION_VIEW
            putExtra(EXTRA_SHORTCUT_ACTION, action)
            if (tripId != null) {
                putExtra(EXTRA_SHORTCUT_TRIP_ID, tripId)
            }
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }

        val pinShortcutInfo = ShortcutInfo.Builder(this, shortcutId)
            .setShortLabel(shortLabel)
            .setLongLabel(longLabel)
            .setIcon(Icon.createWithResource(this, iconRes))
            .setIntent(launchIntent)
            .build()

        return shortcutManager.requestPinShortcut(pinShortcutInfo, null)
    }
}
