import 'dart:io';

import 'package:excel/excel.dart' as excel_pkg;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'package:paisa_pulse/database/db_helper.dart';
import 'package:paisa_pulse/main.dart';
import 'package:paisa_pulse/models.dart';
import 'package:paisa_pulse/screens/dashboard_screen.dart';
import 'package:paisa_pulse/screens/trips_screen.dart';
import 'package:paisa_pulse/services/backup_service.dart';
import 'package:paisa_pulse/services/export_service.dart';
import 'package:paisa_pulse/services/widget_sync_service.dart';
import 'package:paisa_pulse/theme.dart';
import 'package:paisa_pulse/widgets/interactive_pie_chart.dart';
import 'package:qr_flutter/qr_flutter.dart';

class FakeDatabaseHelper extends DatabaseHelper {
  FakeDatabaseHelper() : super.forTest();

  int _nextCategoryId = 3;
  int _nextExpenseId = 1;
  int _nextSummaryId = 1;
  int _nextStatId = 1;
  int _nextTripId = 1;
  int _nextTripExpenseId = 1;
  int _nextTripSettlementId = 1;
  int _nextCreditCardExpenseId = 1;

  final List<ExpenseCategory> categories = [
    ExpenseCategory(
      id: 1,
      name: 'Food',
      colorValue: 0xFF00C458,
      iconCodePoint: Icons.restaurant.codePoint,
    ),
    ExpenseCategory(
      id: 2,
      name: 'Transport',
      colorValue: 0xFF8E24AA,
      iconCodePoint: Icons.directions_transit.codePoint,
    ),
  ];

  final List<ExpenseItem> expenses = [];
  final List<ReportSummary> summaries = [];
  final List<CategoryReportStat> categoryStats = [];
  final List<Trip> trips = [];
  final List<TripExpense> tripExpenses = [];
  final List<TripSettlementPayment> tripSettlements = [];
  final Map<String, MonthlyIncome> monthlyIncomes = {};
  final List<CreditCardExpense> creditCardExpenses = [];

  @override
  Future<Database> get database => throw UnimplementedError('Not needed in fake');

  @override
  Future<ExpenseCategory> createCategory(ExpenseCategory category) async {
    final created = ExpenseCategory(
      id: _nextCategoryId++,
      name: category.name,
      colorValue: category.colorValue,
      iconCodePoint: category.iconCodePoint,
      iconFontFamily: category.iconFontFamily,
      monthlyBudget: category.monthlyBudget,
      isCreditCard: category.isCreditCard,
      billingDay: category.billingDay,
    );
    categories.add(created);
    return created;
  }

  @override
  Future<List<ExpenseCategory>> readAllCategories() async {
    return List<ExpenseCategory>.from(categories);
  }

  @override
  Future<int> updateCategory(ExpenseCategory category) async {
    final index = categories.indexWhere((c) => c.id == category.id);
    if (index == -1) return 0;
    categories[index] = category;
    return 1;
  }

  @override
  Future<int> deleteCategory(int id) async {
    final before = categories.length;
    categories.removeWhere((c) => c.id == id);
    return before - categories.length;
  }

  @override
  Future<ExpenseItem> createExpense(ExpenseItem expense) async {
    final created = ExpenseItem(
      id: _nextExpenseId++,
      categoryId: expense.categoryId,
      amount: expense.amount,
      date: expense.date,
      note: expense.note,
    );
    expenses.add(created);
    return created;
  }

  @override
  Future<List<ExpenseItem>> readAllExpenses() async {
    final sorted = List<ExpenseItem>.from(expenses)
      ..sort((a, b) => b.date.compareTo(a.date));
    return sorted;
  }

  @override
  Future<int> updateExpense(ExpenseItem expense) async {
    final index = expenses.indexWhere((e) => e.id == expense.id);
    if (index == -1) return 0;
    expenses[index] = expense;
    return 1;
  }

  @override
  Future<int> deleteExpense(int id) async {
    final before = expenses.length;
    expenses.removeWhere((e) => e.id == id);
    return before - expenses.length;
  }

  @override
  Future<void> saveReportSummary(
    ReportSummary summary,
    List<CategoryReportStat> stats,
  ) async {
    final existingIds = summaries
        .where((s) => s.fileName == summary.fileName)
        .map((s) => s.id)
        .whereType<int>()
        .toSet();
    summaries.removeWhere((s) => s.fileName == summary.fileName);
    categoryStats.removeWhere((st) => existingIds.contains(st.summaryId));

    final summaryId = _nextSummaryId++;
    summaries.add(
      ReportSummary(
        id: summaryId,
        periodKey: summary.periodKey,
        fileName: summary.fileName,
        exportedAt: summary.exportedAt,
        totalAmount: summary.totalAmount,
        transactionCount: summary.transactionCount,
        isAutoMonthly: summary.isAutoMonthly,
      ),
    );
    for (final stat in stats) {
      categoryStats.add(
        CategoryReportStat(
          id: _nextStatId++,
          summaryId: summaryId,
          categoryId: stat.categoryId,
          categoryName: stat.categoryName,
          totalAmount: stat.totalAmount,
          transactionCount: stat.transactionCount,
          avgAmount: stat.avgAmount,
          budgetAmount: stat.budgetAmount,
        ),
      );
    }
  }

  @override
  Future<void> renameReportSummary(String oldFileName, String newFileName) async {
    for (var i = 0; i < summaries.length; i++) {
      final s = summaries[i];
      if (s.fileName == oldFileName) {
        summaries[i] = ReportSummary(
          id: s.id,
          periodKey: s.periodKey,
          fileName: newFileName,
          exportedAt: s.exportedAt,
          totalAmount: s.totalAmount,
          transactionCount: s.transactionCount,
          isAutoMonthly: s.isAutoMonthly,
        );
      }
    }
  }

  @override
  Future<void> deleteReportSummaryByFileName(String fileName) async {
    final ids = summaries
        .where((s) => s.fileName == fileName)
        .map((s) => s.id)
        .whereType<int>()
        .toSet();
    summaries.removeWhere((s) => s.fileName == fileName);
    categoryStats.removeWhere((st) => ids.contains(st.summaryId));
  }

  @override
  Future<List<ReportSummary>> readReportSummaries() async {
    final sorted = List<ReportSummary>.from(summaries)
      ..sort((a, b) => b.exportedAt.compareTo(a.exportedAt));
    return sorted;
  }

  @override
  Future<List<CategoryReportStat>> readAllCategoryStats() async {
    return List<CategoryReportStat>.from(categoryStats);
  }

  @override
  Future<void> updateCategoryBudgets(
    Map<int, double?> budgetsByCategoryId,
  ) async {
    for (var i = 0; i < categories.length; i++) {
      final cat = categories[i];
      if (cat.id != null && budgetsByCategoryId.containsKey(cat.id)) {
        final nextBudget = budgetsByCategoryId[cat.id!];
        categories[i] = nextBudget == null
            ? cat.copyWith(clearMonthlyBudget: true)
            : cat.copyWith(monthlyBudget: nextBudget);
      }
    }
  }

  @override
  Future<List<CategoryBudgetSuggestion>> computeBudgetSuggestions() async {
    return DatabaseHelper.buildBudgetSuggestions(
      categories,
      summaries,
      categoryStats,
    );
  }

  @override
  Future<Trip> createTrip(Trip trip) async {
    final created = trip.copyWith(id: _nextTripId++);
    trips.add(created);
    return created;
  }

  @override
  Future<List<Trip>> readAllTrips() async {
    final sorted = List<Trip>.from(trips)
      ..sort((a, b) => b.startDate.compareTo(a.startDate));
    return sorted;
  }

  @override
  Future<int> updateTrip(Trip trip) async {
    final idx = trips.indexWhere((t) => t.id == trip.id);
    if (idx == -1) return 0;
    trips[idx] = trip;
    return 1;
  }

  @override
  Future<int> deleteTrip(int id) async {
    final before = trips.length;
    trips.removeWhere((t) => t.id == id);
    tripExpenses.removeWhere((e) => e.tripId == id);
    return before - trips.length;
  }

  @override
  Future<TripExpense> createTripExpense(TripExpense expense) async {
    final created = expense.copyWith(id: _nextTripExpenseId++);
    tripExpenses.add(created);
    return created;
  }

