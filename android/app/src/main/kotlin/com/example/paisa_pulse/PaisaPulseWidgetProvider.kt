package com.example.paisa_pulse

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews

class PaisaPulseWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateSingleWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        updateSingleWidget(context, appWidgetManager, appWidgetId)
    }

    companion object {
        private const val PREFS_NAME = "FlutterSharedPreferences"
        private const val PREFIX = "flutter."

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, PaisaPulseWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isEmpty()) return
            for (id in ids) {
                updateSingleWidget(context, manager, id)
            }
        }

        private fun updateSingleWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val monthSpent = prefs.getString("${PREFIX}widget_month_spent", "₹ 0") ?: "₹ 0"
            val incomeLine = prefs.getString("${PREFIX}widget_income_line", "Tap to view") ?: "Tap to view"
            val forecastLine = prefs.getString("${PREFIX}widget_forecast_line", "") ?: ""
            val monthLabel = prefs.getString("${PREFIX}widget_month_label", "") ?: ""
            val isOver = prefs.getBoolean("${PREFIX}widget_is_over", false)
            val ccDueLine = prefs.getString("${PREFIX}widget_cc_due_line", "") ?: ""

            val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
            val minHeightDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 90)
            val minWidthDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 180)
            val showIncomeLine = minHeightDp >= 58
            val showForecastAndCc = minHeightDp >= 82

            val title = when {
                monthLabel.isNotBlank() && minWidthDp >= 165 -> "PaisaPulse • $monthLabel"
                monthLabel.isNotBlank() -> monthLabel
                else -> "PaisaPulse"
            }

            val views = RemoteViews(context.packageName, R.layout.paisa_pulse_widget)
            views.setTextViewText(R.id.widget_title, title)
            views.setTextViewText(R.id.widget_month_spent, monthSpent)

            if (showIncomeLine) {
                views.setViewVisibility(R.id.widget_income_line, View.VISIBLE)
                views.setTextViewText(R.id.widget_income_line, incomeLine)
                views.setTextColor(
                    R.id.widget_income_line,
                    if (isOver) Color.parseColor("#EF4444") else Color.parseColor("#10B981")
                )
            } else {
                views.setViewVisibility(R.id.widget_income_line, View.GONE)
            }

            if (showForecastAndCc && forecastLine.isNotBlank()) {
                views.setViewVisibility(R.id.widget_forecast_line, View.VISIBLE)
                views.setTextViewText(R.id.widget_forecast_line, forecastLine)
            } else {
                views.setViewVisibility(R.id.widget_forecast_line, View.GONE)
            }

            if (showForecastAndCc && ccDueLine.isNotBlank()) {
                views.setTextViewText(R.id.widget_cc_due_line, ccDueLine)
                views.setViewVisibility(R.id.widget_cc_due_line, View.VISIBLE)
            } else {
                views.setViewVisibility(R.id.widget_cc_due_line, View.GONE)
            }

            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPendingIntent = PendingIntent.getActivity(
                context,
                100,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, openPendingIntent)

            val addIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                putExtra(MainActivity.EXTRA_SHORTCUT_ACTION, MainActivity.ACTION_ADD_EXPENSE)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val addPendingIntent = PendingIntent.getActivity(
                context,
                101,
                addIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_add_button, addPendingIntent)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
