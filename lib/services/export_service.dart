import 'dart:io';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart';
import '../database/db_helper.dart';

class ExportService {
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
      return; // Nothing to export
    }

    // Fetch categories for mapping names
    final categoriesMap = <int, String>{};
    final categoriesData = await db.query('categories');
    for (var cat in categoriesData) {
      categoriesMap[cat['id'] as int] = cat['name'] as String;
    }

    // Create Excel file
    var excel = Excel.createExcel();
    Sheet sheetObject = excel['Expenses'];
    excel.setDefaultSheet('Expenses');

    // Headers
    sheetObject.appendRow([
      TextCellValue('ID'),
      TextCellValue('Category'),
      TextCellValue('Amount'),
      TextCellValue('Date'),
      TextCellValue('Note'),
    ]);

    // Add rows
    for (var expense in oldExpenses) {
      final categoryName = categoriesMap[expense['categoryId'] as int] ?? 'Unknown';
      sheetObject.appendRow([
        IntCellValue(expense['id'] as int),
        TextCellValue(categoryName),
        DoubleCellValue((expense['amount'] as num).toDouble()),
        TextCellValue(expense['date'] as String),
        TextCellValue(expense['note'] as String),
      ]);
    }

    // Save to device
    final directory = await getApplicationDocumentsDirectory();
    // Use the month of the oldest expense for the filename
    final oldestDate = DateTime.parse(oldExpenses.first['date'] as String);
    final filename = 'expenses_export_${oldestDate.year}_${oldestDate.month}.xlsx';
    final filePath = join(directory.path, filename);

    final fileBytes = excel.save();
    if (fileBytes != null) {
      File(filePath)
        ..createSync(recursive: true)
        ..writeAsBytesSync(fileBytes);

      // Delete exported records
      for (var expense in oldExpenses) {
        await dbHelper.deleteExpense(expense['id'] as int);
      }
    }
  }

  static Future<String?> exportDateRange(DateTime startDate, DateTime endDate) async {
    final dbHelper = DatabaseHelper.instance;
    final db = await dbHelper.database;

    // Query expenses within date range
    final expenses = await db.query(
      'expenses',
      where: 'date >= ? AND date <= ?',
      whereArgs: [startDate.toIso8601String(), endDate.toIso8601String()],
      orderBy: 'date ASC',
    );

    if (expenses.isEmpty) {
      return null; // Nothing to export
    }

    // Fetch categories for mapping names
    final categoriesMap = <int, String>{};
    final categoriesData = await db.query('categories');
    for (var cat in categoriesData) {
      categoriesMap[cat['id'] as int] = cat['name'] as String;
    }

    // Create Excel file
    var excel = Excel.createExcel();
    Sheet sheetObject = excel['Expenses'];
    excel.setDefaultSheet('Expenses');

    // Headers
    sheetObject.appendRow([
      TextCellValue('ID'),
      TextCellValue('Category'),
      TextCellValue('Amount'),
      TextCellValue('Date'),
      TextCellValue('Note'),
    ]);

    // Add rows
    for (var expense in expenses) {
      final categoryName = categoriesMap[expense['categoryId'] as int] ?? 'Unknown';
      sheetObject.appendRow([
        IntCellValue(expense['id'] as int),
        TextCellValue(categoryName),
        DoubleCellValue((expense['amount'] as num).toDouble()),
        TextCellValue(expense['date'] as String),
        TextCellValue(expense['note'] as String),
      ]);
    }

    // Save to device
    final directory = await getApplicationDocumentsDirectory();
    final filename = 'expenses_export_${startDate.year}${startDate.month}${startDate.day}_to_${endDate.year}${endDate.month}${endDate.day}.xlsx';
    final filePath = join(directory.path, filename);

    final fileBytes = excel.save();
    if (fileBytes != null) {
      File(filePath)
        ..createSync(recursive: true)
        ..writeAsBytesSync(fileBytes);
      return filePath;
    }
    return null;
  }
}
