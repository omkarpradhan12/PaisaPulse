import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/db_helper.dart';
import '../models.dart';

class ParsedExportedReport {
  final List<ExpenseItem> expenses;
  final List<ExpenseCategory> categories;
  final Map<int, double> categoryTotals;
  final double totalAmount;
  final int rowCount;

  const ParsedExportedReport({
    required this.expenses,
    required this.categories,
    required this.categoryTotals,
    required this.totalAmount,
    required this.rowCount,
  });
}

class ExportService {
  static const String expensesSheetName = 'Expenses';
  static const String categorySummarySheetName = 'Category Summary';
  static const String pendingBudgetReviewKey = 'pendingBudgetReviewMonth';
  static const String dismissedBudgetReviewKey = 'dismissedBudgetReviewMonth';
  static const String pendingIncomePromptKey = 'pendingMonthlyIncomeMonth';
  static const String dismissedIncomePromptKey = 'dismissedMonthlyIncomeMonth';

  static String monthKeyFor(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';

  static const List<int> _fallbackPalette = [
    0xFF00C458,
    0xFF1E88E5,
    0xFFE53935,
    0xFFFFB300,
    0xFF8E24AA,
    0xFF00ACC1,
    0xFFD81B60,
    0xFF455A64,
  ];

  static Future<bool> checkAndExportPreviousMonth({DateTime? nowOverride}) async {
    final dbHelper = DatabaseHelper.instance;
    final db = await dbHelper.database;

    final now = nowOverride ?? DateTime.now();
    final firstDayOfCurrentMonth = DateTime(now.year, now.month, 1);

    // Query expenses older than the current month
    final oldExpenses = await db.query(
      'expenses',
      where: 'date < ?',
      whereArgs: [firstDayOfCurrentMonth.toIso8601String()],
      orderBy: 'date ASC',
    );

    if (oldExpenses.isEmpty) {
      return false;
    }

    final categories = await dbHelper.readAllCategories();
    final categoriesById = <int, ExpenseCategory>{
      for (final cat in categories)
        if (cat.id != null) cat.id!: cat,
    };
    final groupedByMonth = <String, List<Map<String, Object?>>>{};

    for (final expense in oldExpenses) {
      final date = DateTime.parse(expense['date'] as String);
      final key = '${date.year}_${date.month}';
      groupedByMonth.putIfAbsent(key, () => []).add(expense);
    }

    final directory = await getApplicationDocumentsDirectory();
    var exportedAny = false;

    for (final entry in groupedByMonth.entries) {
      final monthExpenses = entry.value;
      final firstDate = DateTime.parse(monthExpenses.first['date'] as String);
      final monthStr = firstDate.month.toString().padLeft(2, '0');
      final baseName = 'expenses_export_${firstDate.year}_$monthStr';
      final filePath = _uniqueExportPath(directory.path, baseName);

      final itemRows = _mapsToExpenseItems(monthExpenses, categoriesById);
      final bytes = buildExcelBytesFromItems(itemRows, categories);
      if (bytes == null) continue;

      File(filePath)
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);

      await recordReportSummary(
        dbHelper,
        filePath: filePath,
        periodKey: '${firstDate.year}-$monthStr',
        expenses: itemRows,
        categories: categories,
        isAutoMonthly: true,
      );

      final batch = db.batch();
      for (final expense in monthExpenses) {
        batch.delete('expenses', where: 'id = ?', whereArgs: [expense['id']]);
      }
      await batch.commit(noResult: true);
      exportedAny = true;
    }

    if (exportedAny) {
      final currentMonthKey = monthKeyFor(now);
      final prefs = await SharedPreferences.getInstance();
      final dismissedMonth = prefs.getString(dismissedBudgetReviewKey);
      if (dismissedMonth != currentMonthKey) {
        await prefs.setString(pendingBudgetReviewKey, currentMonthKey);
      }
      final dismissedIncomeMonth = prefs.getString(dismissedIncomePromptKey);
      if (dismissedIncomeMonth != currentMonthKey) {
        await prefs.setString(pendingIncomePromptKey, currentMonthKey);
      }
    }

    return exportedAny;
  }

