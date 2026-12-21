import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/db_helper.dart';
import '../models.dart';
import 'export_service.dart';
import 'shortcut_service.dart';

class WidgetSyncService {
  static const String keyMonthSpent = 'widget_month_spent';
  static const String keyIncomeText = 'widget_income_line';
  static const String keyForecastText = 'widget_forecast_line';
  static const String keyMonthLabel = 'widget_month_label';
  static const String keyIsOver = 'widget_is_over';
  static const String keyCcDueText = 'widget_cc_due_line';

  static String _formatCompactRupees(double amount) {
    final format = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹ ',
      decimalDigits: 0,
    );
    return format.format(amount.round());
  }

  /// Persists a fresh summary snapshot to SharedPreferences and asks Android to
  /// redraw any pinned PaisaPulse home-screen widgets.
  static Future<void> sync({DateTime? nowOverride}) async {
    try {
      final now = nowOverride ?? DateTime.now();
      final db = DatabaseHelper.instance;
      final expenses = await db.readAllExpenses();
      final categories = await db.readAllCategories();
      final ccExpenses = await db.readAllCreditCardExpenses();
      final monthKey = ExportService.monthKeyFor(now);
      final incomeRecord = await db.readMonthlyIncome(monthKey);

      final spent = expenses.fold<double>(0, (sum, e) => sum + e.amount);
      final daysPassed = now.day < 1 ? 1 : now.day;
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final daysLeft = (daysInMonth - daysPassed).clamp(0, 31);
      final projected = (spent / daysPassed) * daysInMonth;

      var isOver = false;
      String incomeLine;
      String forecastLine;
      if (incomeRecord != null && incomeRecord.amount > 0) {
        final diff = incomeRecord.amount - spent;
        if (diff < 0) {
          isOver = true;
          incomeLine = 'Savings dip ${_formatCompactRupees(-diff)}';
          forecastLine = 'Proj ${_formatCompactRupees(projected)}';
        } else {
          final safePerDay = diff / (daysLeft + 1);
          incomeLine = 'Left ${_formatCompactRupees(diff)}';
          forecastLine =
              'Safe ${_formatCompactRupees(safePerDay)}/d · Proj ${_formatCompactRupees(projected)}';
        }
      } else {
        incomeLine = '${expenses.length} ${expenses.length == 1 ? 'txn' : 'txns'}';
        forecastLine = 'Proj ${_formatCompactRupees(projected)}';
      }

      final dueBills = CreditCardBillSummary.buildUnpaidSummaries(
        categories,
        ccExpenses,
        now: now,
      ).where((b) => b.isDueNow).toList();
      final ccDueTotal =
          dueBills.fold<double>(0, (sum, b) => sum + b.totalAmount);
      final ccDueText = ccDueTotal > 0
          ? 'CC Bill Due: ${_formatCompactRupees(ccDueTotal)}'
          : '';

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(keyMonthSpent, _formatCompactRupees(spent));
      await prefs.setString(keyIncomeText, incomeLine);
      await prefs.setString(keyForecastText, forecastLine);
      await prefs.setString(
        keyMonthLabel,
        DateFormat('MMM yyyy').format(now),
      );
      await prefs.setBool(keyIsOver, isOver);
      await prefs.setString(keyCcDueText, ccDueText);

      try {
        await ShortcutService.channel.invokeMethod<void>('updateGlanceWidget');
      } on MissingPluginException {
        // Unavailable in tests and non-Android targets.
      }
    } catch (_) {}
  }
}
