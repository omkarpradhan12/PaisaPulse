import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models.dart';
import 'package:flutter/material.dart';

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._init();
  @visibleForTesting
  static DatabaseHelper? testInstance;
  static bool get isTestMode => testInstance != null;
  static DatabaseHelper get instance => testInstance ?? _instance;
  static Database? _database;

  DatabaseHelper._init();

  @visibleForTesting
  DatabaseHelper.forTest();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('expenses.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 7,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  Future _createDB(Database db, int version) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';
    const intType = 'INTEGER NOT NULL';
    const doubleType = 'REAL NOT NULL';

    await db.execute('''
CREATE TABLE categories (
  id $idType,
  name $textType,
  colorValue $intType,
  iconCodePoint $intType,
  iconFontFamily TEXT,
  monthlyBudget REAL,
  isCreditCard INTEGER NOT NULL DEFAULT 0,
  billingDay INTEGER NOT NULL DEFAULT 1
)
''');

    await db.execute('''
CREATE TABLE expenses (
  id $idType,
  categoryId $intType,
  amount $doubleType,
  date $textType,
  note $textType,
  FOREIGN KEY (categoryId) REFERENCES categories (id) ON DELETE CASCADE
)
''');

    await _createReportTables(db);
    await _createTripTables(db);
    await _createTripSettlementsTable(db);
    await _createIncomeTable(db);
    await _createCreditCardTable(db);

    // Insert default categories matching the images
    final defaultCategories = [
      ExpenseCategory(name: 'Food', colorValue: 0xFF00C458, iconCodePoint: Icons.restaurant.codePoint), // Green
      ExpenseCategory(name: 'Drink', colorValue: 0xFF1E88E5, iconCodePoint: Icons.local_drink.codePoint), // Blue
      ExpenseCategory(name: 'Other', colorValue: 0xFFE53935, iconCodePoint: Icons.tv.codePoint), // Red
      ExpenseCategory(name: 'Groceries', colorValue: 0xFFFFB300, iconCodePoint: Icons.shopping_cart.codePoint), // Yellow
      ExpenseCategory(name: 'Transport', colorValue: 0xFF8E24AA, iconCodePoint: Icons.directions_transit.codePoint), // Purple
    ];

    for (var cat in defaultCategories) {
      await db.insert('categories', cat.toMap());
    }
  }

  Future _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final columns = await db.rawQuery('PRAGMA table_info(categories)');
      final hasBudgetCol = columns.any((col) => col['name'] == 'monthlyBudget');
      if (!hasBudgetCol) {
        await db.execute('ALTER TABLE categories ADD COLUMN monthlyBudget REAL');
      }
      await _createReportTables(db);
    }
    if (oldVersion < 3) {
      await _createTripTables(db);
    }
    if (oldVersion < 4) {
      await _upgradeToV4(db);
    }
    if (oldVersion < 5) {
      await _upgradeToV5(db);
    }
    if (oldVersion < 6) {
      await _upgradeToV6(db);
    }
    if (oldVersion < 7) {
      await _createTripSettlementsTable(db);
    }
  }

  Future<void> _createTripSettlementsTable(Database db) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS trip_settlements (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  tripId INTEGER NOT NULL,
  fromMember TEXT NOT NULL,
  toMember TEXT NOT NULL,
  amount REAL NOT NULL,
  date TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  FOREIGN KEY (tripId) REFERENCES trips (id) ON DELETE CASCADE
)
''');
  }

  Future<void> _upgradeToV6(Database db) async {
    final catCols = await db.rawQuery('PRAGMA table_info(categories)');
    if (!catCols.any((c) => c['name'] == 'isCreditCard')) {
      await db.execute(
        'ALTER TABLE categories ADD COLUMN isCreditCard INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!catCols.any((c) => c['name'] == 'billingDay')) {
      await db.execute(
        'ALTER TABLE categories ADD COLUMN billingDay INTEGER NOT NULL DEFAULT 1',
      );
    }

    final tripCols = await db.rawQuery('PRAGMA table_info(trips)');
    if (!tripCols.any((c) => c['name'] == 'participantUpiIds')) {
      await db.execute('ALTER TABLE trips ADD COLUMN participantUpiIds TEXT');
    }

    final tripExpCols = await db.rawQuery('PRAGMA table_info(trip_expenses)');
    if (!tripExpCols.any((c) => c['name'] == 'receiptImagePath')) {
      await db.execute(
        'ALTER TABLE trip_expenses ADD COLUMN receiptImagePath TEXT',
      );
    }

    await _createCreditCardTable(db);
  }

  Future<void> _createCreditCardTable(Database db) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS credit_card_expenses (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  categoryId INTEGER NOT NULL,
  amount REAL NOT NULL,
  date TEXT NOT NULL,
  note TEXT NOT NULL,
  billingMonthKey TEXT NOT NULL,
  isPaid INTEGER NOT NULL DEFAULT 0,
  paidExpenseId INTEGER,
  paidAt TEXT,
  FOREIGN KEY (categoryId) REFERENCES categories (id) ON DELETE CASCADE
)
''');
  }

  Future<void> _upgradeToV5(Database db) async {
    final tripCols = await db.rawQuery('PRAGMA table_info(trips)');
    if (!tripCols.any((c) => c['name'] == 'participantShares')) {
      await db.execute('ALTER TABLE trips ADD COLUMN participantShares TEXT');
    }
    await _createIncomeTable(db);
  }

  Future<void> _createIncomeTable(Database db) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS monthly_incomes (
  monthKey TEXT PRIMARY KEY,
  amount REAL NOT NULL,
  updatedAt TEXT NOT NULL
)
''');
  }

  Future<void> _upgradeToV4(Database db) async {
    final tripCols = await db.rawQuery('PRAGMA table_info(trips)');
    if (!tripCols.any((c) => c['name'] == 'participants')) {
      await db.execute('ALTER TABLE trips ADD COLUMN participants TEXT');
    }

    final tripExpenseCols =
        await db.rawQuery('PRAGMA table_info(trip_expenses)');
    if (!tripExpenseCols.any((c) => c['name'] == 'paidBy')) {
      await db.execute(
        "ALTER TABLE trip_expenses ADD COLUMN paidBy TEXT NOT NULL DEFAULT 'Me'",
      );
    }
    if (!tripExpenseCols.any((c) => c['name'] == 'isSettled')) {
      await db.execute(
        'ALTER TABLE trip_expenses ADD COLUMN isSettled INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  Future<void> _createTripTables(Database db) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS trips (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  peopleCount INTEGER NOT NULL DEFAULT 1,
  participants TEXT,
  participantShares TEXT,
  participantUpiIds TEXT,
  startDate TEXT NOT NULL,
  endDate TEXT,
  isSettled INTEGER NOT NULL DEFAULT 0,
  settledExpenseId INTEGER,
  createdAt TEXT NOT NULL
)
''');

    await db.execute('''
CREATE TABLE IF NOT EXISTS trip_expenses (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  tripId INTEGER NOT NULL,
  categoryId INTEGER NOT NULL,
  amount REAL NOT NULL,
  date TEXT NOT NULL,
  note TEXT NOT NULL,
  splitMode TEXT NOT NULL DEFAULT 'split',
  paidBy TEXT NOT NULL DEFAULT 'Me',
  isSettled INTEGER NOT NULL DEFAULT 0,
  receiptImagePath TEXT,
  FOREIGN KEY (tripId) REFERENCES trips (id) ON DELETE CASCADE,
  FOREIGN KEY (categoryId) REFERENCES categories (id)
)
''');
  }

  Future<void> _createReportTables(Database db) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS report_summaries (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  periodKey TEXT NOT NULL,
  fileName TEXT NOT NULL UNIQUE,
  exportedAt TEXT NOT NULL,
  totalAmount REAL NOT NULL,
  transactionCount INTEGER NOT NULL,
  isAutoMonthly INTEGER NOT NULL DEFAULT 0
)
''');

    await db.execute('''