  static Future<String?> exportDateRange(
    DateTime startDate,
    DateTime endDate, {
    String? customName,
  }) async {
    final dbHelper = DatabaseHelper.instance;
    final db = await dbHelper.database;

    final rangeStart = DateTime(startDate.year, startDate.month, startDate.day);
    final rangeEndExclusive = DateTime(endDate.year, endDate.month, endDate.day).add(const Duration(days: 1));

    final expenses = await db.query(
      'expenses',
      where: 'date >= ? AND date < ?',
      whereArgs: [rangeStart.toIso8601String(), rangeEndExclusive.toIso8601String()],
      orderBy: 'date ASC',
    );

    if (expenses.isEmpty) {
      return null;
    }

    final categories = await dbHelper.readAllCategories();
    final categoriesById = <int, ExpenseCategory>{
      for (final cat in categories)
        if (cat.id != null) cat.id!: cat,
    };
    final itemRows = _mapsToExpenseItems(expenses, categoriesById);
    final bytes = buildExcelBytesFromItems(itemRows, categories);
    if (bytes == null) {
      return null;
    }

    final directory = await getApplicationDocumentsDirectory();
    final sanitizedCustom = sanitizeFileStem(customName ?? '');
    final defaultStem =
        'expenses_export_${DateFormat('yyyyMMdd').format(rangeStart)}_to_${DateFormat('yyyyMMdd').format(endDate)}';
    final stem = sanitizedCustom.isNotEmpty ? sanitizedCustom : defaultStem;
    final filePath = _uniqueExportPath(directory.path, stem);

    File(filePath)
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);

    final periodKey =
        rangeStart.year == endDate.year && rangeStart.month == endDate.month
            ? '${rangeStart.year}-${rangeStart.month.toString().padLeft(2, '0')}'
            : '${DateFormat('yyyyMMdd').format(rangeStart)}_${DateFormat('yyyyMMdd').format(endDate)}';

    await recordReportSummary(
      dbHelper,
      filePath: filePath,
      periodKey: periodKey,
      expenses: itemRows,
      categories: categories,
      isAutoMonthly: false,
    );

