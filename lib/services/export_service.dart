import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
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

  static Future<void> checkAndExportPreviousMonth() async {
    final dbHelper = DatabaseHelper.instance;
    final db = await dbHelper.database;

    final now = DateTime.now();
    final firstDayOfCurrentMonth = DateTime(now.year, now.month, 1);

    // Query expenses older than the current month
    final oldExpenses = await db.query(
      'expenses',
      where: 'date < ?',
      whereArgs: [firstDayOfCurrentMonth.toIso8601String()],
      orderBy: 'date ASC',
    );

    if (oldExpenses.isEmpty) {
      return;
    }

    final categoriesMap = await _readCategoriesMap(db);
    final groupedByMonth = <String, List<Map<String, Object?>>>{};

    for (final expense in oldExpenses) {
      final date = DateTime.parse(expense['date'] as String);
      final key = '${date.year}_${date.month}';
      groupedByMonth.putIfAbsent(key, () => []).add(expense);
    }

    final directory = await getApplicationDocumentsDirectory();

    for (final entry in groupedByMonth.entries) {
      final monthExpenses = entry.value;
      final firstDate = DateTime.parse(monthExpenses.first['date'] as String);
      final baseName = 'expenses_export_${firstDate.year}_${firstDate.month.toString().padLeft(2, '0')}';
      final filePath = _uniqueExportPath(directory.path, baseName);

      final bytes = _buildExcelBytes(monthExpenses, categoriesMap);
      if (bytes == null) continue;

      File(filePath)
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);

      final batch = db.batch();
      for (final expense in monthExpenses) {
        batch.delete('expenses', where: 'id = ?', whereArgs: [expense['id']]);
      }
      await batch.commit(noResult: true);
    }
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

    final categoriesMap = await _readCategoriesMap(db);
    final bytes = _buildExcelBytes(expenses, categoriesMap);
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

    final sheet = excelBook.tables['Expenses'] ?? excelBook.tables.values.first;
    final categories = List<ExpenseCategory>.from(existingCategories);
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
    return parseExcelBytes(Uint8List.fromList(bytes), liveCategories) ??
        ParsedExportedReport(
          expenses: const [],
          categories: List<ExpenseCategory>.from(liveCategories),
          categoryTotals: const {},
          totalAmount: 0,
          rowCount: 0,
        );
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

    return _encodeExpenseRows(rows);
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
    return renamed.path;
  }

  static Future<void> deleteExportedReport(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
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

  static Future<Map<int, String>> _readCategoriesMap(dynamic db) async {
    final categoriesMap = <int, String>{};
    final categoriesData = await db.query('categories');
    for (final cat in categoriesData) {
      categoriesMap[cat['id'] as int] = cat['name'] as String;
    }
    return categoriesMap;
  }

  static List<int>? _buildExcelBytes(
    List<Map<String, Object?>> expenses,
    Map<int, String> categoriesMap,
  ) {
    final rows = expenses.map((expense) {
      final categoryName = categoriesMap[expense['categoryId'] as int] ?? 'Unknown';
      return (
        id: expense['id'] as int,
        categoryName: categoryName,
        amount: (expense['amount'] as num).toDouble(),
        isoDate: expense['date'] as String,
        note: (expense['note'] as String?) ?? '',
      );
    }).toList();
    return _encodeExpenseRows(rows);
  }

  static List<int>? _encodeExpenseRows(
    List<({int id, String categoryName, double amount, String isoDate, String note})> rows,
  ) {
    final excel = Excel.createExcel();
    final sheetObject = excel['Expenses'];
    excel.setDefaultSheet('Expenses');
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