CREATE TABLE IF NOT EXISTS category_report_stats (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  summaryId INTEGER NOT NULL,
  categoryId INTEGER,
  categoryName TEXT NOT NULL,
  totalAmount REAL NOT NULL,
  transactionCount INTEGER NOT NULL,
  avgAmount REAL NOT NULL,
  budgetAmount REAL,
  FOREIGN KEY (summaryId) REFERENCES report_summaries (id) ON DELETE CASCADE
)
''');
  }

  // Categories CRUD
  Future<ExpenseCategory> createCategory(ExpenseCategory category) async {
    final db = await instance.database;
    final id = await db.insert('categories', category.toMap());
    return ExpenseCategory(
      id: id,
      name: category.name,
      colorValue: category.colorValue,
      iconCodePoint: category.iconCodePoint,
      iconFontFamily: category.iconFontFamily,
      monthlyBudget: category.monthlyBudget,
    );
  }

  Future<List<ExpenseCategory>> readAllCategories() async {
    final db = await instance.database;
    final result = await db.query('categories');
    return result.map((json) => ExpenseCategory.fromMap(json)).toList();
  }

  Future<int> deleteCategory(int id) async {
    final db = await instance.database;
    return await db.delete('categories', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> updateCategory(ExpenseCategory category) async {
    final db = await instance.database;
    return await db.update('categories', category.toMap(), where: 'id = ?', whereArgs: [category.id]);
  }

  // Expenses CRUD
  Future<ExpenseItem> createExpense(ExpenseItem expense) async {
    final db = await instance.database;
    final id = await db.insert('expenses', expense.toMap());
    return ExpenseItem(
      id: id,
      categoryId: expense.categoryId,
      amount: expense.amount,
      date: expense.date,
      note: expense.note,
    );
  }

  Future<List<ExpenseItem>> readAllExpenses() async {
    final db = await instance.database;
    final result = await db.query('expenses', orderBy: 'date DESC');
    return result.map((json) => ExpenseItem.fromMap(json)).toList();
  }

  Future<int> deleteExpense(int id) async {
    final db = await instance.database;
    return await db.delete('expenses', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> updateExpense(ExpenseItem expense) async {
    final db = await instance.database;
    return await db.update('expenses', expense.toMap(), where: 'id = ?', whereArgs: [expense.id]);
  }

  // Report Summaries & Budget History
  Future<void> saveReportSummary(
    ReportSummary summary,
    List<CategoryReportStat> stats,
  ) async {
    final db = await instance.database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        'report_summaries',
        columns: ['id'],
        where: 'fileName = ?',
        whereArgs: [summary.fileName],
      );
      for (final row in existing) {
        final existingId = row['id'] as int;
        await txn.delete(
          'category_report_stats',
          where: 'summaryId = ?',
          whereArgs: [existingId],
        );
        await txn.delete(
          'report_summaries',
          where: 'id = ?',
          whereArgs: [existingId],
        );
      }

      final summaryMap = summary.toMap()..remove('id');
      final summaryId = await txn.insert('report_summaries', summaryMap);

      for (final stat in stats) {
        final statMap = CategoryReportStat(
          summaryId: summaryId,
          categoryId: stat.categoryId,
          categoryName: stat.categoryName,
          totalAmount: stat.totalAmount,
          transactionCount: stat.transactionCount,
          avgAmount: stat.avgAmount,
          budgetAmount: stat.budgetAmount,
        ).toMap()
          ..remove('id');
        await txn.insert('category_report_stats', statMap);
      }
    });
  }

  Future<void> renameReportSummary(String oldFileName, String newFileName) async {
    final db = await instance.database;
    await db.update(
      'report_summaries',
      {'fileName': newFileName},
      where: 'fileName = ?',
      whereArgs: [oldFileName],
    );
  }

  Future<void> deleteReportSummaryByFileName(String fileName) async {
    final db = await instance.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'report_summaries',
        columns: ['id'],
        where: 'fileName = ?',
        whereArgs: [fileName],
      );
      for (final row in rows) {
        final id = row['id'] as int;
        await txn.delete(
          'category_report_stats',
          where: 'summaryId = ?',
          whereArgs: [id],
        );
      }
      await txn.delete(
        'report_summaries',
        where: 'fileName = ?',
        whereArgs: [fileName],
      );
    });
  }

  Future<List<ReportSummary>> readReportSummaries() async {
    final db = await instance.database;
    final rows = await db.query(
      'report_summaries',
      orderBy: 'exportedAt DESC',
    );
    return rows.map(ReportSummary.fromMap).toList();
  }

  Future<List<CategoryReportStat>> readAllCategoryStats() async {
    final db = await instance.database;
    final rows = await db.query('category_report_stats');
    return rows.map(CategoryReportStat.fromMap).toList();
  }

  Future<void> updateCategoryBudgets(Map<int, double?> budgetsByCategoryId) async {
    if (budgetsByCategoryId.isEmpty) return;
    final db = await instance.database;
    final batch = db.batch();
    for (final entry in budgetsByCategoryId.entries) {
      batch.update(
        'categories',
        {'monthlyBudget': entry.value},
        where: 'id = ?',
        whereArgs: [entry.key],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<CategoryBudgetSuggestion>> computeBudgetSuggestions() async {
    final categories = await readAllCategories();
    final summaries = await readReportSummaries();
    final stats = await readAllCategoryStats();
    return buildBudgetSuggestions(categories, summaries, stats);
  }

  static List<CategoryBudgetSuggestion> buildBudgetSuggestions(
    List<ExpenseCategory> categories,
    List<ReportSummary> summaries,
    List<CategoryReportStat> stats,
  ) {
    if (categories.isEmpty || summaries.isEmpty) return const [];

    final monthlySummaries = summaries.where((s) => s.isAutoMonthly).toList();
    final relevantSummaries =
        monthlySummaries.isNotEmpty ? monthlySummaries : summaries;

    // Keep the most recent summary per periodKey so duplicate exports don't double-count.
    final latestByPeriod = <String, ReportSummary>{};
    for (final summary in relevantSummaries) {
      final existing = latestByPeriod[summary.periodKey];
      if (existing == null || summary.exportedAt.isAfter(existing.exportedAt)) {
        latestByPeriod[summary.periodKey] = summary;
      }
    }
    if (latestByPeriod.isEmpty) return const [];

    final sortedPeriods = latestByPeriod.values.toList()
      ..sort((a, b) => b.periodKey.compareTo(a.periodKey));
    final latestPeriodId = sortedPeriods.first.id;
    final selectedSummaryIds = {
      for (final s in sortedPeriods)
        if (s.id != null) s.id!,
    };

    final spendByCatAndSummary = <String, Map<int, double>>{};
    for (final stat in stats) {
      if (!selectedSummaryIds.contains(stat.summaryId)) continue;
      final key = stat.categoryName.trim().toLowerCase();
      spendByCatAndSummary.putIfAbsent(key, () => {})[stat.summaryId] =
          (spendByCatAndSummary[key]?[stat.summaryId] ?? 0) + stat.totalAmount;
    }

    final suggestions = <CategoryBudgetSuggestion>[];
    for (final cat in categories) {
      final key = cat.name.trim().toLowerCase();
      final bySummary = spendByCatAndSummary[key];
      if (bySummary == null || bySummary.isEmpty) {
        if (cat.monthlyBudget != null) {
          suggestions.add(
            CategoryBudgetSuggestion(
              category: cat,
              suggestedBudget: cat.monthlyBudget!,
              historicalAvgMonthlySpend: 0,
              lastMonthSpend: null,
              monthsCount: 0,
            ),
          );
        }
        continue;
      }

      final values = bySummary.values.where((v) => v > 0).toList();
      if (values.isEmpty) continue;

      final avgMonthly = values.reduce((a, b) => a + b) / values.length;
      final lastMonthSpend =
          latestPeriodId != null ? bySummary[latestPeriodId] : null;
      final rounded = _roundSuggestedBudget(avgMonthly);

      suggestions.add(
        CategoryBudgetSuggestion(
          category: cat,
          suggestedBudget: rounded,
          historicalAvgMonthlySpend: avgMonthly,
          lastMonthSpend: lastMonthSpend,
          monthsCount: values.length,
        ),
      );
    }

    return suggestions;
  }

  static double _roundSuggestedBudget(double rawAmount) {
    if (rawAmount <= 0) return 0;
    if (rawAmount < 1000) {
      final rounded = ((rawAmount / 50).round() * 50).toDouble();
      return rounded < 50 ? 50 : rounded;
    }
    return ((rawAmount / 100).round() * 100).toDouble();
  }

  // Trips & Trip Expenses CRUD
  Future<Trip> createTrip(Trip trip) async {
    final db = await instance.database;
    final map = trip.toMap()..remove('id');
    final id = await db.insert('trips', map);
    return trip.copyWith(id: id);
  }

  Future<List<Trip>> readAllTrips() async {
    final db = await instance.database;
    final rows = await db.query('trips', orderBy: 'startDate DESC, id DESC');
    return rows.map(Trip.fromMap).toList();
  }

  Future<int> updateTrip(Trip trip) async {
    final db = await instance.database;
    return await db.update(
      'trips',
      trip.toMap(),
      where: 'id = ?',
      whereArgs: [trip.id],
    );
  }

  Future<int> deleteTrip(int id) async {
    final db = await instance.database;
    return await db.delete('trips', where: 'id = ?', whereArgs: [id]);
  }

  Future<TripExpense> createTripExpense(TripExpense expense) async {
    final db = await instance.database;
    final map = expense.toMap()..remove('id');
    final id = await db.insert('trip_expenses', map);
    return expense.copyWith(id: id);
  }

  Future<List<TripExpense>> readTripExpenses(int tripId) async {
    final db = await instance.database;
    final rows = await db.query(
      'trip_expenses',
      where: 'tripId = ?',
      whereArgs: [tripId],
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(TripExpense.fromMap).toList();
  }

  Future<List<TripExpense>> readAllTripExpenses() async {
    final db = await instance.database;
    final rows = await db.query(
      'trip_expenses',
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(TripExpense.fromMap).toList();
  }

  Future<int> updateTripExpense(TripExpense expense) async {
    final db = await instance.database;
    return await db.update(
      'trip_expenses',
      expense.toMap(),
      where: 'id = ?',
      whereArgs: [expense.id],
    );
  }

  Future<int> deleteTripExpense(int id) async {
    final db = await instance.database;
    return await db.delete(
      'trip_expenses',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateTripWithParticipantRenames(
    Trip updatedTrip,
    Map<String, String> renames,
  ) async {
    final db = await instance.database;
    await db.transaction((txn) async {
      await txn.update(
        'trips',
        updatedTrip.toMap(),
        where: 'id = ?',
        whereArgs: [updatedTrip.id],
      );
      if (updatedTrip.id != null && renames.isNotEmpty) {
        final rows = await txn.query(
          'trip_expenses',
          where: 'tripId = ?',
          whereArgs: [updatedTrip.id],
        );
        for (final row in rows) {
          final currentPaidBy = (row['paidBy'] as String?)?.trim() ?? '';
          final nextPaidBy = renames[currentPaidBy];
          if (nextPaidBy != null && nextPaidBy != currentPaidBy) {
            await txn.update(
              'trip_expenses',
              {'paidBy': nextPaidBy},
              where: 'id = ?',
              whereArgs: [row['id']],
            );
          }
        }

        final settlementRows = await txn.query(
          'trip_settlements',
          where: 'tripId = ?',
          whereArgs: [updatedTrip.id],
        );
        for (final row in settlementRows) {
          final curFrom = (row['fromMember'] as String?)?.trim() ?? '';
          final curTo = (row['toMember'] as String?)?.trim() ?? '';
          final nextFrom = renames[curFrom] ?? curFrom;
          final nextTo = renames[curTo] ?? curTo;
          if (nextFrom != curFrom || nextTo != curTo) {
            await txn.update(
              'trip_settlements',
              {'fromMember': nextFrom, 'toMember': nextTo},
              where: 'id = ?',
              whereArgs: [row['id']],
            );
          }
        }
      }
    });
  }

  Future<TripSettlementPayment> createTripSettlement(
    TripSettlementPayment payment,
  ) async {
    final db = await instance.database;
    final map = payment.toMap()..remove('id');
    final id = await db.insert('trip_settlements', map);
    return payment.copyWith(id: id);
  }

  Future<List<TripSettlementPayment>> readTripSettlements(int tripId) async {
    final db = await instance.database;
    final rows = await db.query(
      'trip_settlements',
      where: 'tripId = ?',
      whereArgs: [tripId],
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(TripSettlementPayment.fromMap).toList();
  }

  Future<List<TripSettlementPayment>> readAllTripSettlements() async {
    final db = await instance.database;
    final rows = await db.query(
      'trip_settlements',
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(TripSettlementPayment.fromMap).toList();
  }

  Future<int> deleteTripSettlement(int id) async {
    final db = await instance.database;
    return await db.delete(
      'trip_settlements',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> markAllPendingTripExpensesSettled(int tripId) async {
    final db = await instance.database;
    return await db.update(
      'trip_expenses',
      {'isSettled': 1},
      where: 'tripId = ? AND splitMode = ? AND isSettled = 0',
      whereArgs: [tripId, TripSplitMode.split.name],
    );
  }

  // Monthly Income CRUD
  Future<MonthlyIncome?> readMonthlyIncome(String monthKey) async {
    final db = await instance.database;
    final rows = await db.query(
      'monthly_incomes',
      where: 'monthKey = ?',
      whereArgs: [monthKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MonthlyIncome.fromMap(rows.first);
  }

  Future<List<MonthlyIncome>> readAllMonthlyIncomes() async {
    final db = await instance.database;
    final rows = await db.query('monthly_incomes', orderBy: 'monthKey DESC');
    return rows.map(MonthlyIncome.fromMap).toList();
  }

  Future<MonthlyIncome> upsertMonthlyIncome(
    String monthKey,
    double amount,
  ) async {
    final db = await instance.database;
    final record = MonthlyIncome(
      monthKey: monthKey,
      amount: double.parse(amount.toStringAsFixed(2)),
      updatedAt: DateTime.now(),
    );
    await db.insert(
      'monthly_incomes',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return record;
  }

  Future<int> deleteMonthlyIncome(String monthKey) async {
    final db = await instance.database;
    return await db.delete(
      'monthly_incomes',
      where: 'monthKey = ?',
      whereArgs: [monthKey],
    );
  }

  // Credit Card Pool CRUD
  Future<CreditCardExpense> createCreditCardExpense(
    CreditCardExpense expense,
  ) async {
    final db = await instance.database;
    final map = expense.toMap()..remove('id');
    final id = await db.insert('credit_card_expenses', map);
    return expense.copyWith(id: id);
  }

  Future<List<CreditCardExpense>> readAllCreditCardExpenses() async {
    final db = await instance.database;
    final rows = await db.query(
      'credit_card_expenses',
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(CreditCardExpense.fromMap).toList();
  }

  Future<int> updateCreditCardExpense(CreditCardExpense expense) async {
    final db = await instance.database;
    return await db.update(
      'credit_card_expenses',
      expense.toMap(),
      where: 'id = ?',
      whereArgs: [expense.id],
    );
  }

  Future<CreditCardExpense> saveCreditCardExpenseEdit({
    required CreditCardExpense updated,
    required ExpenseCategory category,
    required bool wasPaid,
    DateTime? paidDate,
  }) async {
    final db = await instance.database;
    return await db.transaction((txn) async {
      final effectivePaidDate = paidDate ?? DateTime.now();
      CreditCardExpense nextRecord = updated;

      if (!wasPaid && updated.isPaid) {
        final noteText = updated.note.trim().isNotEmpty
            ? updated.note.trim()
            : '${category.name} Paid';
        final createdId = await txn.insert(
          'expenses',
          ExpenseItem(
            categoryId: updated.categoryId,
            amount: double.parse(updated.amount.toStringAsFixed(2)),
            date: effectivePaidDate,
            note: noteText,
          ).toMap()
            ..remove('id'),
        );
        nextRecord = updated.copyWith(
          isPaid: true,
          paidExpenseId: createdId,
          paidAt: effectivePaidDate,
        );
      } else if (wasPaid && !updated.isPaid) {
        final prevExpenseId = updated.paidExpenseId;
        nextRecord = updated.copyWith(
          isPaid: false,
          clearPaidInfo: true,
        );
        await txn.update(
          'credit_card_expenses',
          nextRecord.toMap(),
          where: 'id = ?',
          whereArgs: [updated.id],
        );
        if (prevExpenseId != null) {
          final remaining = await txn.query(
            'credit_card_expenses',
            columns: ['id'],
            where: 'paidExpenseId = ?',
            whereArgs: [prevExpenseId],
          );
          if (remaining.isEmpty) {
            await txn.delete(
              'expenses',
              where: 'id = ?',
              whereArgs: [prevExpenseId],
            );
          }
        }
        return nextRecord;
      } else if (wasPaid && updated.isPaid && updated.paidExpenseId != null) {
        final linkedRows = await txn.query(
          'credit_card_expenses',
          columns: ['id'],
          where: 'paidExpenseId = ?',
          whereArgs: [updated.paidExpenseId],
        );
        if (linkedRows.length <= 1) {
          final noteText = updated.note.trim().isNotEmpty
              ? updated.note.trim()
              : '${category.name} Paid';
          await txn.update(
            'expenses',
            {
              'categoryId': updated.categoryId,
              'amount': double.parse(updated.amount.toStringAsFixed(2)),
              'note': noteText,
            },
            where: 'id = ?',
            whereArgs: [updated.paidExpenseId],
          );
        }
      }

      await txn.update(
        'credit_card_expenses',
        nextRecord.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      return nextRecord;
    });
  }

  Future<int> deleteCreditCardExpense(int id) async {
    final db = await instance.database;
    return await db.delete(
      'credit_card_expenses',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<ExpenseItem> payCreditCardBill({
    required ExpenseCategory category,
    required String billingMonthKey,
    required double amount,
    required DateTime paidDate,
    required String note,
  }) async {
    final db = await instance.database;
    return await db.transaction((txn) async {
      final createdId = await txn.insert(
        'expenses',
        ExpenseItem(
          categoryId: category.id!,
          amount: double.parse(amount.toStringAsFixed(2)),
          date: paidDate,
          note: note,
        ).toMap()
          ..remove('id'),
      );
      await txn.update(
        'credit_card_expenses',
        {
          'isPaid': 1,
          'paidExpenseId': createdId,
          'paidAt': paidDate.toIso8601String(),
        },
        where: 'categoryId = ? AND billingMonthKey = ? AND isPaid = 0',
        whereArgs: [category.id, billingMonthKey],
      );
      return ExpenseItem(
        id: createdId,
        categoryId: category.id!,
        amount: double.parse(amount.toStringAsFixed(2)),
        date: paidDate,
        note: note,
      );
    });
  }

  Future<ExpenseCategory> ensureTripCategory() async {
    final categories = await readAllCategories();
    for (final cat in categories) {
      if (cat.name.trim().toLowerCase() == 'trip') {
        return cat;
      }
    }
    return await createCategory(
      ExpenseCategory(
        name: 'Trip',
        colorValue: 0xFF00ACC1,
        iconCodePoint: Icons.flight.codePoint,
      ),
    );
  }

  Future<ExpenseItem> postTripShareToMainExpenses(
    Trip trip, {
    required double amount,
    required DateTime date,
    required String note,
  }) async {
    final tripCategory = await ensureTripCategory();
    final createdExpense = await createExpense(
      ExpenseItem(
        categoryId: tripCategory.id!,
        amount: double.parse(amount.toStringAsFixed(2)),
        date: date,
        note: note,
      ),
    );
    await updateTrip(
      trip.copyWith(
        isSettled: true,
        settledExpenseId: createdExpense.id,
      ),
    );
    return createdExpense;
  }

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
    final db = await instance.database;
    await db.transaction((txn) async {
      if (replaceExisting) {
        await txn.delete('credit_card_expenses');
        await txn.delete('monthly_incomes');
        await txn.delete('trip_settlements');
        await txn.delete('trip_expenses');
        await txn.delete('trips');
        await txn.delete('expenses');
        await txn.delete('category_report_stats');
        await txn.delete('report_summaries');
        await txn.delete('categories');

        for (final cat in categories) {
          await txn.insert('categories', cat.toMap());
        }
        for (final exp in expenses) {
          await txn.insert('expenses', exp.toMap());
        }
        for (final summary in reportSummaries) {
          await txn.insert('report_summaries', summary.toMap());
        }
        for (final stat in categoryReportStats) {
          await txn.insert('category_report_stats', stat.toMap());
        }
        for (final trip in trips) {
          await txn.insert('trips', trip.toMap());
        }
        for (final tripExp in tripExpenses) {
          await txn.insert('trip_expenses', tripExp.toMap());
        }
        for (final settlement in tripSettlements) {
          await txn.insert('trip_settlements', settlement.toMap());
        }
        for (final income in monthlyIncomes) {
          await txn.insert(
            'monthly_incomes',
            income.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        for (final ccExp in creditCardExpenses) {
          await txn.insert('credit_card_expenses', ccExp.toMap());
        }
        return;
      }

      // Merge mode: match categories by name, deduplicate expenses/reports/trips.
      final existingCats =
          (await txn.query('categories')).map(ExpenseCategory.fromMap).toList();
      final existingCatByName = <String, ExpenseCategory>{
        for (final cat in existingCats) cat.name.trim().toLowerCase(): cat,
      };
      final categoryIdMap = <int, int>{};

      for (final incoming in categories) {
        final key = incoming.name.trim().toLowerCase();
        final existing = existingCatByName[key];
        if (existing != null && existing.id != null) {
          if (incoming.id != null) {
            categoryIdMap[incoming.id!] = existing.id!;
          }
          if (existing.monthlyBudget == null && incoming.monthlyBudget != null) {
            await txn.update(
              'categories',
              {'monthlyBudget': incoming.monthlyBudget},
              where: 'id = ?',
              whereArgs: [existing.id],
            );
          }
        } else {
          final insertMap = incoming.toMap()..remove('id');
          final newId = await txn.insert('categories', insertMap);
          final created = incoming.copyWith(id: newId);
          existingCatByName[key] = created;
          if (incoming.id != null) {
            categoryIdMap[incoming.id!] = newId;
          }
        }
      }

      final existingExpenses =
          (await txn.query('expenses')).map(ExpenseItem.fromMap).toList();
      final expenseSignatures = <String>{
        for (final e in existingExpenses)
          '${e.categoryId}|${e.amount}|${e.date.toIso8601String()}|${e.note}',
      };
      for (final exp in expenses) {
        final mappedCatId = categoryIdMap[exp.categoryId];
        if (mappedCatId == null) continue;
        final sig =
            '$mappedCatId|${exp.amount}|${exp.date.toIso8601String()}|${exp.note}';
        if (expenseSignatures.add(sig)) {
          await txn.insert(
            'expenses',
            ExpenseItem(
              categoryId: mappedCatId,
              amount: exp.amount,
              date: exp.date,
              note: exp.note,
            ).toMap()
              ..remove('id'),
          );
        }
      }

      final existingSummaries = (await txn.query('report_summaries'))
          .map(ReportSummary.fromMap)
          .toList();
      final existingFileNames = {
        for (final s in existingSummaries) s.fileName,
      };
      final summaryIdMap = <int, int>{};
      for (final summary in reportSummaries) {
        if (existingFileNames.contains(summary.fileName)) continue;
        final newSummaryId = await txn.insert(
          'report_summaries',
          summary.toMap()..remove('id'),
        );
        existingFileNames.add(summary.fileName);
        if (summary.id != null) {
          summaryIdMap[summary.id!] = newSummaryId;
        }
      }

      for (final stat in categoryReportStats) {
        final mappedSummaryId = summaryIdMap[stat.summaryId];
        if (mappedSummaryId == null) continue;
        final mappedCatId =
            stat.categoryId != null ? categoryIdMap[stat.categoryId!] : null;
        await txn.insert(
          'category_report_stats',
          CategoryReportStat(
            summaryId: mappedSummaryId,
            categoryId: mappedCatId,
            categoryName: stat.categoryName,
            totalAmount: stat.totalAmount,
            transactionCount: stat.transactionCount,
            avgAmount: stat.avgAmount,
            budgetAmount: stat.budgetAmount,
          ).toMap()
            ..remove('id'),
        );
      }

      final existingTrips =
          (await txn.query('trips')).map(Trip.fromMap).toList();
      final existingTripByKey = <String, Trip>{
        for (final t in existingTrips)
          '${t.name.trim().toLowerCase()}|${t.startDate.toIso8601String()}|${t.createdAt.toIso8601String()}':
              t,
      };
      final tripIdMap = <int, int>{};
      for (final trip in trips) {
        final key =
            '${trip.name.trim().toLowerCase()}|${trip.startDate.toIso8601String()}|${trip.createdAt.toIso8601String()}';
        final existing = existingTripByKey[key];
        if (existing != null && existing.id != null) {
          if (trip.id != null) {
            tripIdMap[trip.id!] = existing.id!;
          }
        } else {
          final newTripId = await txn.insert(
            'trips',
            trip.copyWith(clearSettledExpenseId: true).toMap()..remove('id'),
          );
          if (trip.id != null) {
            tripIdMap[trip.id!] = newTripId;
          }
        }
      }

      final existingTripExpenses =
          (await txn.query('trip_expenses')).map(TripExpense.fromMap).toList();
      final tripExpSigs = <String>{
        for (final te in existingTripExpenses)
          '${te.tripId}|${te.categoryId}|${te.amount}|${te.date.toIso8601String()}|${te.note}|${te.splitMode.name}|${te.paidBy}|${te.isSettled}',
      };
      for (final te in tripExpenses) {
        final mappedTripId = tripIdMap[te.tripId];
        final mappedCatId = categoryIdMap[te.categoryId];
        if (mappedTripId == null || mappedCatId == null) continue;
        final sig =
            '$mappedTripId|$mappedCatId|${te.amount}|${te.date.toIso8601String()}|${te.note}|${te.splitMode.name}|${te.paidBy}|${te.isSettled}';
        if (tripExpSigs.add(sig)) {
          await txn.insert(
            'trip_expenses',
            TripExpense(
              tripId: mappedTripId,
              categoryId: mappedCatId,
              amount: te.amount,
              date: te.date,
              note: te.note,
              splitMode: te.splitMode,
              paidBy: te.paidBy,
              isSettled: te.isSettled,
              receiptImagePath: te.receiptImagePath,
            ).toMap()
              ..remove('id'),
          );
        }
      }

      if (tripSettlements.isNotEmpty) {
        final existingSettlements = (await txn.query('trip_settlements'))
            .map(TripSettlementPayment.fromMap)
            .toList();
        final settleSigs = {
          for (final s in existingSettlements)
            '${s.tripId}|${s.fromMember}|${s.toMember}|${s.amount}|${s.date.toIso8601String()}',
        };
        for (final s in tripSettlements) {
          final mappedTripId = tripIdMap[s.tripId];
          if (mappedTripId == null) continue;
          final sig =
              '$mappedTripId|${s.fromMember}|${s.toMember}|${s.amount}|${s.date.toIso8601String()}';
          if (settleSigs.add(sig)) {
            await txn.insert(
              'trip_settlements',
              TripSettlementPayment(
                tripId: mappedTripId,
                fromMember: s.fromMember,
                toMember: s.toMember,
                amount: s.amount,
                date: s.date,
                note: s.note,
              ).toMap()
                ..remove('id'),
            );
          }
        }
      }

      if (monthlyIncomes.isNotEmpty) {
        final existingIncomes = (await txn.query('monthly_incomes'))
            .map(MonthlyIncome.fromMap)
            .toList();
        final existingMonthKeys = {
          for (final i in existingIncomes) i.monthKey,
        };
        for (final income in monthlyIncomes) {
          if (existingMonthKeys.add(income.monthKey)) {
            await txn.insert(
              'monthly_incomes',
              income.toMap(),
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
      }

      if (creditCardExpenses.isNotEmpty) {
        final existingCc = (await txn.query('credit_card_expenses'))
            .map(CreditCardExpense.fromMap)
            .toList();
        final ccSigs = {
          for (final c in existingCc)
            '${c.categoryId}|${c.amount}|${c.date.toIso8601String()}|${c.note}|${c.billingMonthKey}',
        };
        for (final cc in creditCardExpenses) {
          final mappedCatId = categoryIdMap[cc.categoryId];
          if (mappedCatId == null) continue;
          final sig =
              '$mappedCatId|${cc.amount}|${cc.date.toIso8601String()}|${cc.note}|${cc.billingMonthKey}';
          if (ccSigs.add(sig)) {
            await txn.insert(
              'credit_card_expenses',
              CreditCardExpense(
                categoryId: mappedCatId,
                amount: cc.amount,
                date: cc.date,
                note: cc.note,
                billingMonthKey: cc.billingMonthKey,
                isPaid: cc.isPaid,
                paidAt: cc.paidAt,
              ).toMap()
                ..remove('id'),
            );
          }
        }
      }
    });
  }

  Future<void> close() async {
    final db = await instance.database;
    db.close();
  }
}