    return filePath;
  }

  static Future<ParsedExportedReport?> loadExportedReport(
    String filePath,
    List<ExpenseCategory> existingCategories,
  ) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      return null;
    }
    final bytes = file.readAsBytesSync();
    return parseExcelBytes(bytes, existingCategories);
  }

  static ParsedExportedReport? parseExcelBytes(
    Uint8List bytes,
    List<ExpenseCategory> existingCategories,
  ) {
    final excelBook = Excel.decodeBytes(bytes);
    if (excelBook.tables.isEmpty) {
      return null;
    }

    final sheet =
        excelBook.tables[expensesSheetName] ?? excelBook.tables.values.first;
    final sheetBudgets = _readSummarySheetBudgets(excelBook);

    final categories = existingCategories
        .map((cat) {
          final key = cat.name.trim().toLowerCase();
          if (sheetBudgets.containsKey(key)) {
            final savedBudget = sheetBudgets[key];
            return savedBudget == null
                ? cat.copyWith(clearMonthlyBudget: true)
                : cat.copyWith(monthlyBudget: savedBudget);
          }
          return cat;
        })
        .toList();
    final categoryByName = <String, ExpenseCategory>{
      for (final cat in categories) cat.name.trim().toLowerCase(): cat,
    };

    int nextSyntheticId = -1;
    int paletteIndex = 0;
    final parsedExpenses = <ExpenseItem>[];
    final categoryTotals = <int, double>{};
    double totalAmount = 0;

    for (final row in sheet.rows.skip(1)) {
      if (row.isEmpty) continue;

      final amount = _readDouble(row.length > 2 ? row[2]?.value : null);
      if (amount == null) continue;

      final id = _readInt(row.isNotEmpty ? row[0]?.value : null);
      final rawCatName = _readString(row.length > 1 ? row[1]?.value : null).trim();
      final catName = rawCatName.isEmpty ? 'Other' : rawCatName;
      final date = _readDate(row.length > 3 ? row[3]?.value : null) ?? DateTime.now();
      final note = _readString(row.length > 4 ? row[4]?.value : null);

      final catKey = catName.toLowerCase();
      var category = categoryByName[catKey];
      if (category == null || category.id == null) {
        final syntheticId = nextSyntheticId--;
        category = ExpenseCategory(
          id: syntheticId,
          name: catName,
          colorValue: _fallbackPalette[paletteIndex++ % _fallbackPalette.length],
          iconCodePoint: Icons.category.codePoint,
          monthlyBudget: sheetBudgets[catKey],
        );
        categoryByName[catKey] = category;
        categories.add(category);
      }

      final catId = category.id!;
      parsedExpenses.add(
        ExpenseItem(
          id: id,
          categoryId: catId,
          amount: amount,
          date: date,
          note: note,
          category: category,
        ),
      );

      totalAmount += amount;
      categoryTotals[catId] = (categoryTotals[catId] ?? 0) + amount;
    }

    parsedExpenses.sort((a, b) => b.date.compareTo(a.date));

    return ParsedExportedReport(
      expenses: parsedExpenses,
      categories: categories,
      categoryTotals: categoryTotals,
      totalAmount: totalAmount,
      rowCount: parsedExpenses.length,
    );
  }

  static Future<ParsedExportedReport> saveExportedReport(
    String filePath,
    List<ExpenseItem> expenses,
    List<ExpenseCategory> reportCategories,
    List<ExpenseCategory> liveCategories,
  ) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw const FileSystemException('Exported report file does not exist');
    }

    final bytes = buildExcelBytesFromItems(expenses, reportCategories);
    if (bytes == null) {
      throw StateError('Failed to encode Excel report');
    }

    file.writeAsBytesSync(bytes, flush: true);
    final parsed = parseExcelBytes(Uint8List.fromList(bytes), liveCategories) ??
        ParsedExportedReport(
          expenses: const [],
          categories: List<ExpenseCategory>.from(liveCategories),
          categoryTotals: const {},
          totalAmount: 0,
          rowCount: 0,
        );

    final fileName = p.basename(filePath);
    final periodMatch =
        RegExp(r'(\d{4})[_-](\d{2})').firstMatch(fileName);
    final periodKey = periodMatch != null
        ? '${periodMatch.group(1)}-${periodMatch.group(2)}'
        : p.basenameWithoutExtension(filePath);
    final isAutoMonthly =
        fileName.toLowerCase().startsWith('expenses_export_') &&
            periodMatch != null;

    await recordReportSummary(
      DatabaseHelper.instance,
      filePath: filePath,
      periodKey: periodKey,
      expenses: parsed.expenses,
      categories: parsed.categories,
      isAutoMonthly: isAutoMonthly,
    );

    return parsed;
  }

  static Future<void> recordReportSummary(
    DatabaseHelper dbHelper, {
    required String filePath,
    required String periodKey,
    required List<ExpenseItem> expenses,
    required List<ExpenseCategory> categories,
    required bool isAutoMonthly,
  }) async {
    final categoryAggs = _aggregateCategoryStats(expenses, categories);
    final totalAmount =
        expenses.fold<double>(0, (sum, item) => sum + item.amount);
    final summary = ReportSummary(
      periodKey: periodKey,
      fileName: p.basename(filePath),
      exportedAt: DateTime.now(),
      totalAmount: totalAmount,
      transactionCount: expenses.length,
      isAutoMonthly: isAutoMonthly,
    );

    final stats = categoryAggs
        .map(
          (agg) => CategoryReportStat(
            summaryId: 0,
            categoryId: agg.categoryId,
            categoryName: agg.categoryName,
            totalAmount: agg.totalSpent,
            transactionCount: agg.txCount,
            avgAmount: agg.avgAmount,
            budgetAmount: agg.monthlyBudget,
          ),
        )
        .toList();

    await dbHelper.saveReportSummary(summary, stats);
  }

  static List<int>? buildExcelBytesFromItems(
    List<ExpenseItem> expenses,
    List<ExpenseCategory> categories,
  ) {
    final categoryNamesById = <int, String>{
      for (final cat in categories)
        if (cat.id != null) cat.id!: cat.name,
    };

    var maxId = 0;
    for (final exp in expenses) {
      if (exp.id != null && exp.id! > maxId) {
        maxId = exp.id!;
      }
    }
    var nextId = maxId + 1;
    final usedIds = <int>{};

    final sorted = List<ExpenseItem>.from(expenses)
      ..sort((a, b) => a.date.compareTo(b.date));

    final rows = sorted.map((exp) {
      var id = exp.id;
      if (id == null || id <= 0 || usedIds.contains(id)) {
        id = nextId++;
      }
      usedIds.add(id);

      final catName =
          categoryNamesById[exp.categoryId] ?? exp.category?.name ?? 'Unknown';
      return (
        id: id,
        categoryName: catName,
        amount: exp.amount,
        isoDate: exp.date.toIso8601String(),
        note: exp.note,
      );
    }).toList();

    final summaryRows = _aggregateCategoryStats(sorted, categories);
    return _encodeWorkbook(rows, summaryRows);
  }

  static Future<String> renameExportedReport(String oldPath, String newName) async {
    final file = File(oldPath);
    if (!await file.exists()) {
      throw const FileSystemException('Exported report file does not exist');
    }

    final stem = sanitizeFileStem(newName);
    if (stem.isEmpty) {
      throw ArgumentError('Report name cannot be empty');
    }

    final dir = p.dirname(oldPath);
    final currentStem = p.basenameWithoutExtension(oldPath);
    if (stem == currentStem) {
      return oldPath;
    }

    final newPath = _uniqueExportPath(dir, stem);
    final renamed = await file.rename(newPath);
    await DatabaseHelper.instance.renameReportSummary(
      p.basename(oldPath),
      p.basename(renamed.path),
    );
    return renamed.path;
  }

  static Future<void> deleteExportedReport(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
    await DatabaseHelper.instance.deleteReportSummaryByFileName(
      p.basename(filePath),
    );
  }

  static String sanitizeFileStem(String rawName) {
    var trimmed = rawName.trim();
    if (trimmed.toLowerCase().endsWith('.xlsx')) {
      trimmed = trimmed.substring(0, trimmed.length - 5);
    }
    return trimmed
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
  }

  static List<ExpenseItem> _mapsToExpenseItems(
    List<Map<String, Object?>> expenses,
    Map<int, ExpenseCategory> categoriesById,
  ) {
    return expenses.map((expense) {
      final categoryId = expense['categoryId'] as int;
      return ExpenseItem(
        id: expense['id'] as int?,
        categoryId: categoryId,
        amount: (expense['amount'] as num).toDouble(),
        date: DateTime.parse(expense['date'] as String),
        note: (expense['note'] as String?) ?? '',
        category: categoriesById[categoryId],
      );
    }).toList();
  }

  static List<({int? categoryId, String categoryName, double totalSpent, int txCount, double avgAmount, double? monthlyBudget})>
      _aggregateCategoryStats(
    List<ExpenseItem> expenses,
    List<ExpenseCategory> categories,
  ) {
    final categoriesById = <int, ExpenseCategory>{
      for (final cat in categories)
        if (cat.id != null) cat.id!: cat,
    };
    final totalsByKey = <String, double>{};
    final countsByKey = <String, int>{};
    final metaByKey = <String, ({int? id, String name, double? budget})>{};

    for (final cat in categories) {
      final key = cat.name.trim().toLowerCase();
      metaByKey[key] = (
        id: cat.id,
        name: cat.name,
        budget: cat.monthlyBudget,
      );
    }

    for (final exp in expenses) {
      final cat = categoriesById[exp.categoryId] ?? exp.category;
      final name = cat?.name ?? 'Unknown';
      final key = name.trim().toLowerCase();
      metaByKey.putIfAbsent(
        key,
        () => (id: cat?.id, name: name, budget: cat?.monthlyBudget),
      );
      totalsByKey[key] = (totalsByKey[key] ?? 0) + exp.amount;
      countsByKey[key] = (countsByKey[key] ?? 0) + 1;
    }

    final result = <({int? categoryId, String categoryName, double totalSpent, int txCount, double avgAmount, double? monthlyBudget})>[];
    for (final entry in metaByKey.entries) {
      final spent = totalsByKey[entry.key] ?? 0;
      final count = countsByKey[entry.key] ?? 0;
      final budget = entry.value.budget;
      if (count == 0 && budget == null) continue;

      result.add((
        categoryId: entry.value.id,
        categoryName: entry.value.name,
        totalSpent: spent,
        txCount: count,
        avgAmount: count > 0 ? spent / count : 0,
        monthlyBudget: budget,
      ));
    }

    result.sort((a, b) {
      final cmp = b.totalSpent.compareTo(a.totalSpent);
      return cmp != 0 ? cmp : a.categoryName.compareTo(b.categoryName);
    });
    return result;
  }

  static Map<String, double?> _readSummarySheetBudgets(Excel excelBook) {
    final summarySheet = excelBook.tables[categorySummarySheetName];
    if (summarySheet == null) return const {};

    final budgets = <String, double?>{};
    for (final row in summarySheet.rows.skip(1)) {
      if (row.isEmpty) continue;
      final catName = _readString(row[0]?.value).trim();
      if (catName.isEmpty || catName.toUpperCase() == 'TOTAL') continue;
      final budget = row.length > 4 ? _readDouble(row[4]?.value) : null;
      budgets[catName.toLowerCase()] = budget;
    }
    return budgets;
  }

  static List<int>? _encodeWorkbook(
    List<({int id, String categoryName, double amount, String isoDate, String note})> rows,
    List<({int? categoryId, String categoryName, double totalSpent, int txCount, double avgAmount, double? monthlyBudget})> summaryRows,
  ) {
    final excel = Excel.createExcel();
    final sheetObject = excel[expensesSheetName];
    excel.setDefaultSheet(expensesSheetName);
    if (excel.sheets.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    sheetObject.appendRow([
      TextCellValue('ID'),
      TextCellValue('Category'),
      TextCellValue('Amount'),
      TextCellValue('Date'),
      TextCellValue('Note'),
    ]);

    for (final row in rows) {
      sheetObject.appendRow([
        IntCellValue(row.id),
        TextCellValue(row.categoryName),
        DoubleCellValue(row.amount),
        TextCellValue(row.isoDate),
        TextCellValue(row.note),
      ]);
    }

    final summarySheet = excel[categorySummarySheetName];
    summarySheet.appendRow([
      TextCellValue('Category'),
      TextCellValue('Total Spent'),
      TextCellValue('Transactions'),
      TextCellValue('Avg per Transaction'),
      TextCellValue('Monthly Budget'),
      TextCellValue('Status'),
    ]);

    double grandTotal = 0;
    int grandCount = 0;
    double grandBudget = 0;
    bool hasAnyBudget = false;

    for (final cat in summaryRows) {
      grandTotal += cat.totalSpent;
      grandCount += cat.txCount;
      if (cat.monthlyBudget != null) {
        grandBudget += cat.monthlyBudget!;
        hasAnyBudget = true;
      }
      final status = cat.monthlyBudget == null
          ? 'No Budget'
          : (cat.totalSpent > cat.monthlyBudget!
              ? 'Over Budget'
              : 'Within Budget');

      summarySheet.appendRow([
        TextCellValue(cat.categoryName),
        DoubleCellValue(cat.totalSpent),
        IntCellValue(cat.txCount),
        DoubleCellValue(double.parse(cat.avgAmount.toStringAsFixed(2))),
        cat.monthlyBudget != null
            ? DoubleCellValue(cat.monthlyBudget!)
            : TextCellValue(''),
        TextCellValue(status),
      ]);
    }

    if (summaryRows.isNotEmpty) {
      final overallStatus = !hasAnyBudget
          ? 'No Budget'
          : (grandTotal > grandBudget ? 'Over Budget' : 'Within Budget');
      summarySheet.appendRow([
        TextCellValue('TOTAL'),
        DoubleCellValue(grandTotal),
        IntCellValue(grandCount),
        DoubleCellValue(
          grandCount > 0
              ? double.parse((grandTotal / grandCount).toStringAsFixed(2))
              : 0,
        ),
        hasAnyBudget ? DoubleCellValue(grandBudget) : TextCellValue(''),
        TextCellValue(overallStatus),
      ]);
    }

    return excel.save();
  }

  static String _uniqueExportPath(String directoryPath, String stem) {
    var candidate = p.join(directoryPath, '$stem.xlsx');
    var counter = 2;
    while (File(candidate).existsSync()) {
      candidate = p.join(directoryPath, '${stem}_$counter.xlsx');
      counter++;
    }
    return candidate;
  }

  static double? _readDouble(CellValue? value) {
    return switch (value) {
      DoubleCellValue(:final value) => value,
      IntCellValue(:final value) => value.toDouble(),
      TextCellValue(:final value) => double.tryParse(value.toString().trim()),
      _ => null,
    };
  }

  static int? _readInt(CellValue? value) {
    return switch (value) {
      IntCellValue(:final value) => value,
      DoubleCellValue(:final value) => value.toInt(),
      TextCellValue(:final value) => int.tryParse(value.toString().trim()),
      _ => null,
    };
  }

  static String _readString(CellValue? value) {
    return switch (value) {
      TextCellValue(:final value) => value.toString(),
      IntCellValue(:final value) => value.toString(),
      DoubleCellValue(:final value) => value.toString(),
      DateCellValue() => value.asDateTimeLocal().toIso8601String(),
      DateTimeCellValue() => value.asDateTimeLocal().toIso8601String(),
      _ => '',
    };
  }

  static DateTime? _readDate(CellValue? value) {
    switch (value) {
      case DateTimeCellValue():
        return value.asDateTimeLocal();
      case DateCellValue():
        return value.asDateTimeLocal();
      case TextCellValue(:final value):
        final text = value.toString().trim();
        return DateTime.tryParse(text);
      default:
        return null;
    }
  }
}
