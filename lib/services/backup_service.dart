import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/db_helper.dart';
import '../main.dart';
import '../models.dart';

enum BackupRestoreMode { replace, merge }

class ExportedFileBackup {
  final String fileName;
  final Uint8List bytes;

  const ExportedFileBackup({required this.fileName, required this.bytes});
}

class ParsedBackup {
  final int schemaVersion;
  final DateTime exportedAt;
  final List<ExpenseCategory> categories;
  final List<ExpenseItem> expenses;
  final List<ReportSummary> reportSummaries;
  final List<CategoryReportStat> categoryReportStats;
  final List<Trip> trips;
  final List<TripExpense> tripExpenses;
  final List<MonthlyIncome> monthlyIncomes;
  final Map<String, dynamic> preferences;
  final List<ExportedFileBackup> exportedFiles;

  const ParsedBackup({
    required this.schemaVersion,
    required this.exportedAt,
    required this.categories,
    required this.expenses,
    required this.reportSummaries,
    required this.categoryReportStats,
    required this.trips,
    required this.tripExpenses,
    this.monthlyIncomes = const [],
    required this.preferences,
    required this.exportedFiles,
  });
}

class BackupService {
  static const MethodChannel _backupChannel =
      MethodChannel('com.example.paisa_pulse/backup');
  static const int currentBackupVersion = 2;

