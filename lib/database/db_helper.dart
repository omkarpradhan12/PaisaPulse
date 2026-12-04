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
      version: 2,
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
  monthlyBudget REAL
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

  Future<void> close() async {
    final db = await instance.database;
    db.close();
  }
}