  @override
  Future<List<TripExpense>> readTripExpenses(int tripId) async {
    final list = tripExpenses.where((e) => e.tripId == tripId).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  @override
  Future<List<TripExpense>> readAllTripExpenses() async {
    final list = List<TripExpense>.from(tripExpenses)
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  @override
  Future<int> updateTripExpense(TripExpense expense) async {
    final idx = tripExpenses.indexWhere((e) => e.id == expense.id);
    if (idx == -1) return 0;
    tripExpenses[idx] = expense;
    return 1;
  }

  @override
  Future<int> deleteTripExpense(int id) async {
    final before = tripExpenses.length;
    tripExpenses.removeWhere((e) => e.id == id);
    return before - tripExpenses.length;
  }

  @override
  Future<void> updateTripWithParticipantRenames(
    Trip updatedTrip,
    Map<String, String> renames,
  ) async {
    await updateTrip(updatedTrip);
    if (updatedTrip.id == null || renames.isEmpty) return;
    for (var i = 0; i < tripExpenses.length; i++) {
      final exp = tripExpenses[i];
      if (exp.tripId != updatedTrip.id) continue;
      final nextPaidBy = renames[exp.paidBy];
      if (nextPaidBy != null && nextPaidBy != exp.paidBy) {
        tripExpenses[i] = exp.copyWith(paidBy: nextPaidBy);
      }
    }
    for (var i = 0; i < tripSettlements.length; i++) {
      final s = tripSettlements[i];
      if (s.tripId != updatedTrip.id) continue;
      final nextFrom = renames[s.fromMember] ?? s.fromMember;
      final nextTo = renames[s.toMember] ?? s.toMember;
      if (nextFrom != s.fromMember || nextTo != s.toMember) {
        tripSettlements[i] = s.copyWith(fromMember: nextFrom, toMember: nextTo);
      }
    }
  }

  @override
  Future<TripSettlementPayment> createTripSettlement(
    TripSettlementPayment payment,
  ) async {
    final created = payment.copyWith(id: _nextTripSettlementId++);
    tripSettlements.add(created);
    return created;
  }

  @override
  Future<List<TripSettlementPayment>> readTripSettlements(int tripId) async {
    final list = tripSettlements.where((s) => s.tripId == tripId).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  @override
  Future<List<TripSettlementPayment>> readAllTripSettlements() async {
    final list = List<TripSettlementPayment>.from(tripSettlements)
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  @override
  Future<int> deleteTripSettlement(int id) async {
    final before = tripSettlements.length;
    tripSettlements.removeWhere((s) => s.id == id);
    return before - tripSettlements.length;
  }

  @override
  Future<int> markAllPendingTripExpensesSettled(int tripId) async {
    var updatedCount = 0;
    for (var i = 0; i < tripExpenses.length; i++) {
      final exp = tripExpenses[i];
      if (exp.tripId == tripId &&
          exp.splitMode == TripSplitMode.split &&
          !exp.isSettled) {
        tripExpenses[i] = exp.copyWith(isSettled: true);
        updatedCount++;
      }
    }
    return updatedCount;
  }

  @override
  Future<MonthlyIncome?> readMonthlyIncome(String monthKey) async {
    return monthlyIncomes[monthKey];
  }

  @override
  Future<List<MonthlyIncome>> readAllMonthlyIncomes() async {
    final list = monthlyIncomes.values.toList()
      ..sort((a, b) => b.monthKey.compareTo(a.monthKey));
    return list;
  }

  @override
  Future<MonthlyIncome> upsertMonthlyIncome(
    String monthKey,
    double amount,
  ) async {
    final record = MonthlyIncome(
      monthKey: monthKey,
      amount: double.parse(amount.toStringAsFixed(2)),
      updatedAt: DateTime.now(),
    );
    monthlyIncomes[monthKey] = record;
    return record;
  }

  @override
  Future<int> deleteMonthlyIncome(String monthKey) async {
    return monthlyIncomes.remove(monthKey) != null ? 1 : 0;
  }

  @override
  Future<CreditCardExpense> createCreditCardExpense(
    CreditCardExpense expense,
  ) async {
    final created = expense.copyWith(id: _nextCreditCardExpenseId++);
    creditCardExpenses.add(created);
    return created;
  }

  @override
  Future<List<CreditCardExpense>> readAllCreditCardExpenses() async {
    final list = List<CreditCardExpense>.from(creditCardExpenses)
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  @override
  Future<int> updateCreditCardExpense(CreditCardExpense expense) async {
    final idx = creditCardExpenses.indexWhere((e) => e.id == expense.id);
    if (idx == -1) return 0;
    creditCardExpenses[idx] = expense;
    return 1;
  }

  @override
  Future<CreditCardExpense> saveCreditCardExpenseEdit({
    required CreditCardExpense updated,
    required ExpenseCategory category,
    required bool wasPaid,
    DateTime? paidDate,
  }) async {
    final effectivePaidDate = paidDate ?? DateTime.now();
    var nextRecord = updated;
    if (!wasPaid && updated.isPaid) {
      final created = await createExpense(
        ExpenseItem(
          categoryId: updated.categoryId,
          amount: double.parse(updated.amount.toStringAsFixed(2)),
          date: effectivePaidDate,
          note: updated.note.trim().isNotEmpty
              ? updated.note.trim()
              : '${category.name} Paid',
        ),
      );
      nextRecord = updated.copyWith(
        isPaid: true,
        paidExpenseId: created.id,
        paidAt: effectivePaidDate,
      );
    } else if (wasPaid && !updated.isPaid) {
      final prevExpenseId = updated.paidExpenseId;
      nextRecord = updated.copyWith(isPaid: false, clearPaidInfo: true);
      await updateCreditCardExpense(nextRecord);
      if (prevExpenseId != null &&
          !creditCardExpenses.any((e) => e.paidExpenseId == prevExpenseId)) {
        expenses.removeWhere((e) => e.id == prevExpenseId);
      }
      return nextRecord;
    } else if (wasPaid && updated.isPaid && updated.paidExpenseId != null) {
      final linkedCount = creditCardExpenses
          .where((e) => e.paidExpenseId == updated.paidExpenseId)
          .length;
      if (linkedCount <= 1) {
        final expIdx = expenses.indexWhere((e) => e.id == updated.paidExpenseId);
        if (expIdx != -1) {
          expenses[expIdx] = ExpenseItem(
            id: updated.paidExpenseId,
            categoryId: updated.categoryId,
            amount: double.parse(updated.amount.toStringAsFixed(2)),
            date: expenses[expIdx].date,
            note: updated.note.trim().isNotEmpty
                ? updated.note.trim()
                : '${category.name} Paid',
          );
        }
      }
    }
    await updateCreditCardExpense(nextRecord);
    return nextRecord;
  }

  @override
  Future<int> deleteCreditCardExpense(int id) async {
    final before = creditCardExpenses.length;
    creditCardExpenses.removeWhere((e) => e.id == id);
    return before - creditCardExpenses.length;
  }

  @override
  Future<ExpenseItem> payCreditCardBill({
    required ExpenseCategory category,
    required String billingMonthKey,
    required double amount,
    required DateTime paidDate,
    required String note,
  }) async {
    final created = await createExpense(
      ExpenseItem(
        categoryId: category.id!,
        amount: double.parse(amount.toStringAsFixed(2)),
        date: paidDate,
        note: note,
      ),
    );
    for (var i = 0; i < creditCardExpenses.length; i++) {
      final item = creditCardExpenses[i];
      if (item.categoryId == category.id &&
          item.billingMonthKey == billingMonthKey &&
          !item.isPaid) {
        creditCardExpenses[i] = item.copyWith(
          isPaid: true,
          paidExpenseId: created.id,
          paidAt: paidDate,
        );
      }
    }
    return created;
  }

  @override
  Future<void> restoreBackupData({
    required List<ExpenseCategory> categories,
    required List<ExpenseItem> expenses,
    required List<ReportSummary> reportSummaries,
    required List<CategoryReportStat> categoryReportStats,
    required List<Trip> trips,
    required List<TripExpense> tripExpenses,
    List<TripSettlementPayment> tripSettlements = const [],
    List<MonthlyIncome> monthlyIncomes = const [],
    List<CreditCardExpense> creditCardExpenses = const [],
    required bool replaceExisting,
  }) async {
    if (replaceExisting) {
      this.tripSettlements
        ..clear()
        ..addAll(tripSettlements);
      this.creditCardExpenses
        ..clear()
        ..addAll(creditCardExpenses);
      this.monthlyIncomes.clear();
      for (final inc in monthlyIncomes) {
        this.monthlyIncomes[inc.monthKey] = inc;
      }
      this.categories
        ..clear()
        ..addAll(categories);
      this.expenses
        ..clear()
        ..addAll(expenses);
      summaries
        ..clear()
        ..addAll(reportSummaries);
      categoryStats
        ..clear()
        ..addAll(categoryReportStats);
      this.trips
        ..clear()
        ..addAll(trips);
      this.tripExpenses
        ..clear()
        ..addAll(tripExpenses);
      return;
    }

    final catByName = {
      for (final c in this.categories) c.name.trim().toLowerCase(): c,
    };
    final catIdMap = <int, int>{};
    for (final c in categories) {
      final key = c.name.trim().toLowerCase();
      final existing = catByName[key];
      if (existing != null && existing.id != null) {
        if (c.id != null) catIdMap[c.id!] = existing.id!;
      } else {
        final created = await createCategory(c);
        catByName[key] = created;
        if (c.id != null) catIdMap[c.id!] = created.id!;
      }
    }

    final existingSigs = {
      for (final e in this.expenses)
        '${e.categoryId}|${e.amount}|${e.date.toIso8601String()}|${e.note}',
    };
    for (final e in expenses) {
      final mappedCatId = catIdMap[e.categoryId];
      if (mappedCatId == null) continue;
      final sig =
          '$mappedCatId|${e.amount}|${e.date.toIso8601String()}|${e.note}';
      if (existingSigs.add(sig)) {
        await createExpense(
          ExpenseItem(
            categoryId: mappedCatId,
            amount: e.amount,
            date: e.date,
            note: e.note,
          ),
        );
      }
    }

    final existingTripsByKey = {
      for (final t in this.trips)
        '${t.name.trim().toLowerCase()}|${t.startDate.toIso8601String()}|${t.createdAt.toIso8601String()}':
            t,
    };
    final tripIdMap = <int, int>{};
    for (final t in trips) {
      final key =
          '${t.name.trim().toLowerCase()}|${t.startDate.toIso8601String()}|${t.createdAt.toIso8601String()}';
      final existing = existingTripsByKey[key];
      if (existing != null && existing.id != null) {
        if (t.id != null) tripIdMap[t.id!] = existing.id!;
      } else {
        final created = await createTrip(t.copyWith(clearSettledExpenseId: true));
        if (t.id != null) tripIdMap[t.id!] = created.id!;
      }
    }

    final tripExpSigs = {
      for (final te in this.tripExpenses)
        '${te.tripId}|${te.categoryId}|${te.amount}|${te.date.toIso8601String()}|${te.note}|${te.splitMode.name}|${te.paidBy}|${te.isSettled}',
    };
    for (final te in tripExpenses) {
      final mappedTripId = tripIdMap[te.tripId];
      final mappedCatId = catIdMap[te.categoryId];
      if (mappedTripId == null || mappedCatId == null) continue;
      final sig =
          '$mappedTripId|$mappedCatId|${te.amount}|${te.date.toIso8601String()}|${te.note}|${te.splitMode.name}|${te.paidBy}|${te.isSettled}';
      if (tripExpSigs.add(sig)) {
        await createTripExpense(
          TripExpense(
            tripId: mappedTripId,
            categoryId: mappedCatId,
            amount: te.amount,
            date: te.date,
            note: te.note,
            splitMode: te.splitMode,
            paidBy: te.paidBy,
            isSettled: te.isSettled,
          ),
        );
      }
    }

    for (final inc in monthlyIncomes) {
      this.monthlyIncomes.putIfAbsent(inc.monthKey, () => inc);
    }

    final settleSigs = {
      for (final s in this.tripSettlements)
        '${s.tripId}|${s.fromMember}|${s.toMember}|${s.amount}|${s.date.toIso8601String()}',
    };
    for (final s in tripSettlements) {
      final mappedTripId = tripIdMap[s.tripId];
      if (mappedTripId == null) continue;
      final sig =
          '$mappedTripId|${s.fromMember}|${s.toMember}|${s.amount}|${s.date.toIso8601String()}';
      if (settleSigs.add(sig)) {
        await createTripSettlement(
          TripSettlementPayment(
            tripId: mappedTripId,
            fromMember: s.fromMember,
            toMember: s.toMember,
            amount: s.amount,
            date: s.date,
            note: s.note,
          ),
        );
      }
    }

    final ccSigs = {
      for (final c in this.creditCardExpenses)
        '${c.categoryId}|${c.amount}|${c.date.toIso8601String()}|${c.note}|${c.billingMonthKey}|${c.isPaid}',
    };
    for (final c in creditCardExpenses) {
      final mappedCatId = catIdMap[c.categoryId];
      if (mappedCatId == null) continue;
      final sig =
          '$mappedCatId|${c.amount}|${c.date.toIso8601String()}|${c.note}|${c.billingMonthKey}|${c.isPaid}';
      if (ccSigs.add(sig)) {
        await createCreditCardExpense(
          c.copyWith(categoryId: mappedCatId, clearPaidInfo: true),
        );
      }
    }
  }

  @override
  Future<void> close() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeDatabaseHelper fakeDb;

  setUp(() {
    AppTheme.useGoogleFonts = false;
    DashboardScreen.suppressAutoIncomeDialogInTests = true;
    fakeDb = FakeDatabaseHelper();
    DatabaseHelper.testInstance = fakeDb;
    SharedPreferences.setMockInitialValues({});

    const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      return '.';
    });

    const quickActionsChannel = MethodChannel('plugins.flutter.io/quick_actions');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(quickActionsChannel, (call) async {
      return null;
    });

    const shortcutChannel = MethodChannel('com.example.paisa_pulse/shortcuts');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(shortcutChannel, (call) async {
      return null;
    });

    const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(shareChannel, (call) async {
      return 'dev.fluttercommunity.plus/share/success';
    });

    const backupChannel = MethodChannel('com.example.paisa_pulse/backup');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(backupChannel, (call) async {
      return null;
    });
  });

  tearDown(() {
    AppTheme.useGoogleFonts = true;
    themeNotifier.value = ThemeMode.dark;
    DashboardScreen.suppressAutoIncomeDialogInTests = false;
    DatabaseHelper.testInstance = null;
  });

  test('ExpenseCategory and ExpenseItem map round-trip', () {
    final cat = ExpenseCategory(
      id: 10,
      name: 'Books',
      colorValue: 0xFF1E88E5,
      iconCodePoint: Icons.menu_book.codePoint,
      monthlyBudget: 1500.0,
    );
    final decodedCat = ExpenseCategory.fromMap(cat.toMap());
    expect(decodedCat.id, 10);
    expect(decodedCat.name, 'Books');
    expect(decodedCat.colorValue, 0xFF1E88E5);
    expect(decodedCat.monthlyBudget, 1500.0);

    final now = DateTime(2026, 5, 17);
    final exp = ExpenseItem(
      id: 5,
      categoryId: 10,
      amount: 499.0,
      date: now,
      note: 'Flutter book',
    );
    final decodedExp = ExpenseItem.fromMap(exp.toMap());
    expect(decodedExp.id, 5);
    expect(decodedExp.categoryId, 10);
    expect(decodedExp.amount, 499.0);
    expect(decodedExp.date, now);
    expect(decodedExp.note, 'Flutter book');
  });

  test('ExpenseCategory.availableIcons provides expanded unique const icons', () {
    expect(ExpenseCategory.availableIcons.length, greaterThanOrEqualTo(55));
    expect(ExpenseCategory.availableIcons, containsAll([
      Icons.build,
      Icons.handyman,
      Icons.smoking_rooms,
      Icons.sports_bar,
    ]));
    final seenCodePoints = <int>{};
    for (final icon in ExpenseCategory.availableIcons) {
      expect(seenCodePoints.add(icon.codePoint), isTrue);
      final category = ExpenseCategory(
        name: 'Test',
        colorValue: 0xFF00C458,
        iconCodePoint: icon.codePoint,
      );
      expect(category.icon, icon);
    }
  });

  test('ExportService sanitizes filenames and parses Excel bytes for dashboard visuals', () {
    expect(ExportService.sanitizeFileStem('  Oct: 2026 / Report.xlsx  '), 'Oct_2026_Report');

    final book = excel_pkg.Excel.createExcel();
    final sheet = book['Expenses'];
    book.setDefaultSheet('Expenses');
    if (book.sheets.containsKey('Sheet1')) {
      book.delete('Sheet1');
    }

    sheet.appendRow([
      excel_pkg.TextCellValue('ID'),
      excel_pkg.TextCellValue('Category'),
      excel_pkg.TextCellValue('Amount'),
      excel_pkg.TextCellValue('Date'),
      excel_pkg.TextCellValue('Note'),
    ]);
    sheet.appendRow([
      excel_pkg.IntCellValue(1),
      excel_pkg.TextCellValue('Food'),
      excel_pkg.DoubleCellValue(1200),
      excel_pkg.TextCellValue('2026-10-31T19:00:00.000'),
      excel_pkg.TextCellValue('Dinner'),
    ]);
    sheet.appendRow([
      excel_pkg.IntCellValue(2),
      excel_pkg.TextCellValue('ArchivedTravel'),
      excel_pkg.DoubleCellValue(800),
      excel_pkg.TextCellValue('2026-10-15T10:00:00.000'),
      excel_pkg.TextCellValue('Train ticket'),
    ]);

    final savedBytes = book.save()!;
    final parsed = ExportService.parseExcelBytes(
      Uint8List.fromList(savedBytes),
      fakeDb.categories,
    );

    expect(parsed, isNotNull);
    expect(parsed!.rowCount, 2);
    expect(parsed.totalAmount, 2000);
    expect(parsed.expenses.first.note, 'Dinner');
    expect(parsed.categories.any((c) => c.name == 'ArchivedTravel'), isTrue);
    expect(parsed.categoryTotals[1], 1200);
  });

  test('ExportService saves edited report items back to Excel and re-parses cleanly', () async {
    final tempDir = await Directory.systemTemp.createTemp('paisa_pulse_export_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final filePath = p.join(tempDir.path, 'expenses_export_2026_10.xlsx');
    final archivedCat = ExpenseCategory(
      id: -1,
      name: 'ArchivedTravel',
      colorValue: 0xFF1E88E5,
      iconCodePoint: Icons.category.codePoint,
    );
    final initialBytes = ExportService.buildExcelBytesFromItems(
      [
        ExpenseItem(
          id: 10,
          categoryId: 1,
          amount: 1200,
          date: DateTime(2026, 10, 12),
          note: 'Lunch',
        ),
        ExpenseItem(
          id: 11,
          categoryId: -1,
          amount: 800,
          date: DateTime(2026, 10, 15),
          note: 'Cab',
          category: archivedCat,
        ),
      ],
      [...fakeDb.categories, archivedCat],
    )!;
    await File(filePath).writeAsBytes(initialBytes, flush: true);

    final loaded = await ExportService.loadExportedReport(filePath, fakeDb.categories);
    expect(loaded, isNotNull);
    expect(loaded!.rowCount, 2);

    // Edit existing item, drop the other, and add a newly forgotten item without an ID
    final keptItem = loaded.expenses.firstWhere((e) => e.note == 'Cab');
    final editedItem = ExpenseItem(
      id: keptItem.id,
      categoryId: keptItem.categoryId,
      amount: 950,
      date: keptItem.date,
      note: 'Airport cab',
      category: keptItem.category,
    );
    final addedItem = ExpenseItem(
      categoryId: 2,
      amount: 350,
      date: DateTime(2026, 10, 20),
      note: 'Metro card',
    );

    final saved = await ExportService.saveExportedReport(
      filePath,
      [editedItem, addedItem],
      loaded.categories,
      fakeDb.categories,
    );

    expect(saved.rowCount, 2);
    expect(saved.totalAmount, 1300);
    expect(saved.expenses.any((e) => e.note == 'Airport cab' && e.amount == 950), isTrue);
    expect(saved.expenses.any((e) => e.note == 'Metro card' && (e.id ?? 0) > 11), isTrue);
    expect(saved.expenses.any((e) => e.note == 'Lunch'), isFalse);

    final reloaded = await ExportService.loadExportedReport(filePath, fakeDb.categories);
    expect(reloaded!.totalAmount, 1300);
    expect(reloaded.rowCount, 2);
  });

  test('ExportService writes Category Summary sheet with budgets and computes multi-month budget suggestions', () async {
    final foodWithBudget = fakeDb.categories.first.copyWith(monthlyBudget: 2000);
    final transportWithBudget = fakeDb.categories[1].copyWith(monthlyBudget: 1000);
    final cats = [foodWithBudget, transportWithBudget];

    final bytes = ExportService.buildExcelBytesFromItems(
      [
        ExpenseItem(
          id: 1,
          categoryId: 1,
          amount: 1200,
          date: DateTime(2026, 11, 5),
          note: 'Lunch',
        ),
        ExpenseItem(
          id: 2,
          categoryId: 1,
          amount: 1000,
          date: DateTime(2026, 11, 15),
          note: 'Dinner',
        ),
      ],
      cats,
    )!;

    final workbook = excel_pkg.Excel.decodeBytes(bytes);
    expect(workbook.tables.containsKey('Expenses'), isTrue);
    expect(workbook.tables.containsKey('Category Summary'), isTrue);

    final summarySheet = workbook.tables['Category Summary']!;
    expect(summarySheet.rows.first.map((c) => c?.value?.toString()).toList(), [
      'Category',
      'Total Spent',
      'Transactions',
      'Avg per Transaction',
      'Monthly Budget',
      'Status',
    ]);

    final foodRow = summarySheet.rows.firstWhere(
      (r) => r.isNotEmpty && r[0]?.value?.toString() == 'Food',
    );
    expect(double.parse(foodRow[1]!.value.toString()), 2200);
    expect(int.parse(foodRow[2]!.value.toString()), 2);
    expect(double.parse(foodRow[3]!.value.toString()), 1100);
    expect(double.parse(foodRow[4]!.value.toString()), 2000);
    expect(foodRow[5]?.value.toString(), 'Over Budget');

    // Parse back using categories without live budgets -> restores sheet budget
    final parsed = ExportService.parseExcelBytes(
      Uint8List.fromList(bytes),
      fakeDb.categories,
    );
    expect(parsed!.categories.firstWhere((c) => c.name == 'Food').monthlyBudget, 2000);

    // Multi-month suggestions via FakeDatabaseHelper
    await fakeDb.saveReportSummary(
      ReportSummary(
        periodKey: '2026-10',
        fileName: 'expenses_export_2026_10.xlsx',
        exportedAt: DateTime(2026, 11, 1),
        totalAmount: 1800,
        transactionCount: 2,
        isAutoMonthly: true,
      ),
      [
        const CategoryReportStat(
          summaryId: 0,
          categoryId: 1,
          categoryName: 'Food',
          totalAmount: 1800,
          transactionCount: 2,
          avgAmount: 900,
          budgetAmount: 2000,
        ),
      ],
    );
    await fakeDb.saveReportSummary(
      ReportSummary(
        periodKey: '2026-11',
        fileName: 'expenses_export_2026_11.xlsx',
        exportedAt: DateTime(2026, 12, 1),
        totalAmount: 2200,
        transactionCount: 2,
        isAutoMonthly: true,
      ),
      [
        const CategoryReportStat(
          summaryId: 0,
          categoryId: 1,
          categoryName: 'Food',
          totalAmount: 2200,
          transactionCount: 2,
          avgAmount: 1100,
          budgetAmount: 2000,
        ),
      ],
    );

    final suggestions = await fakeDb.computeBudgetSuggestions();
    final foodSuggestion =
        suggestions.firstWhere((s) => s.category.name == 'Food');
    expect(foodSuggestion.monthsCount, 2);
    expect(foodSuggestion.historicalAvgMonthlySpend, 2000);
    expect(foodSuggestion.lastMonthSpend, 2200);
    expect(foodSuggestion.suggestedBudget, 2000);
  });

  testWidgets('Dashboard monthly budget review suggests multi-month averages and saves edits',
      (WidgetTester tester) async {
    await fakeDb.saveReportSummary(
      ReportSummary(
        periodKey: '2026-10',
        fileName: 'expenses_export_2026_10.xlsx',
        exportedAt: DateTime(2026, 11, 1),
        totalAmount: 1400,
        transactionCount: 2,
        isAutoMonthly: true,
      ),
      [
        const CategoryReportStat(
          summaryId: 0,
          categoryId: 1,
          categoryName: 'Food',
          totalAmount: 1400,
          transactionCount: 2,
          avgAmount: 700,
        ),
      ],
    );
    await fakeDb.saveReportSummary(
      ReportSummary(
        periodKey: '2026-11',
        fileName: 'expenses_export_2026_11.xlsx',
        exportedAt: DateTime(2026, 12, 1),
        totalAmount: 1800,
        transactionCount: 3,
        isAutoMonthly: true,
      ),
      [
        const CategoryReportStat(
          summaryId: 0,
          categoryId: 1,
          categoryName: 'Food',
          totalAmount: 1800,
          transactionCount: 3,
          avgAmount: 600,
        ),
      ],
    );

    SharedPreferences.setMockInitialValues({
      ExportService.pendingBudgetReviewKey: '2026-12',
    });

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('New Month · Review Suggested Budgets'), findsOneWidget);
    await tester.tap(find.text('Review Budgets'));
    await tester.pumpAndSettle();

    expect(find.text('Suggested Monthly Budgets'), findsOneWidget);
    expect(find.text('1600'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '1750');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save Budgets'));
    await tester.pumpAndSettle();

    expect(fakeDb.categories.first.monthlyBudget, 1750);
    expect(find.text('New Month · Review Suggested Budgets'), findsNothing);
  });

  testWidgets('Dashboard report editor adds, edits, and removes records in .xlsx report',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('paisa_pulse_widget_report_');
    const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      return tempDir.path;
    });
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final reportPath = p.join(tempDir.path, 'expenses_export_2026_10.xlsx');
    final initialBytes = ExportService.buildExcelBytesFromItems(
      [
        ExpenseItem(
          id: 1,
          categoryId: 1,
          amount: 1000,
          date: DateTime(2026, 10, 10),
          note: 'Groceries',
        ),
      ],
      fakeDb.categories,
    )!;
    File(reportPath).writeAsBytesSync(initialBytes, flush: true);

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();

    // Open the exported report
    await tester.ensureVisible(find.text('expenses_export_2026_10.xlsx'));
    await tester.tap(find.text('expenses_export_2026_10.xlsx'));
    await tester.pumpAndSettle();

    expect(find.text('Viewing Exported Report'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('₹ 1,000'), findsWidgets);

    // Add a forgotten record
    await tester.ensureVisible(find.text('Add Record'));
    await tester.tap(find.text('Add Record'));
    await tester.pumpAndSettle();

    final addFields = find.byType(TextField);
    await tester.enterText(addFields.at(0), '500');
    await tester.enterText(addFields.at(1), 'Coffee beans');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Coffee beans'), findsOneWidget);
    expect(find.text('₹ 1,500'), findsWidgets);

    // Edit the Groceries record specifically
    final groceriesRow = find.ancestor(
      of: find.text('Groceries'),
      matching: find.byType(Container),
    ).first;
    final editGroceriesBtn = find.descendant(
      of: groceriesRow,
      matching: find.byTooltip('Edit record'),
    );
    await tester.ensureVisible(editGroceriesBtn);
    await tester.tap(editGroceriesBtn);
    await tester.pumpAndSettle();

    final editFields = find.byType(TextField);
    await tester.enterText(editFields.at(0), '1200');
    await tester.enterText(editFields.at(1), 'Weekly groceries');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Weekly groceries'), findsOneWidget);
    expect(find.text('₹ 1,700'), findsWidgets);

    // Delete the Coffee beans record specifically
    final coffeeRow = find.ancestor(
      of: find.text('Coffee beans'),
      matching: find.byType(Container),
    ).first;
    final deleteCoffeeBtn = find.descendant(
      of: coffeeRow,
      matching: find.byTooltip('Delete record'),
    );
    await tester.ensureVisible(deleteCoffeeBtn);
    await tester.tap(deleteCoffeeBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Coffee beans'), findsNothing);
    expect(find.text('₹ 1,200'), findsWidgets);

    // Confirm sharing invokes share_plus with the .xlsx file
    MethodCall? capturedShareCall;
    const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(shareChannel, (call) async {
      capturedShareCall = call;
      return 'dev.fluttercommunity.plus/share/success';
    });

    await tester.ensureVisible(find.text('Share .xlsx'));
    await tester.tap(find.text('Share .xlsx'));
    await tester.pumpAndSettle();

    expect(capturedShareCall?.method, 'share');
    final shareArgs = Map<String, dynamic>.from(capturedShareCall!.arguments as Map);
    expect(shareArgs['paths'], [reportPath]);
    expect(shareArgs['subject'], 'expenses_export_2026_10.xlsx');

    // Confirm persistence on disk and isolation from live DB
    final persisted = await ExportService.loadExportedReport(reportPath, fakeDb.categories);
    expect(persisted!.rowCount, 1);
    expect(persisted.totalAmount, 1200);
    expect(persisted.expenses.single.note, 'Weekly groceries');
    expect(fakeDb.expenses, isEmpty);
  });

  testWidgets('Category creation, expense CRUD, deletion failsafe, and dashboard sync',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Dashboard starts empty
    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('No expenses yet'), findsOneWidget);

    Finder navTab(String label) => find.descendant(
          of: find.byType(BottomNavigationBar),
          matching: find.text(label),
        );

    // 1. Navigate to Categories tab and add a new category
    await tester.tap(navTab('Categories'));
    await tester.pumpAndSettle();

    expect(find.text('Food'), findsOneWidget);
    await tester.tap(find.text('Add Category'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'Coffee');
    await tester.enterText(find.byType(TextField).at(1), '200');
    final addCategoryBtn = find.widgetWithText(ElevatedButton, 'Add Category');
    await tester.ensureVisible(addCategoryBtn);
    await tester.tap(addCategoryBtn);
    await tester.pumpAndSettle();

    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text('0 Transactions'), findsNWidgets(3));
    expect(find.text('₹ 0 / ₹ 200'), findsOneWidget);

    // 2. Navigate to Expenses tab and add an expense using the new category
    await tester.tap(navTab('Expenses'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // Verify new category 'Coffee' is available in dropdown without restart
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    expect(find.text('Coffee'), findsWidgets);
    await tester.tap(find.text('Coffee').last);
    await tester.pumpAndSettle();

    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), '250');
    await tester.enterText(textFields.at(1), 'Morning brew');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save Expense'));
    await tester.pumpAndSettle();

    expect(find.text('Morning brew'), findsOneWidget);
    expect(find.text('₹ 250'), findsWidgets);

    // 3. Edit the expense and verify updated amount and note
    await tester.tap(find.byIcon(Icons.edit).last);
    await tester.pumpAndSettle();

    final editFields = find.byType(TextField);
    await tester.enterText(editFields.at(0), '300');
    await tester.enterText(editFields.at(1), 'Iced latte');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Iced latte'), findsOneWidget);
    expect(find.text('₹ 300'), findsWidgets);

    // 4. Verify Dashboard reflects the expense on Glance, and over-budget alert & Pie / Bar / Trend charts on Summary
    await tester.tap(navTab('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Iced latte'), findsOneWidget);

    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.byType(PieChart), findsOneWidget);

    await tester.tap(find.text('Bar'));
    await tester.pumpAndSettle();
    expect(find.byType(BarChart), findsOneWidget);
    expect(find.byType(PieChart), findsNothing);

    await tester.tap(find.text('Trend'));
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsOneWidget);
    expect(find.byType(BarChart), findsNothing);

    await tester.tap(find.text('Pie'));
    await tester.pumpAndSettle();
    expect(find.byType(PieChart), findsOneWidget);

    // 5. Try deleting 'Coffee' category while used in an expense -> blocked by failsafe (and shows over-budget alert)
    await tester.tap(navTab('Categories'));
    await tester.pumpAndSettle();
    expect(find.text('1 Transaction'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();
    expect(
      find.text('Cannot delete category because it is used in existing expenses.'),
      findsOneWidget,
    );
    expect(find.text('Coffee'), findsOneWidget);

    // 6. Delete the expense on Expenses tab
    await tester.tap(navTab('Expenses'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    expect(find.text('No expenses found'), findsOneWidget);
    expect(find.text('₹ 0'), findsOneWidget);

    // 7. Now deleting 'Coffee' category succeeds
    await tester.tap(navTab('Categories'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();

    expect(find.text('Coffee'), findsNothing);
  });

  test('TripBreakdown 3-way split math and BackupService replace & merge restore', () async {
    final trip = Trip(
      id: 1,
      name: 'Goa 2026',
      peopleCount: 4,
      startDate: DateTime(2026, 12, 1),
    );
    final items = [
      TripExpense(
        id: 1,
        tripId: 1,
        categoryId: 1,
        amount: 1200,
        date: DateTime(2026, 12, 1),
        note: 'Dinner',
        splitMode: TripSplitMode.split,
      ),
      TripExpense(
        id: 2,
        tripId: 1,
        categoryId: 2,
        amount: 400,
        date: DateTime(2026, 12, 1),
        note: 'Scooter',
        splitMode: TripSplitMode.split,
      ),
      TripExpense(
        id: 3,
        tripId: 1,
        categoryId: 2,
        amount: 3000,
        date: DateTime(2026, 12, 2),
        note: 'Solo flight',
        splitMode: TripSplitMode.personal,
      ),
      TripExpense(
        id: 4,
        tripId: 1,
        categoryId: 1,
        amount: 10000,
        date: DateTime(2026, 12, 2),
        note: 'Paid by friend',
        splitMode: TripSplitMode.excluded,
      ),
    ];

    final breakdown = TripBreakdown.compute(trip, items);
    expect(breakdown.totalSpent, 14600);
    expect(breakdown.sharedTotal, 1600);
    expect(breakdown.personalTotal, 3000);
    expect(breakdown.excludedTotal, 10000);
    // (1600 / 4) + 3000 = 3400
    expect(breakdown.yourShare, 3400);

    // Backup & Restore round-trip (replace & merge)
    final tempDir = Directory.systemTemp.createTempSync('paisa_pulse_backup_test_');
    const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async => tempDir.path);
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    await fakeDb.createCategory(
      ExpenseCategory(
        name: 'Camping',
        colorValue: 0xFF00ACC1,
        iconCodePoint: Icons.bolt.codePoint,
      ),
    );
    await fakeDb.createExpense(
      ExpenseItem(
        categoryId: 1,
        amount: 550,
        date: DateTime(2026, 12, 5),
        note: 'Backup meal',
      ),
    );
    await fakeDb.createTrip(trip);
    await fakeDb.createTripExpense(items.first);

    final backupJson = await BackupService.buildBackupJson(includeXlsxFiles: false);
    final parsed = BackupService.parseAndValidateBackup(backupJson);
    expect(parsed.categories.length, 3);
    expect(parsed.expenses.length, 1);
    expect(parsed.trips.length, 1);
    expect(parsed.tripExpenses.length, 1);

    // Replace into wiped DB
    fakeDb.categories.clear();
    fakeDb.expenses.clear();
    fakeDb.trips.clear();
    fakeDb.tripExpenses.clear();
    await BackupService.restoreBackup(parsed, mode: BackupRestoreMode.replace);
    expect(fakeDb.categories.length, 3);
    expect(fakeDb.expenses.single.note, 'Backup meal');
    expect(fakeDb.trips.single.name, 'Goa 2026');

    // Merge avoids duplicating existing expense/trip and adds new local-only items
    await fakeDb.createExpense(
      ExpenseItem(
        categoryId: 2,
        amount: 220,
        date: DateTime(2026, 12, 6),
        note: 'Local metro',
      ),
    );
    await BackupService.restoreBackup(parsed, mode: BackupRestoreMode.merge);
    expect(fakeDb.expenses.length, 2);
    expect(fakeDb.trips.length, 1);
    expect(fakeDb.tripExpenses.length, 1);
  });

  testWidgets('Trips tab creates trip, splits 3-way expenses, and posts share as Trip category',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    Finder navTab(String label) => find.descendant(
          of: find.byType(BottomNavigationBar),
          matching: find.text(label),
        );

    await tester.tap(navTab('Trips'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New Trip'));
    await tester.pumpAndSettle();

    final tripFields = find.byType(TextField);
    await tester.enterText(tripFields.at(0), 'Manali');
    await tester.enterText(tripFields.at(1), '4');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Manali'), findsOneWidget);
    await tester.tap(find.text('Manali'));
    await tester.pumpAndSettle();

    // Add a Split expense (1000 / 4 = 250)
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final splitFields = find.byType(TextField);
    await tester.enterText(splitFields.at(0), '1000');
    await tester.enterText(splitFields.at(1), 'Hotel');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    // Add a Personal (100%) expense (500)
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final personalFields = find.byType(TextField);
    await tester.enterText(personalFields.at(0), '500');
    await tester.enterText(personalFields.at(1), 'Souvenirs');
    await tester.tap(find.text('Personal (100%)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    // Add an Excluded expense (2000)
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final excludedFields = find.byType(TextField);
    await tester.enterText(excludedFields.at(0), '2000');
    await tester.enterText(excludedFields.at(1), 'Friend paid cab');
    await tester.tap(find.text('Excluded'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    // Share = (1000 / 4) + 500 = 750; main expenses still empty before posting
    expect(find.text('₹ 750'), findsWidgets);
    expect(fakeDb.expenses, isEmpty);

    // Inline people stepper adjusts share live (4 -> 5 => 1000/5 + 500 = 700, then back to 4)
    await tester.tap(find.byTooltip('Increase people'));
    await tester.pumpAndSettle();
    expect(find.text('5 people'), findsOneWidget);
    expect(find.text('₹ 700'), findsWidgets);

    await tester.tap(find.byTooltip('Decrease people'));
    await tester.pumpAndSettle();
    expect(find.text('4 people'), findsOneWidget);
    expect(find.text('₹ 750'), findsWidgets);

    // Breakdown tab switches cleanly between Pie and Bar
    await tester.tap(find.text('Breakdown'));
    await tester.pumpAndSettle();
    expect(find.byType(PieChart), findsOneWidget);
    await tester.tap(find.text('Bar'));
    await tester.pumpAndSettle();
    expect(find.byType(BarChart), findsOneWidget);
    await tester.tap(find.text('Transactions (3)'));
    await tester.pumpAndSettle();

    // Post share to main Expenses under "Trip" category
    await tester.tap(find.text('Post Share to Main Expenses'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Post Expense'));
    await tester.pumpAndSettle();

    expect(fakeDb.expenses.length, 1);
    expect(fakeDb.expenses.single.amount, 750);
    expect(fakeDb.categories.any((c) => c.name == 'Trip'), isTrue);
  });

  testWidgets('Trip shortcuts pin per-trip/general shortcuts and launch into Add Trip Expense',
      (WidgetTester tester) async {
    final trip = await fakeDb.createTrip(
      Trip(
        name: 'Goa 2026',
        peopleCount: 3,
        startDate: DateTime(2026, 12, 10),
      ),
    );

    final calls = <MethodCall>[];
    const shortcutChannel = MethodChannel('com.example.paisa_pulse/shortcuts');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(shortcutChannel, (call) async {
      calls.add(call);
      if (call.method == 'getInitialShortcutPayload') {
        return {'action': 'add_trip_expense', 'tripId': trip.id};
      }
      if (call.method == 'pinAddTripExpenseShortcut') {
        return true;
      }
      return null;
    });

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Cold-start deep link opened Goa 2026 and popped Add Trip Expense directly
    expect(find.text('Add Trip Expense'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(find.text('Goa 2026'), findsOneWidget);

    // Pin per-trip shortcut from TripDetailScreen
    await tester.tap(find.byTooltip('Pin Shortcut for This Trip'));
    await tester.pumpAndSettle();
    final perTripPin = calls.lastWhere((c) => c.method == 'pinAddTripExpenseShortcut');
    final args = Map<String, dynamic>.from(perTripPin.arguments as Map);
    expect(args['tripId'], trip.id);
    expect(args['tripName'], 'Goa 2026');

    // Navigate back to Trips tab and pin general Trip Expense shortcut
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pin Trip Expense Shortcut'));
    await tester.pumpAndSettle();
    final generalPin = calls.last;
    expect(generalPin.method, 'pinAddTripExpenseShortcut');
    expect(Map<String, dynamic>.from(generalPin.arguments as Map), isEmpty);
  });

  test('TripBreakdown tracks paidBy, settled vs pending pool, and net settlements accurately', () async {
    final trip = Trip(
      id: 1,
      name: 'Villa Goa',
      peopleCount: 4,
      participants: const ['Me', 'Rahul', 'Aman', 'Neha'],
      startDate: DateTime(2026, 12, 20),
    );
    final items = [
      TripExpense(
        id: 1,
        tripId: 1,
        categoryId: 1,
        amount: 40000,
        date: DateTime(2026, 12, 1),
        note: 'Prebooked Villa',
        splitMode: TripSplitMode.split,
        paidBy: 'Rahul',
        isSettled: true,
      ),
      TripExpense(
        id: 2,
        tripId: 1,
        categoryId: 2,
        amount: 2000,
        date: DateTime(2026, 12, 20),
        note: 'Cab',
        splitMode: TripSplitMode.split,
        paidBy: 'Me',
        isSettled: false,
      ),
      TripExpense(
        id: 3,
        tripId: 1,
        categoryId: 1,
        amount: 4000,
        date: DateTime(2026, 12, 20),
        note: 'Dinner',
        splitMode: TripSplitMode.split,
        paidBy: 'Aman',
        isSettled: false,
      ),
      TripExpense(
        id: 4,
        tripId: 1,
        categoryId: 1,
        amount: 500,
        date: DateTime(2026, 12, 20),
        note: 'My coffee',
        splitMode: TripSplitMode.personal,
      ),
      TripExpense(
        id: 5,
        tripId: 1,
        categoryId: 2,
        amount: 1000,
        date: DateTime(2026, 12, 20),
        note: 'Excluded ticket',
        splitMode: TripSplitMode.excluded,
        paidBy: 'Rahul',
      ),
    ];

    final breakdown = TripBreakdown.compute(trip, items);
    expect(breakdown.totalSpent, 47500);
    expect(breakdown.sharedTotal, 46000);
    expect(breakdown.settledSharedTotal, 40000);
    expect(breakdown.pendingSharedTotal, 6000);
    expect(breakdown.yourShare, 12000); // 46000/4 + 500

    final byName = {
      for (final s in breakdown.participantSummaries) s.name: s,
    };
    expect(byName['Rahul']!.paidSharedSettled, 40000);
    expect(byName['Rahul']!.paidSharedPending, 0);
    expect(byName['Rahul']!.netPendingBalance, closeTo(-1500, 0.01));
    expect(byName['Aman']!.netPendingBalance, closeTo(2500, 0.01));
    expect(byName['Me']!.paidPersonal, 500);
    expect(byName['Me']!.netPendingBalance, closeTo(500, 0.01));
    expect(byName['Neha']!.netPendingBalance, closeTo(-1500, 0.01));

    // Only unsettled Cab (2000) + Dinner (4000) appear in pending transfers
    final totalTransferred = breakdown.pendingTransfers.fold<double>(
      0,
      (sum, t) => sum + t.amount,
    );
    expect(totalTransferred, closeTo(3000, 0.01));
    expect(
      breakdown.pendingTransfers.any((t) => t.to == 'Aman'),
      isTrue,
    );

    // Backup preserves participants, paidBy, and isSettled
    await fakeDb.createTrip(trip);
    for (final item in items) {
      await fakeDb.createTripExpense(item);
    }
    final rawBackup = await BackupService.buildBackupJson(includeXlsxFiles: false);
    final parsed = BackupService.parseAndValidateBackup(rawBackup);
    expect(parsed.trips.single.participants, ['Me', 'Rahul', 'Aman', 'Neha']);
    expect(parsed.tripExpenses.firstWhere((e) => e.note == 'Prebooked Villa').paidBy, 'Rahul');
    expect(parsed.tripExpenses.firstWhere((e) => e.note == 'Prebooked Villa').isSettled, isTrue);
    expect(parsed.tripExpenses.firstWhere((e) => e.note == 'Cab').isSettled, isFalse);
  });

  testWidgets('Trip Balances dashboard tracks who paid, toggles settled, and settles all pending',
      (WidgetTester tester) async {
    final createdTrip = await fakeDb.createTrip(
      Trip(
        name: 'Konkan Villa',
        peopleCount: 3,
        participants: const ['Me', 'Rahul', 'Aman'],
        startDate: DateTime(2026, 12, 15),
      ),
    );
    await fakeDb.createTripExpense(
      TripExpense(
        tripId: createdTrip.id!,
        categoryId: 1,
        amount: 30000,
        date: DateTime(2026, 12, 10),
        note: 'Prebooked Villa',
        splitMode: TripSplitMode.split,
        paidBy: 'Rahul',
        isSettled: true,
      ),
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('Trips'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Konkan Villa'));
    await tester.pumpAndSettle();

    // Add a pending Split expense paid by Aman
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '3000');
    await tester.enterText(fields.at(1), 'Seafood Dinner');
    await tester.tap(find.text('Aman').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    // Switch to Balances tab and verify totals + transfers
    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();

    expect(find.text('Who Paid How Much'), findsOneWidget);
    expect(find.text('₹ 33,000'), findsOneWidget); // Trip Total
    expect(find.text('₹ 30,000'), findsWidgets); // Settled Split + Rahul paid
    expect(find.text('₹ 3,000'), findsWidgets); // Pending Pool + Aman paid
    expect(find.text('Gets ₹ 2,000'), findsOneWidget); // Aman
    expect(find.text('Owes ₹ 1,000'), findsNWidgets(2)); // Me & Rahul

    // Toggle Seafood Dinner settled directly on Transactions tab
    await tester.tap(find.text('Transactions (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pending'));
    await tester.pumpAndSettle();

    expect(find.text('Splits Settled'), findsOneWidget);
    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();
    expect(find.text('All split expenses are marked settled.'), findsOneWidget);

    // Toggle back to Pending and verify "Settle All" works
    await tester.tap(find.text('Transactions (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settled').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Settle All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settle All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark All Settled'));
    await tester.pumpAndSettle();
    expect(find.text('All split expenses are marked settled.'), findsOneWidget);
  });

  test('Trip participant share weights (covers 2+) and exact Splitwise simplification work accurately', () {
    // 4 members where Rahul covers 2 people => total 5 shares (split ÷ 5).
    final trip = Trip(
      id: 1,
      name: '5-Person Villa',
      peopleCount: 5,
      participants: const ['Me', 'Rahul', 'Aman', 'Neha'],
      participantShares: const {'Rahul': 2},
      startDate: DateTime(2026, 12, 20),
    );
    expect(trip.totalShares, 5);
    expect(trip.sharesFor('Rahul'), 2);
    expect(trip.participants.length, 4);

    final dinner = TripExpense(
      id: 1,
      tripId: 1,
      categoryId: 1,
      amount: 5000,
      date: DateTime(2026, 12, 20),
      note: 'Dinner',
      splitMode: TripSplitMode.split,
      paidBy: 'Aman',
    );
    final breakdown = TripBreakdown.compute(trip, [dinner]);
    expect(breakdown.yourShare, 1000); // 5000 / 5 * 1
    final byName = {
      for (final s in breakdown.participantSummaries) s.name: s,
    };
    expect(byName['Rahul']!.shareCount, 2);
    expect(byName['Rahul']!.pendingShareOwed, 2000);
    expect(byName['Rahul']!.netPendingBalance, -2000);
    expect(byName['Aman']!.netPendingBalance, 4000);

    // Exact subset-sum cancellation reduces [500, 400, -400, -300, -200] to 3 transfers (instead of 4)
    final subsetTrip = Trip(
      id: 2,
      name: 'Subset Cancel',
      peopleCount: 5,
      participants: const ['A', 'B', 'C', 'D', 'E'],
      startDate: DateTime(2026, 12, 21),
    );
    // Total shared = 2500 => 500 per person.
    // Paid: A=1000 (+500), B=900 (+400), C=100 (-400), D=200 (-300), E=300 (-200).
    final subsetItems = [
      TripExpense(tripId: 2, categoryId: 1, amount: 1000, date: DateTime(2026, 12, 21), note: 'A', paidBy: 'A'),
      TripExpense(tripId: 2, categoryId: 1, amount: 900, date: DateTime(2026, 12, 21), note: 'B', paidBy: 'B'),
      TripExpense(tripId: 2, categoryId: 1, amount: 100, date: DateTime(2026, 12, 21), note: 'C', paidBy: 'C'),
      TripExpense(tripId: 2, categoryId: 1, amount: 200, date: DateTime(2026, 12, 21), note: 'D', paidBy: 'D'),
      TripExpense(tripId: 2, categoryId: 1, amount: 300, date: DateTime(2026, 12, 21), note: 'E', paidBy: 'E'),
    ];
    final subsetBreakdown = TripBreakdown.compute(subsetTrip, subsetItems);
    expect(subsetBreakdown.pendingTransfers.length, 3);
    expect(
      subsetBreakdown.pendingTransfers.any((t) => t.from == 'C' && t.to == 'B' && t.amount == 400),
      isTrue,
    );
  });

  testWidgets('Trip Members dialog updates covers-2 share multiplier and recalculates split',
      (WidgetTester tester) async {
    final trip = await fakeDb.createTrip(
      Trip(
        name: 'Team Trip',
        peopleCount: 3,
        participants: const ['Me', 'Rahul', 'Aman'],
        startDate: DateTime(2026, 12, 20),
      ),
    );
    await fakeDb.createTripExpense(
      TripExpense(
        tripId: trip.id!,
        categoryId: 1,
        amount: 4000,
        date: DateTime(2026, 12, 20),
        note: 'Resort',
        paidBy: 'Aman',
      ),
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('Trips'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Team Trip'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Members'));
    await tester.pumpAndSettle();

    // Bump Rahul (2nd member) to 2x => 4 total shares => Aman +3000, Rahul -2000, Me -1000
    await tester.tap(find.byTooltip('Increase shares').at(1));
    await tester.pumpAndSettle();
    expect(find.text('4 shares total'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Covers 2'), findsOneWidget);
    expect(find.text('Owes ₹ 2,000'), findsOneWidget);
    expect(find.text('Owes ₹ 1,000'), findsOneWidget);
    expect(find.text('Gets ₹ 3,000'), findsOneWidget);
  });

  testWidgets('Monthly income rollover prompt, mid-month add/edit, savings-dip alert, Cumulative trend, and pie spin work',
      (WidgetTester tester) async {
    DashboardScreen.suppressAutoIncomeDialogInTests = false;
    final now = DateTime.now();
    final monthKey = ExportService.monthKeyFor(now);
    SharedPreferences.setMockInitialValues({
      ExportService.pendingIncomePromptKey: monthKey,
    });

    await fakeDb.createExpense(
      ExpenseItem(
        categoryId: 1,
        amount: 12400,
        date: DateTime(now.year, now.month, 1),
        note: 'Rent & groceries',
      ),
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Month-rollover income dialog popped automatically
    expect(find.textContaining('Set Income ·'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '10000');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save Income'));
    await tester.pumpAndSettle();

    // 12,400 spent vs 10,000 income => Savings dip: ₹ 2,400
    expect(find.text('Income: ₹ 10,000'), findsOneWidget);
    expect(find.text('Savings dip: ₹ 2,400'), findsOneWidget);

    // Mid-month: add +5,000 to income => 15,000 => Left: ₹ 2,600
    await tester.tap(find.text('Add / Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '5000');
    await tester.pumpAndSettle();
    expect(find.text('New total: ₹ 15,000'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Update'));
    await tester.pumpAndSettle();

    expect(find.text('Income: ₹ 15,000'), findsOneWidget);
    expect(find.text('Left: ₹ 2,600'), findsOneWidget);

    // Clear snackbar before interacting with the Summary tab & pie chart underneath
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();

    // InteractivePieChart drag spin works cleanly
    final pieFinder = find.byType(InteractivePieChart);
    expect(pieFinder, findsOneWidget);
    await tester.ensureVisible(pieFinder);
    await tester.fling(pieFinder, const Offset(80, 30), 600);
    await tester.pumpAndSettle();

    // LineChart details: switch to Trend and toggle Daily -> Cumulative
    await tester.ensureVisible(find.text('Trend'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trend'));
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsOneWidget);
    expect(find.text('Daily'), findsOneWidget);
    expect(find.text('Cumulative'), findsOneWidget);
    await tester.tap(find.text('Cumulative'));
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsOneWidget);

    // Backup includes monthlyIncomes
    final json = await BackupService.buildBackupJson(includeXlsxFiles: false);
    final parsed = BackupService.parseAndValidateBackup(json);
    expect(parsed.monthlyIncomes.length, 1);
    expect(parsed.monthlyIncomes.single.amount, 15000);
  });

  testWidgets(
      'Credit card category billing cycle, pooling, Mark Paid aggregation, forecast, and v3 backup work end-to-end',
      (WidgetTester tester) async {
    expect(
      ExpenseCategory.billingMonthKeyFor(DateTime(2026, 1, 10), billingDay: 1),
      '2026-02',
    );
    expect(
      ExpenseCategory.billingMonthKeyFor(DateTime(2026, 1, 10), billingDay: 15),
      '2026-01',
    );
    expect(
      ExpenseCategory.billingMonthKeyFor(DateTime(2026, 1, 15), billingDay: 15),
      '2026-02',
    );

    final now = DateTime.now();
    final currentMonthKey = ExportService.monthKeyFor(now);
    final nextMonthDate = DateTime(now.year, now.month + 1, 1);
    final nextMonthKey = ExportService.monthKeyFor(nextMonthDate);

    final ccCat = await fakeDb.createCategory(
      ExpenseCategory(
        name: 'HDFC Card',
        colorValue: 0xFF2563EB,
        iconCodePoint: Icons.credit_card.codePoint,
        isCreditCard: true,
        billingDay: 1,
      ),
    );
    await fakeDb.upsertMonthlyIncome(currentMonthKey, 20000);
    await fakeDb.createExpense(
      ExpenseItem(
        categoryId: 1,
        amount: 2000,
        date: DateTime(now.year, now.month, 1),
        note: 'Initial food',
      ),
    );
    await fakeDb.createCreditCardExpense(
      CreditCardExpense(
        categoryId: ccCat.id!,
        amount: 1500,
        date: DateTime(now.year, now.month - 1, 12),
        billingMonthKey: currentMonthKey,
        note: 'Last month dinner',
      ),
    );
    await fakeDb.createCreditCardExpense(
      CreditCardExpense(
        categoryId: ccCat.id!,
        amount: 500,
        date: DateTime(now.year, now.month - 1, 20),
        billingMonthKey: currentMonthKey,
        note: 'Last month cab',
      ),
    );
    await fakeDb.createCreditCardExpense(
      CreditCardExpense(
        categoryId: ccCat.id!,
        amount: 1200,
        date: DateTime(now.year, now.month, 5),
        billingMonthKey: nextMonthKey,
        note: 'Next cycle flight',
      ),
    );

    // Deferred CC swipes must NOT pollute live expenses yet
    expect(fakeDb.expenses.length, 1);

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Glance pill shows simplified Income + CC bill reminder + upcoming pool
    expect(find.text('Glance'), findsOneWidget);
    expect(find.text('Summary'), findsOneWidget);
    expect(find.text('HDFC Card Bill Due'), findsOneWidget);
    expect(find.textContaining('Next-Month Credit Card Pool'), findsOneWidget);
    expect(find.text('Mark Paid'), findsOneWidget);

    // Summary pill shows dedicated 3-column Budget Health Grid & collapsed reports
    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();
    expect(find.text('Pace / day'), findsOneWidget);
    expect(find.text('Forecast'), findsOneWidget);
    expect(find.text('Safe / day'), findsOneWidget);
    expect(find.text('Exported reports · None yet'), findsOneWidget);

    // Return to Glance & Mark due CC bill paid -> creates 1 aggregated ₹ 2,000 expense in live expenses
    await tester.tap(find.text('Glance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark Paid'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Paid'));
    await tester.pumpAndSettle();

    expect(fakeDb.expenses.length, 2);
    expect(
      fakeDb.expenses.where((e) => e.categoryId == ccCat.id).single.amount,
      2000,
    );
    expect(find.text('HDFC Card Bill Due'), findsNothing);

    // Verify WidgetSyncService populated SharedPreferences snapshot
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(WidgetSyncService.keyMonthSpent), isNotEmpty);
    expect(prefs.getString(WidgetSyncService.keyForecastText), isNotEmpty);
    expect(prefs.getString(WidgetSyncService.keyCcDueText), '');

    // Verify Backup v3 includes creditCardExpenses
    final json = await BackupService.buildBackupJson(includeXlsxFiles: false);
    final parsed = BackupService.parseAndValidateBackup(json);
    expect(parsed.creditCardExpenses.length, 3);
    expect(parsed.categories.any((c) => c.name == 'HDFC Card' && c.isCreditCard), isTrue);
  });

  testWidgets(
      'Tapping category on Dashboard opens in-place transactions sheet & Trip settlements generate UPI QR',
      (WidgetTester tester) async {
    final now = DateTime.now();
    await fakeDb.createExpense(
      ExpenseItem(
        categoryId: 1,
        amount: 350,
        date: now,
        note: 'Filter Coffee & Dosa',
      ),
    );
    final trip = await fakeDb.createTrip(
      Trip(
        name: 'Coorg Drive',
        peopleCount: 2,
        participants: const ['Me', 'Rahul'],
        participantUpiIds: const {'Rahul': 'rahul@okaxis'},
        startDate: now,
      ),
    );
    final receiptExp = await fakeDb.createTripExpense(
      TripExpense(
        tripId: trip.id!,
        categoryId: 1,
        amount: 1000,
        date: now,
        note: 'Homestay',
        splitMode: TripSplitMode.split,
        paidBy: 'Rahul',
        receiptImagePath: 'trip_receipts/stay.jpg',
      ),
    );
    expect(receiptExp.receiptImagePath, 'trip_receipts/stay.jpg');
    expect(
      buildTripUpiUri(
        upiId: 'rahul@okaxis',
        payeeName: 'Rahul',
        amount: 500,
        tripName: 'Coorg Drive',
      ),
      'upi://pay?pa=rahul%40okaxis&pn=Rahul&am=500.00&cu=INR&tn=PaisaPulse+-+Coorg+Drive',
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Switch to Summary & tap Food legend row -> opens in-place sheet without switching tabs
    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();
    final foodLegend = find.widgetWithText(InkWell, 'Food').first;
    await tester.ensureVisible(foodLegend);
    await tester.pumpAndSettle();
    await tester.tap(foodLegend);
    await tester.pumpAndSettle();

    expect(find.text('1 main (₹ 350)'), findsOneWidget);
    expect(find.text('Trips (1)'), findsOneWidget);
    expect(find.text('Filter Coffee & Dosa'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    // Navigate to Trips -> Coorg Drive -> Balances -> tap settlement to open QR
    await tester.tap(find.text('Trips'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coorg Drive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Rahul').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.qr_code_2_rounded).first);
    await tester.pumpAndSettle();

    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('rahul@okaxis'), findsOneWidget);
    expect(find.text('Copy UPI'), findsOneWidget);

    // Mark individual settlement settled right from the QR dialog -> clears Pending Settlements
    await tester.tap(find.text('Mark Settled'));
    await tester.pumpAndSettle();
    expect(find.text('All pending settlements are cleared.'), findsOneWidget);
    expect(find.text('Recorded Settlements (1)'), findsOneWidget);
    expect(fakeDb.tripSettlements.length, 1);

    // Trip total & Your Share stay unchanged at ₹ 500
    expect(find.text('₹ 500'), findsWidgets);

    // Verify Backup v4 round-trips tripSettlements
    final v4Json = await BackupService.buildBackupJson(includeXlsxFiles: false);
    final v4Parsed = BackupService.parseAndValidateBackup(v4Json);
    expect(v4Parsed.schemaVersion, 4);
    expect(v4Parsed.tripSettlements.length, 1);

    // Undo settlement brings back the pending transfer
    await tester.ensureVisible(find.byIcon(Icons.undo_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.undo_rounded).first);
    await tester.pumpAndSettle();
    expect(fakeDb.tripSettlements.isEmpty, isTrue);
    expect(find.byIcon(Icons.qr_code_2_rounded), findsOneWidget);
  });

  testWidgets(
      'Gear menu theme slider, UPI Cancel lifecycle safety, CC Paid/Pool toggle & Expenses CC tab',
      (WidgetTester tester) async {
    final now = DateTime.now();
    await fakeDb.createCategory(
      ExpenseCategory(
        name: 'ICICI Card',
        colorValue: 0xFF2563EB,
        iconCodePoint: Icons.credit_card.codePoint,
        isCreditCard: true,
        billingDay: 1,
      ),
    );
    await fakeDb.createTrip(
      Trip(
        name: 'Pondy Weekend',
        peopleCount: 2,
        participants: const ['Me', 'Kiran'],
        startDate: now,
      ),
    );
    await fakeDb.createTripExpense(
      TripExpense(
        tripId: 1,
        categoryId: 1,
        amount: 600,
        date: now,
        note: 'Scooters',
        splitMode: TripSplitMode.split,
        paidBy: 'Kiran',
      ),
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // 1. Gear menu animated theme slider switches theme without assertion errors
    expect(themeNotifier.value, ThemeMode.dark);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Dark Mode'), findsOneWidget);
    expect(find.text('Export Excel'), findsOneWidget);
    expect(find.text('Backup & Restore'), findsOneWidget);

    await tester.tap(find.text('Dark Mode'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(themeNotifier.value, ThemeMode.light);
    expect(find.text('Light Mode'), findsOneWidget);

    // Dismiss popup menu cleanly
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // 2. Dashboard shows compact CC Used pill and opens Expenses CC tab
    expect(find.text('CC Pool Used: ₹ 0 unpaid'), findsOneWidget);

    // Switch to Expenses -> add 1 ongoing pool item and 1 Paid Bill (Count Now) item
    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '800');
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ICICI Card').last);
    await tester.pumpAndSettle();
    expect(find.text('Ongoing Bill Pool'), findsOneWidget);
    expect(find.text('Paid Bill (Count Now)'), findsOneWidget);
    await tester.tap(find.text('Save Expense'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '2400');
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ICICI Card').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paid Bill (Count Now)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Expense'));
    await tester.pumpAndSettle();

    expect(fakeDb.expenses.length, 1);
    expect(fakeDb.expenses.single.amount, 2400);
    expect(fakeDb.creditCardExpenses.length, 1);
    expect(fakeDb.creditCardExpenses.single.amount, 800);

    // Switch to compact CC Pool tab inside Expenses
    await tester.tap(find.textContaining('CC Pool ·'));
    await tester.pumpAndSettle();
    expect(find.text('CC UNPAID'), findsOneWidget);
    expect(find.text('₹ 800'), findsWidgets);

    // 3. Trip UPI ID prompt -> type & Cancel without '_dependents.isEmpty' crash
    await tester.tap(find.text('Trips'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pondy Weekend'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Kiran').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.qr_code_2_rounded).first);
    await tester.pumpAndSettle();

    expect(find.text('UPI ID for Kiran'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'kiran@upi');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('UPI ID for Kiran'), findsNothing);
  });

  testWidgets(
      'CC swipe-left edit, Pie slice tooltip & thin slice hiding, and 12-category vertical Bar chart labels',
      (WidgetTester tester) async {
    final now = DateTime.now();
    // 1. Seed 12 categories (with 1 CC category) to test vertical bar labels & thin pie slice
    final ccCat = await fakeDb.createCategory(
      ExpenseCategory(
        name: 'Amex Rewards',
        colorValue: 0xFF0284C7,
        iconCodePoint: Icons.credit_card.codePoint,
        isCreditCard: true,
        billingDay: 1,
      ),
    );
    await fakeDb.createExpense(
      ExpenseItem(categoryId: 1, amount: 5000, date: now, note: 'Groceries'),
    );
    await fakeDb.createExpense(
      ExpenseItem(categoryId: 2, amount: 80, date: now, note: 'Bus'),
    );
    for (var i = 0; i < 10; i++) {
      final extra = await fakeDb.createCategory(
        ExpenseCategory(
          name: 'CategoryItem${i + 1}',
          colorValue: 0xFF10B981,
          iconCodePoint: Icons.category.codePoint,
        ),
      );
      await fakeDb.createExpense(
        ExpenseItem(
          categoryId: extra.id!,
          amount: (i + 1) * 100.0,
          date: now,
          note: 'Item $i',
        ),
      );
    }
    await fakeDb.createCreditCardExpense(
      CreditCardExpense(
        categoryId: ccCat.id!,
        amount: 950,
        date: now,
        billingMonthKey: ExpenseCategory.billingMonthKeyFor(
          now,
          billingDay: ccCat.billingDay,
        ),
        note: 'Bookstore',
      ),
    );

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Switch to Summary pill to inspect Pie chart & Bar chart
    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();

    // Pie chart hides tiny <5% inside-slice percentage (80 / 10580 = 0.8%) until tapped,
    // and shows floating tooltip pill when tapping a slice
    expect(find.text('0.8%'), findsNothing);
    await tester.ensureVisible(find.byType(InteractivePieChart));
    await tester.pumpAndSettle();
    final pieRect = tester.getRect(find.byType(InteractivePieChart));
    await tester.tapAt(pieRect.center + const Offset(55, -55));
    await tester.pumpAndSettle();
    expect(find.textContaining('· ₹ '), findsWidgets);

    // Bar chart switches to vertical RotatedBox labels when > 5 categories
    await tester.ensureVisible(find.text('Bar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bar'));
    await tester.pumpAndSettle();
    expect(find.byType(BarChart), findsOneWidget);
    expect(find.byType(RotatedBox), findsWidgets);

    // Swipe left on a CC transaction in Expenses -> CC Pool opens Edit CC Transaction
    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('CC Pool ·'));
    await tester.pumpAndSettle();

    expect(find.text('Bookstore'), findsOneWidget);
    await tester.drag(find.text('Bookstore'), const Offset(-320, 0));
    await tester.pumpAndSettle();

    expect(find.text('Edit CC Transaction'), findsOneWidget);
    expect(find.text('Billing Pool'), findsOneWidget);
    expect(find.text('Mark Paid Now'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '1250');

    // Change billing pool to current month explicitly
    final currentMonthKey = ExportService.monthKeyFor(now);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    final curMonthDate = DateTime(now.year, now.month, 1);
    final curMonthLabel =
        '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][curMonthDate.month - 1]} ${curMonthDate.year}';
    await tester.tap(find.text(curMonthLabel).last);
    await tester.pumpAndSettle();

    // Toggle Mark Paid Now -> creates a live expense & removes item from CC Pool
    final liveCountBefore = fakeDb.expenses.length;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(fakeDb.creditCardExpenses.single.amount, 1250);
    expect(fakeDb.creditCardExpenses.single.billingMonthKey, currentMonthKey);
    expect(fakeDb.creditCardExpenses.single.isPaid, isTrue);
    expect(fakeDb.creditCardExpenses.single.paidExpenseId, isNotNull);
    expect(fakeDb.expenses.length, liveCountBefore + 1);
    expect(fakeDb.expenses.any((e) => e.note == 'Bookstore' && e.amount == 1250), isTrue);
    expect(find.text('CC Pool · ₹ 0'), findsOneWidget);
    expect(find.text('No unpaid credit card transactions'), findsOneWidget);
    expect(find.text('Pay Bill'), findsNothing);

    // Paid item is now visible in Live expenses
    await tester.tap(find.textContaining('Live ('));
    await tester.pumpAndSettle();
    expect(find.text('Bookstore'), findsOneWidget);
  });
}