  static Future<String> buildBackupJson({bool includeXlsxFiles = true}) async {
    final db = DatabaseHelper.instance;
    final categories = await db.readAllCategories();
    final expenses = await db.readAllExpenses();
    final reportSummaries = await db.readReportSummaries();
    final categoryStats = await db.readAllCategoryStats();
    final trips = await db.readAllTrips();
    final tripExpenses = await db.readAllTripExpenses();
    final monthlyIncomes = await db.readAllMonthlyIncomes();

    final prefs = await SharedPreferences.getInstance();
    final preferences = <String, dynamic>{
      if (prefs.containsKey('userName')) 'userName': prefs.getString('userName'),
      if (prefs.containsKey('dashboardChartType'))
        'dashboardChartType': prefs.getString('dashboardChartType'),
      'themeMode': themeNotifier.value == ThemeMode.light ? 'light' : 'dark',
    };

    final exportedFiles = <Map<String, String>>[];
    if (includeXlsxFiles) {
      final dir = await getApplicationDocumentsDirectory();
      if (dir.existsSync()) {
        final xlsxFiles = dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.xlsx'));
        for (final file in xlsxFiles) {
          exportedFiles.add({
            'fileName': p.basename(file.path),
            'bytesBase64': base64Encode(file.readAsBytesSync()),
          });
        }
      }
    }

    final payload = <String, dynamic>{
      'app': 'PaisaPulse',
      'backupVersion': currentBackupVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'categories': categories.map((c) => c.toMap()).toList(),
      'expenses': expenses.map((e) => e.toMap()).toList(),
      'reportSummaries': reportSummaries.map((s) => s.toMap()).toList(),
      'categoryReportStats': categoryStats.map((st) => st.toMap()).toList(),
      'trips': trips.map((t) => t.toMap()).toList(),
      'tripExpenses': tripExpenses.map((te) => te.toMap()).toList(),
      'monthlyIncomes': monthlyIncomes.map((i) => i.toMap()).toList(),
      'preferences': preferences,
      'exportedFiles': exportedFiles,
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static String defaultBackupFileName() {
    return 'paisapulse_backup_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.json';
  }

  static Future<void> shareBackup() async {
    final jsonStr = await buildBackupJson();
    final tempDir = await getTemporaryDirectory();
    final filePath = p.join(tempDir.path, defaultBackupFileName());
    File(filePath)
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonStr, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(filePath, mimeType: 'application/json')],
        subject: 'PaisaPulse Backup',
      ),
    );
  }

  static Future<bool> saveBackupToDevice() async {
    final jsonStr = await buildBackupJson();
    final saved = await _backupChannel.invokeMethod<bool>(
      'saveBackupFile',
      {
        'fileName': defaultBackupFileName(),
        'content': jsonStr,
      },
    );
    return saved ?? false;
  }

  static Future<String?> pickBackupFileJson() async {
    return await _backupChannel.invokeMethod<String>('pickBackupFile');
  }

  static ParsedBackup parseAndValidateBackup(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup file must contain a JSON object.');
    }
    if (decoded['app'] != 'PaisaPulse') {
      throw const FormatException('This file is not a valid PaisaPulse backup.');
    }
    final version = decoded['backupVersion'];
    if (version is! int || version < 1 || version > currentBackupVersion) {
      throw FormatException('Unsupported backup version: $version');
    }

    final exportedAtRaw = decoded['exportedAt'] as String?;
    final exportedAt = exportedAtRaw != null
        ? (DateTime.tryParse(exportedAtRaw) ?? DateTime.now())
        : DateTime.now();

    List<Map<String, dynamic>> readList(String key) {
      final raw = decoded[key];
      if (raw == null) return const [];
      if (raw is! List) {
        throw FormatException('Invalid "$key" list in backup.');
      }
      return raw
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    }

    final categories =
        readList('categories').map(ExpenseCategory.fromMap).toList();
    final expenses = readList('expenses').map(ExpenseItem.fromMap).toList();
    final reportSummaries =
        readList('reportSummaries').map(ReportSummary.fromMap).toList();
    final categoryReportStats = readList('categoryReportStats')
        .map(CategoryReportStat.fromMap)
        .toList();
    final trips = readList('trips').map(Trip.fromMap).toList();
    final tripExpenses =
        readList('tripExpenses').map(TripExpense.fromMap).toList();
    final monthlyIncomes =
        readList('monthlyIncomes').map(MonthlyIncome.fromMap).toList();

    final prefsRaw = decoded['preferences'];
    final preferences = prefsRaw is Map
        ? Map<String, dynamic>.from(prefsRaw)
        : <String, dynamic>{};

    final exportedFiles = <ExportedFileBackup>[];
    for (final fileMap in readList('exportedFiles')) {
      final name = p.basename((fileMap['fileName'] as String? ?? '').trim());
      final b64 = fileMap['bytesBase64'] as String?;
      if (name.isEmpty || b64 == null || !name.toLowerCase().endsWith('.xlsx')) {
        continue;
      }
      exportedFiles.add(
        ExportedFileBackup(fileName: name, bytes: base64Decode(b64)),
      );
    }

    return ParsedBackup(
      schemaVersion: version,
      exportedAt: exportedAt,
      categories: categories,
      expenses: expenses,
      reportSummaries: reportSummaries,
      categoryReportStats: categoryReportStats,
      trips: trips,
      tripExpenses: tripExpenses,
      monthlyIncomes: monthlyIncomes,
      preferences: preferences,
      exportedFiles: exportedFiles,
    );
  }

  static Future<void> restoreBackup(
    ParsedBackup backup, {
    required BackupRestoreMode mode,
  }) async {
    final replace = mode == BackupRestoreMode.replace;

    await DatabaseHelper.instance.restoreBackupData(
      categories: backup.categories,
      expenses: backup.expenses,
      reportSummaries: backup.reportSummaries,
      categoryReportStats: backup.categoryReportStats,
      trips: backup.trips,
      tripExpenses: backup.tripExpenses,
      monthlyIncomes: backup.monthlyIncomes,
      replaceExisting: replace,
    );

    final dir = await getApplicationDocumentsDirectory();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    if (replace) {
      for (final existing in dir.listSync().whereType<File>()) {
        if (existing.path.toLowerCase().endsWith('.xlsx')) {
          existing.deleteSync();
        }
      }
    }
    for (final fileBackup in backup.exportedFiles) {
      final targetPath = p.join(dir.path, fileBackup.fileName);
      final target = File(targetPath);
      if (replace || !target.existsSync()) {
        target
          ..createSync(recursive: true)
          ..writeAsBytesSync(fileBackup.bytes, flush: true);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final userName = backup.preferences['userName'] as String?;
    if (userName != null && userName.trim().isNotEmpty && (replace || !prefs.containsKey('userName'))) {
      await prefs.setString('userName', userName.trim());
    }
    final chartType = backup.preferences['dashboardChartType'] as String?;
    if (chartType != null && (replace || !prefs.containsKey('dashboardChartType'))) {
      await prefs.setString('dashboardChartType', chartType);
    }
    if (replace) {
      final theme = backup.preferences['themeMode'] as String?;
      if (theme == 'light') {
        themeNotifier.value = ThemeMode.light;
      } else if (theme == 'dark') {
        themeNotifier.value = ThemeMode.dark;
      }
    }
  }
}
