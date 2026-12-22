import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import '../theme.dart';
import '../models.dart';
import '../database/db_helper.dart';
import '../services/backup_service.dart';
import '../services/export_service.dart';
import '../services/widget_sync_service.dart';
import '../main.dart';
import '../widgets/category_transactions_sheet.dart';
import '../widgets/expense_editor_dialog.dart';
import '../widgets/interactive_pie_chart.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DashboardChartType { pie, bar, trend }
enum DashboardPageMode { glance, summary }

class ExportedReport {
  final String fileName;
  final String path;
  final DateTime modifiedAt;
  final int rowCount;
  final double totalAmount;

  const ExportedReport({
    required this.fileName,
    required this.path,
    required this.modifiedAt,
    this.rowCount = 0,
    this.totalAmount = 0,
  });
}

class DashboardScreen extends StatefulWidget {
  @visibleForTesting
  static bool suppressAutoIncomeDialogInTests = false;

  final VoidCallback? onViewAllPressed;
  final VoidCallback? onViewCcPressed;
  final VoidCallback? onDataRestored;

  const DashboardScreen({
    super.key,
    this.onViewAllPressed,
    this.onViewCcPressed,
    this.onDataRestored,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with WidgetsBindingObserver {
  final _dbHelper = DatabaseHelper.instance;
  List<ExpenseItem> _allLiveExpenses = [];
  List<ExpenseItem> _recentExpenses = [];
  List<ExpenseCategory> _categories = [];
  List<CreditCardExpense> _creditCardExpenses = [];
  double _totalExpenses = 0;
  int _transactionCount = 0;
  Map<int, double> _categoryTotals = {};
  String _userName = 'Spendthrift';
  DashboardChartType _chartType = DashboardChartType.pie;
  List<ExportedReport> _exportedReports = [];
  ExportedReport? _selectedExportedReport;
  ParsedExportedReport? _loadedReportData;
  bool _showAllReportTransactions = false;
  String? _pendingBudgetReviewMonth;
  List<CategoryBudgetSuggestion> _budgetSuggestions = [];
  MonthlyIncome? _currentMonthIncome;
  MonthlyIncome? _loadedReportIncome;
  bool _trendCumulative = false;
  bool _didCheckIncomePrompt = false;
  bool _isIncomeDialogOpen = false;
  DashboardPageMode _pageMode = DashboardPageMode.glance;
  bool _reportsExpanded = false;

  bool get _isViewingReport => _selectedExportedReport != null && _loadedReportData != null;
  double get _activeTotalExpenses => _isViewingReport ? _loadedReportData!.totalAmount : _totalExpenses;
  int get _activeTransactionCount => _isViewingReport ? _loadedReportData!.rowCount : _transactionCount;
  double get _activeAvgExpense => _activeTransactionCount > 0 ? _activeTotalExpenses / _activeTransactionCount : 0;
  Map<int, double> get _activeCategoryTotals => _isViewingReport ? _loadedReportData!.categoryTotals : _categoryTotals;
  List<ExpenseCategory> get _activeCategories => _isViewingReport ? _loadedReportData!.categories : _categories;
  List<ExpenseItem> get _activeAllExpenses => _isViewingReport ? _loadedReportData!.expenses : _allLiveExpenses;
  double? get _activeMonthlyIncome => _isViewingReport ? _loadedReportIncome?.amount : _currentMonthIncome?.amount;
  List<ExpenseItem> get _activeRecentExpenses => _isViewingReport
      ? (_showAllReportTransactions ? _loadedReportData!.expenses : _loadedReportData!.expenses.take(4).toList())
      : _recentExpenses;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPreferences();
    _loadData().then((_) => _maybePromptForMonthlyIncome());
    _loadPendingBudgetReview();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !DatabaseHelper.isTestMode) {
      ExportService.checkAndExportPreviousMonth().then((exported) {
        if (mounted) {
          _loadData().then((_) {
            if (exported) {
              _didCheckIncomePrompt = false;
              _maybePromptForMonthlyIncome();
              _loadPendingBudgetReview();
            }
          });
        }
      }).catchError((_) {});
    }
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final savedChart = prefs.getString('dashboardChartType');
    final chartType = DashboardChartType.values.firstWhere(
      (type) => type.name == savedChart,
      orElse: () => DashboardChartType.pie,
    );
    if (!mounted) return;
    setState(() {
      _userName = prefs.getString('userName') ?? 'Spendthrift';
      _chartType = chartType;
    });
  }

  Future<void> _setChartType(DashboardChartType type) async {
    setState(() {
      _chartType = type;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('dashboardChartType', type.name);
  }

  Future<void> _updateUserName(String newName) async {
    if (newName.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('userName', newName.trim());
    setState(() {
      _userName = newName.trim();
    });
  }

  void _showNameEditDialog() {
    final controller = TextEditingController(text: _userName);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.getCardColor(context),
        title: Text('Customize Name'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(hintText: 'Enter your preferred name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: AppTheme.getTextMuted(context))),
          ),
          ElevatedButton(
            onPressed: () {
              _updateUserName(controller.text);
              Navigator.pop(context);
            },
            child: Text('Save'),
          ),
        ],
      ),
    );
  }

  int _getDaysPassedInMonth() {
    final now = DateTime.now();
    return now.day;
  }

  Future<void> _loadData() async {
    final expenses = await _dbHelper.readAllExpenses();
    final categories = await _dbHelper.readAllCategories();
    final ccExpenses = await _dbHelper.readAllCreditCardExpenses();
    final currentIncome = await _dbHelper.readMonthlyIncome(
      ExportService.monthKeyFor(DateTime.now()),
    );

    double total = 0;
    Map<int, double> totalsByCat = {};
    for (var exp in expenses) {
      total += exp.amount;
      totalsByCat[exp.categoryId] = (totalsByCat[exp.categoryId] ?? 0) + exp.amount;
    }

    if (!mounted) return;
    setState(() {
      _categories = categories;
      _allLiveExpenses = expenses;
      _creditCardExpenses = ccExpenses;
      _recentExpenses = expenses.take(4).toList();
      _totalExpenses = total;
      _transactionCount = expenses.length;
      _categoryTotals = totalsByCat;
      _currentMonthIncome = currentIncome;
    });
    await _loadExportedReports();
    await WidgetSyncService.sync();
  }

  Future<void> _maybePromptForMonthlyIncome() async {
    if (_didCheckIncomePrompt ||
        _isIncomeDialogOpen ||
        _isViewingReport ||
        DashboardScreen.suppressAutoIncomeDialogInTests) {
      return;
    }
    _didCheckIncomePrompt = true;

    final now = DateTime.now();
    final monthKey = ExportService.monthKeyFor(now);
    final existing = await _dbHelper.readMonthlyIncome(monthKey);
    if (existing != null) return;

    final prefs = await SharedPreferences.getInstance();
    final dismissed = prefs.getString(ExportService.dismissedIncomePromptKey);
    if (dismissed == monthKey) return;

    final isFirstOfMonth = now.day == 1;
    final hasRolledOver =
        prefs.getString(ExportService.pendingIncomePromptKey) == monthKey;
    if (!isFirstOfMonth && !hasRolledOver) return;

    _openMonthlyIncomeDialog(isAutoPrompt: true);
  }

  Future<void> _openMonthlyIncomeDialog({bool isAutoPrompt = false}) async {
    if (_isIncomeDialogOpen || !mounted) return;
    _isIncomeDialogOpen = true;
    final now = DateTime.now();
    final monthKey = ExportService.monthKeyFor(now);
    final monthLabel = DateFormat('MMMM yyyy').format(now);
    final currentAmount = _currentMonthIncome?.amount;

    try {
      await showDialog(
        context: context,
        builder: (context) => _MonthlyIncomeDialog(
          monthLabel: monthLabel,
          currentIncome: currentAmount,
          isAutoPrompt: isAutoPrompt,
          formatCurrency: _formatCurrency,
          onSaved: (double nextAmount) async {
            final saved = await _dbHelper.upsertMonthlyIncome(
              monthKey,
              nextAmount,
            );
            final prefs = await SharedPreferences.getInstance();
            await prefs.remove(ExportService.pendingIncomePromptKey);
            await prefs.setString(
              ExportService.dismissedIncomePromptKey,
              monthKey,
            );
            if (!mounted) return;
            setState(() => _currentMonthIncome = saved);
            await WidgetSyncService.sync();
            if (!mounted) return;
            ScaffoldMessenger.of(this.context).showSnackBar(
              SnackBar(
                content: Text(
                  'Income for $monthLabel set to ${_formatCurrency(saved.amount)}',
                ),
                backgroundColor: AppTheme.primaryGreen,
              ),
            );
          },
          onSkipped: () async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.remove(ExportService.pendingIncomePromptKey);
            await prefs.setString(
              ExportService.dismissedIncomePromptKey,
              monthKey,
            );
          },
          onCleared: () async {
            await _dbHelper.deleteMonthlyIncome(monthKey);
            final prefs = await SharedPreferences.getInstance();
            await prefs.remove(ExportService.pendingIncomePromptKey);
            await prefs.setString(
              ExportService.dismissedIncomePromptKey,
              monthKey,
            );
            if (!mounted) return;
            setState(() => _currentMonthIncome = null);
            await WidgetSyncService.sync();
          },
        ),
      );
    } finally {
      _isIncomeDialogOpen = false;
    }
  }

  Future<void> _loadExportedReports() async {
    final directory = await getApplicationDocumentsDirectory();
    final reportFiles = Directory(directory.path)
        .listSync()
        .whereType<File>()
        .where((file) => file.path.toLowerCase().endsWith('.xlsx'))
        .toList();

    reportFiles.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));

    final summaries = await _dbHelper.readReportSummaries();
    final summaryMap = <String, ReportSummary>{
      for (final s in summaries) s.fileName: s,
    };

    if (!mounted) return;
    setState(() {
      _exportedReports = reportFiles
          .map((file) {
            final name = path.basename(file.path);
            final summary = summaryMap[name];
            return ExportedReport(
              fileName: name,
              path: file.path,
              modifiedAt: file.lastModifiedSync(),
              rowCount: summary?.transactionCount ?? 0,
              totalAmount: summary?.totalAmount ?? 0,
            );
          })
          .toList();
    });
  }

  Future<void> _loadPendingBudgetReview() async {
    final prefs = await SharedPreferences.getInstance();
    final pendingMonth = prefs.getString(ExportService.pendingBudgetReviewKey);
    if (pendingMonth == null || pendingMonth.isEmpty) {
      if (!mounted) return;
      if (_pendingBudgetReviewMonth != null) {
        setState(() {
          _pendingBudgetReviewMonth = null;
          _budgetSuggestions = [];
        });
      }
      return;
    }

    final suggestions = await _dbHelper.computeBudgetSuggestions();
    if (!mounted) return;
    if (suggestions.isEmpty) {
      await prefs.remove(ExportService.pendingBudgetReviewKey);
      return;
    }
    setState(() {
      _pendingBudgetReviewMonth = pendingMonth;
      _budgetSuggestions = suggestions;
    });
  }

  Future<void> _dismissBudgetReview() async {
    final pendingMonth = _pendingBudgetReviewMonth;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(ExportService.pendingBudgetReviewKey);
    if (pendingMonth != null) {
      await prefs.setString(ExportService.dismissedBudgetReviewKey, pendingMonth);
    }
    if (!mounted) return;
    setState(() {
      _pendingBudgetReviewMonth = null;
      _budgetSuggestions = [];
    });
  }

  Future<void> _openBudgetReviewDialog() async {
    if (_budgetSuggestions.isEmpty) return;
    final pendingMonth = _pendingBudgetReviewMonth;
    await showDialog(
      context: context,
      builder: (context) => _MonthlyBudgetReviewDialog(
        suggestions: _budgetSuggestions,
        formatCurrency: _formatCurrency,
        onSave: (budgetsByCategoryId) async {
          await _dbHelper.updateCategoryBudgets(budgetsByCategoryId);
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(ExportService.pendingBudgetReviewKey);
          if (pendingMonth != null) {
            await prefs.setString(
              ExportService.dismissedBudgetReviewKey,
              pendingMonth,
            );
          }
          if (!mounted) return;
          setState(() {
            _pendingBudgetReviewMonth = null;
            _budgetSuggestions = [];
          });
          await _loadData();
          if (!mounted) return;
          ScaffoldMessenger.of(this.context).showSnackBar(
            const SnackBar(
              content: Text('Monthly category budgets updated'),
              backgroundColor: AppTheme.primaryGreen,
            ),
          );
        },
      ),
    );
  }

  Future<void> _loadExportedReport(ExportedReport report) async {
    try {
      final parsed = await ExportService.loadExportedReport(report.path, _categories);
      if (parsed == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('No readable sheets in ${report.fileName}'),
              backgroundColor: AppTheme.primaryRed,
            ),
          );
        }
        return;
      }

      MonthlyIncome? reportIncome;
      final match = RegExp(r'(\d{4})[_-](\d{2})').firstMatch(report.fileName);
      if (match != null) {
        final year = int.tryParse(match.group(1)!);
        final month = int.tryParse(match.group(2)!);
        if (year != null && month != null && month >= 1 && month <= 12) {
          reportIncome = await _dbHelper.readMonthlyIncome(
            ExportService.monthKeyFor(DateTime(year, month, 1)),
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _selectedExportedReport = ExportedReport(
          fileName: report.fileName,
          path: report.path,
          modifiedAt: report.modifiedAt,
          rowCount: parsed.rowCount,
          totalAmount: parsed.totalAmount,
        );
        _loadedReportData = parsed;
        _loadedReportIncome = reportIncome;
        _showAllReportTransactions = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Loaded ${report.fileName} (${parsed.rowCount} rows)'),
          backgroundColor: AppTheme.primaryGreen,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to load ${report.fileName}'),
            backgroundColor: AppTheme.primaryRed,
          ),
        );
      }
    }
  }

  void _clearLoadedReport() {
    setState(() {
      _selectedExportedReport = null;
      _loadedReportData = null;
      _loadedReportIncome = null;
      _showAllReportTransactions = false;
    });
  }

  DateTime _defaultReportDate() {
    if (_loadedReportData != null && _loadedReportData!.expenses.isNotEmpty) {
      return _loadedReportData!.expenses.first.date;
    }
    final fileName = _selectedExportedReport?.fileName ?? '';
    final match = RegExp(r'(\d{4})[_-](\d{2})').firstMatch(fileName);
    if (match != null) {
      final year = int.tryParse(match.group(1)!);
      final month = int.tryParse(match.group(2)!);
      if (year != null && month != null && month >= 1 && month <= 12) {
        return DateTime(year, month, 1);
      }
    }
    return DateTime.now();
  }

  Future<void> _persistReportExpenses(
    List<ExpenseItem> updatedExpenses, {
    required String successMessage,
  }) async {
    if (!_isViewingReport) return;
    final report = _selectedExportedReport!;
    final reportCategories = _loadedReportData!.categories;

    try {
      final refreshed = await ExportService.saveExportedReport(
        report.path,
        updatedExpenses,
        reportCategories,
        _categories,
      );
      if (!mounted) return;
      setState(() {
        _loadedReportData = refreshed;
        _selectedExportedReport = ExportedReport(
          fileName: report.fileName,
          path: report.path,
          modifiedAt: DateTime.now(),
          rowCount: refreshed.rowCount,
          totalAmount: refreshed.totalAmount,
        );
      });
      await _loadExportedReports();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(successMessage),
          backgroundColor: AppTheme.primaryGreen,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update ${report.fileName}'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    }
  }

  Future<void> _addReportRecord() async {
    if (!_isViewingReport) return;
    await showDialog(
      context: context,
      builder: (context) => ExpenseEditorDialog(
        title: 'Add Report Record',
        categories: _loadedReportData!.categories,
        defaultDate: _defaultReportDate(),
        onSaved: (newItem) async {
          final updated = List<ExpenseItem>.from(_loadedReportData!.expenses)
            ..add(newItem);
          await _persistReportExpenses(
            updated,
            successMessage: 'Added record to ${_selectedExportedReport!.fileName}',
          );
        },
      ),
    );
  }

  Future<void> _editReportRecord(int index, ExpenseItem expense) async {
    if (!_isViewingReport) return;
    await showDialog(
      context: context,
      builder: (context) => ExpenseEditorDialog(
        title: 'Edit Report Record',
        expense: expense,
        categories: _loadedReportData!.categories,
        onSaved: (updatedItem) async {
          final updated = List<ExpenseItem>.from(_loadedReportData!.expenses);
          updated[index] = updatedItem;
          await _persistReportExpenses(
            updated,
            successMessage: 'Updated ${_selectedExportedReport!.fileName}',
          );
        },
      ),
    );
  }

  Future<void> _deleteReportRecord(
    int index,
    ExpenseItem expense,
    ExpenseCategory category,
  ) async {
    if (!_isViewingReport) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.getCardColor(context),
        title: const Text('Delete Record'),
        content: Text(
          'Remove ${category.name} (${_formatCurrency(expense.amount)}) from "${_selectedExportedReport!.fileName}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: TextStyle(color: AppTheme.getTextMuted(context))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final updated = List<ExpenseItem>.from(_loadedReportData!.expenses)
      ..removeAt(index);
    await _persistReportExpenses(
      updated,
      successMessage: 'Removed record from ${_selectedExportedReport!.fileName}',
    );
  }

  Future<void> _renameExportedReport(ExportedReport report) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => _RenameReportDialog(
        initialName: path.basenameWithoutExtension(report.fileName),
      ),
    );
    if (newName == null || newName.trim().isEmpty) return;

    try {
      final newPath = await ExportService.renameExportedReport(report.path, newName);
      if (!mounted) return;
      final newFileName = path.basename(newPath);
      if (_selectedExportedReport?.path == report.path) {
        setState(() {
          _selectedExportedReport = ExportedReport(
            fileName: newFileName,
            path: newPath,
            modifiedAt: DateTime.now(),
            rowCount: _selectedExportedReport!.rowCount,
            totalAmount: _selectedExportedReport!.totalAmount,
          );
        });
      }
      await _loadExportedReports();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Renamed to $newFileName'),
          backgroundColor: AppTheme.primaryGreen,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to rename ${report.fileName}'),
            backgroundColor: AppTheme.primaryRed,
          ),
        );
      }
    }
  }

  Future<void> _shareExportedReport(ExportedReport report) async {
    final file = File(report.path);
    if (!file.existsSync()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${report.fileName} could not be found'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
      return;
    }

    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(
              report.path,
              mimeType:
                  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            ),
          ],
          subject: report.fileName,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to share ${report.fileName}'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    }
  }

  Future<void> _deleteExportedReport(ExportedReport report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.getCardColor(context),
        title: const Text('Delete Report'),
        content: Text('Delete "${report.fileName}" permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: TextStyle(color: AppTheme.getTextMuted(context))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ExportService.deleteExportedReport(report.path);
    if (!mounted) return;
    if (_selectedExportedReport?.path == report.path) {
      _clearLoadedReport();
    }
    await _loadExportedReports();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Deleted ${report.fileName}'),
        backgroundColor: AppTheme.primaryGreen,
      ),
    );
  }

  String _formatCurrency(double amount) {
    final format = NumberFormat.currency(locale: 'en_IN', symbol: '₹ ', decimalDigits: 0);
    return format.format(amount);
  }

  void _showBackupRestoreSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.getCardColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Full Data Backup & Restore',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                'Includes all categories, expenses, trips, report history, and archived .xlsx files.',
                style: TextStyle(
                  color: AppTheme.getTextMuted(sheetContext),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.share_outlined, color: AppTheme.primaryGreen),
                title: const Text('Share Backup (.json)'),
                subtitle: const Text('Send to Google Drive, Files, WhatsApp, or Email'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _handleShareBackup();
                },
              ),
              ListTile(
                leading: const Icon(Icons.save_alt_rounded, color: AppTheme.primaryBlue),
                title: const Text('Save Backup to Device'),
                subtitle: const Text('Choose a folder or Downloads on Android'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _handleSaveBackupToDevice();
                },
              ),
              ListTile(
                leading: const Icon(Icons.restore_rounded, color: AppTheme.primaryYellow),
                title: const Text('Restore from Backup'),
                subtitle: const Text('Merge into current data or replace everything'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _handleRestoreBackup();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleShareBackup() async {
    try {
      await BackupService.shareBackup();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to share backup file'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    }
  }

  Future<void> _handleSaveBackupToDevice() async {
    try {
      final saved = await BackupService.saveBackupToDevice();
      if (!mounted || !saved) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Backup saved successfully'),
          backgroundColor: AppTheme.primaryGreen,
        ),
      );
    } on MissingPluginException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Device file picker is supported on Android. Use Share Backup instead.'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to save backup file'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    }
  }

  Future<void> _handleRestoreBackup() async {
    try {
      final rawJson = await BackupService.pickBackupFileJson();
      if (rawJson == null || !mounted) return;

      final parsed = BackupService.parseAndValidateBackup(rawJson);
      final mode = await showDialog<BackupRestoreMode>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppTheme.getCardColor(ctx),
          title: const Text('Restore Backup'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Exported ${DateFormat('dd MMM yyyy, HH:mm').format(parsed.exportedAt)}',
                style: TextStyle(color: AppTheme.getTextMuted(ctx), fontSize: 12),
              ),
              const SizedBox(height: 10),
              Text(
                '• ${parsed.categories.length} categories\n'
                '• ${parsed.expenses.length} main expenses\n'
                '• ${parsed.trips.length} trips (${parsed.tripExpenses.length} items)\n'
                '• ${parsed.exportedFiles.length} archived .xlsx reports',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              Text(
                'Choose whether to merge with your existing data or replace everything.',
                style: TextStyle(color: AppTheme.getTextMuted(ctx), fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'Cancel',
                style: TextStyle(color: AppTheme.getTextMuted(ctx)),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, BackupRestoreMode.merge),
              child: const Text(
                'Merge',
                style: TextStyle(color: AppTheme.primaryBlue, fontWeight: FontWeight.bold),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryRed),
              onPressed: () => Navigator.pop(ctx, BackupRestoreMode.replace),
              child: const Text('Replace All'),
            ),
          ],
        ),
      );

      if (mode == null || !mounted) return;
      await BackupService.restoreBackup(parsed, mode: mode);
      if (!mounted) return;
      _clearLoadedReport();
      await _loadPreferences();
      await _loadData();
      await _loadPendingBudgetReview();
      widget.onDataRestored?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            mode == BackupRestoreMode.merge
                ? 'Backup merged with existing data'
                : 'Backup restored successfully',
          ),
          backgroundColor: AppTheme.primaryGreen,
        ),
      );
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    } on MissingPluginException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Backup file picker is supported on Android.'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to restore backup'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    }
  }

  void _showExportDateRangeDialog() {
    showDialog(
      context: context,
      builder: (context) => _ExportExpensesDialog(
        onExport: (startDate, endDate, customName) async {
          final messenger = ScaffoldMessenger.of(this.context);
          final filePath = await ExportService.exportDateRange(
            startDate,
            endDate,
            customName: customName,
          );
          if (!mounted) return;
          if (filePath != null) {
            await _loadExportedReports();
            messenger.showSnackBar(
              SnackBar(
                content: Text('Exported to ${path.basename(filePath)}'),
                backgroundColor: AppTheme.primaryGreen,
              ),
            );
          } else {
            messenger.showSnackBar(
              const SnackBar(
                content: Text('No expenses found in the selected date range'),
                backgroundColor: AppTheme.primaryRed,
              ),
            );
          }
        },
      ),
    );
  }

  Widget _buildSelectedReportCard() {
    if (!_isViewingReport) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.primaryGreen.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.primaryGreen.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.analytics_outlined, color: AppTheme.primaryGreen, size: 18),
                  SizedBox(width: 6),
                  Text('Viewing Exported Report', style: TextStyle(color: AppTheme.primaryGreen, fontWeight: FontWeight.bold)),
                ],
              ),
              TextButton.icon(
                onPressed: _clearLoadedReport,
                icon: const Icon(Icons.close, size: 16, color: AppTheme.primaryGreen),
                label: const Text('Live Data', style: TextStyle(color: AppTheme.primaryGreen)),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(_selectedExportedReport!.fileName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
            '${_selectedExportedReport!.rowCount} rows · ${_formatCurrency(_selectedExportedReport!.totalAmount)} · Modified ${DateFormat('dd MMM yyyy').format(_selectedExportedReport!.modifiedAt)}',
            style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _addReportRecord,
                icon: const Icon(Icons.add, size: 16, color: AppTheme.primaryGreen),
                label: const Text('Add Record', style: TextStyle(color: AppTheme.primaryGreen)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppTheme.primaryGreen.withValues(alpha: 0.6)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _shareExportedReport(_selectedExportedReport!),
                icon: const Icon(Icons.share_outlined, size: 16, color: AppTheme.primaryGreen),
                label: const Text('Share .xlsx', style: TextStyle(color: AppTheme.primaryGreen)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppTheme.primaryGreen.withValues(alpha: 0.6)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildExportPanel({bool collapsibleWhenEmpty = true}) {
    if (_exportedReports.isEmpty && collapsibleWhenEmpty && !_reportsExpanded) {
      return InkWell(
        onTap: () => setState(() => _reportsExpanded = true),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppTheme.getCardColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.getBorderColor(context)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.folder_outlined,
                size: 18,
                color: AppTheme.getTextMuted(context),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Exported reports · None yet',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.getTextMain(context),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.refresh,
                  size: 18,
                  color: AppTheme.primaryGreen,
                ),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: _loadExportedReports,
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.expand_more,
                size: 18,
                color: AppTheme.getTextMuted(context),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Exported reports', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.getTextMain(context))),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.refresh, color: AppTheme.primaryGreen),
                    onPressed: _loadExportedReports,
                  ),
                  if (_exportedReports.isEmpty && collapsibleWhenEmpty)
                    IconButton(
                      icon: Icon(
                        Icons.expand_less,
                        color: AppTheme.getTextMuted(context),
                      ),
                      onPressed: () => setState(() => _reportsExpanded = false),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_exportedReports.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text('No exported reports yet.', style: TextStyle(color: AppTheme.getTextMuted(context))),
            )
          else
            SizedBox(
              height: 280,
              child: ListView.separated(
                physics: const BouncingScrollPhysics(),
                itemCount: _exportedReports.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final report = _exportedReports[index];
                  final isSelected = _selectedExportedReport?.path == report.path;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    tileColor: isSelected ? AppTheme.primaryGreen.withValues(alpha: 0.12) : AppTheme.getBgColor(context),
                    title: Text(
                      report.fileName,
                      style: TextStyle(color: AppTheme.getTextMain(context), fontSize: 14),
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      report.rowCount > 0
                          ? '${DateFormat('dd MMM yyyy').format(report.modifiedAt)} · ${report.rowCount} rows · ${_formatCurrency(report.totalAmount)}'
                          : DateFormat('dd MMM yyyy').format(report.modifiedAt),
                      style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(Icons.share_outlined, size: 18, color: AppTheme.primaryGreen),
                          tooltip: 'Share report',
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints(),
                          onPressed: () => _shareExportedReport(report),
                        ),
                        IconButton(
                          icon: Icon(Icons.edit_outlined, size: 18, color: AppTheme.getTextMuted(context)),
                          tooltip: 'Rename report',
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints(),
                          onPressed: () => _renameExportedReport(report),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18, color: AppTheme.primaryRed),
                          tooltip: 'Delete report',
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints(),
                          onPressed: () => _deleteExportedReport(report),
                        ),
                      ],
                    ),
                    onTap: () => _loadExportedReport(report),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: Padding(
          padding: const EdgeInsets.all(8.0),
          child: SvgPicture.asset('assets/logo.svg', width: 32, height: 32),
        ),
        title: const Text('Dashboard'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings & Tools',
            color: AppTheme.getCardColor(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: AppTheme.getBorderColor(context)),
            ),
            onSelected: (value) {
              switch (value) {
                case 'export':
                  _showExportDateRangeDialog();
                case 'backup':
                  _showBackupRestoreSheet();
                case 'name':
                  _showNameEditDialog();
              }
            },
            itemBuilder: (menuContext) => [
              PopupMenuItem<String>(
                enabled: false,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: ValueListenableBuilder<ThemeMode>(
                  valueListenable: themeNotifier,
                  builder: (ctx, mode, _) {
                    final isDark = mode == ThemeMode.dark;
                    return InkWell(
                      onTap: () {
                        themeNotifier.value =
                            isDark ? ThemeMode.light : ThemeMode.dark;
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isDark
                                        ? Icons.dark_mode_outlined
                                        : Icons.light_mode_outlined,
                                    size: 18,
                                    color: AppTheme.getTextMain(ctx),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      isDark ? 'Dark Mode' : 'Light Mode',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: AppTheme.getTextMain(ctx),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeInOut,
                              width: 48,
                              height: 26,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                color: isDark
                                    ? AppTheme.primaryGreen
                                    : const Color(0xFFCBD5E1),
                              ),
                              child: AnimatedAlign(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeInOut,
                                alignment: isDark
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: Container(
                                  width: 20,
                                  height: 20,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white,
                                  ),
                                  child: Icon(
                                    isDark
                                        ? Icons.nightlight_round
                                        : Icons.wb_sunny_rounded,
                                    size: 13,
                                    color: isDark
                                        ? AppTheme.primaryGreen
                                        : AppTheme.primaryYellow,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: 'export',
                child: Row(
                  children: [
                    Icon(Icons.file_download_outlined, size: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Export Excel',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuItem<String>(
                value: 'backup',
                child: Row(
                  children: [
                    Icon(Icons.backup_outlined, size: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Backup & Restore',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuItem<String>(
                value: 'name',
                child: Row(
                  children: [
                    Icon(Icons.person_outline, size: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Edit Name',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 900;
          final mainColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSelectedReportCard(),
              _buildBudgetReviewBanner(),
              // Greeting row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                          onTap: _showNameEditDialog,
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Hello, $_userName! 👋',
                                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 19),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(Icons.edit, size: 14, color: AppTheme.getTextMuted(context)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('Here\'s your expense summary', style: Theme.of(context).textTheme.bodyMedium),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.getCardColor(context),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.getBorderColor(context)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.calendar_today, size: 15, color: AppTheme.getTextMuted(context)),
                        const SizedBox(width: 6),
                        Text(
                          '${_getDaysPassedInMonth()} days passed',
                          style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildDashboardPagePill(),
              const SizedBox(height: 16),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: _pageMode == DashboardPageMode.glance
                    ? KeyedSubtree(
                        key: const ValueKey('dashboard_glance'),
                        child: _buildGlancePage(),
                      )
                    : KeyedSubtree(
                        key: const ValueKey('dashboard_summary'),
                        child: _buildSummaryPage(includeReports: !isWide),
                      ),
              ),
            ],
          );

          if (isWide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: mainColumn,
                  ),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: 320,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 16, right: 16, bottom: 16),
                    child: _buildExportPanel(collapsibleWhenEmpty: false),
                  ),
                ),
              ],
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: mainColumn,
          );
        },
      ),
    );
  }

  Widget _buildDashboardPagePill() {
    final isGlance = _pageMode == DashboardPageMode.glance;
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: isGlance ? Alignment.centerLeft : Alignment.centerRight,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  color: AppTheme.primaryGreen.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.primaryGreen.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () =>
                      setState(() => _pageMode = DashboardPageMode.glance),
                  borderRadius: BorderRadius.circular(10),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bolt_rounded,
                          size: 16,
                          color: isGlance
                              ? AppTheme.primaryGreen
                              : AppTheme.getTextMuted(context),
                        ),
                        const SizedBox(width: 6),
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                isGlance ? FontWeight.w700 : FontWeight.w500,
                            color: isGlance
                                ? AppTheme.primaryGreen
                                : AppTheme.getTextMuted(context),
                          ),
                          child: const Text('Glance'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () =>
                      setState(() => _pageMode = DashboardPageMode.summary),
                  borderRadius: BorderRadius.circular(10),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.analytics_outlined,
                          size: 16,
                          color: !isGlance
                              ? AppTheme.primaryGreen
                              : AppTheme.getTextMuted(context),
                        ),
                        const SizedBox(width: 6),
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                !isGlance ? FontWeight.w700 : FontWeight.w500,
                            color: !isGlance
                                ? AppTheme.primaryGreen
                                : AppTheme.getTextMuted(context),
                          ),
                          child: const Text('Summary'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGlancePage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildSummaryCard(
                'Total Expenses',
                _formatCurrency(_activeTotalExpenses),
                AppTheme.primaryGreen,
                Icons.account_balance_wallet,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildSummaryCard(
                'Transactions',
                '$_activeTransactionCount',
                AppTheme.primaryBlue,
                Icons.receipt_long,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildSummaryCard(
                'Avg. Expense',
                _formatCurrency(_activeAvgExpense),
                const Color(0xFF8E24AA),
                Icons.show_chart,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _buildMonthlyIncomeCard(),
        _buildCreditCardBillsSection(),
        const SizedBox(height: 20),
        if (!_isViewingReport)
          _buildTransactionsSection(isReportSection: false)
        else
          InkWell(
            onTap: () => setState(() => _pageMode = DashboardPageMode.summary),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.getCardColor(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppTheme.primaryGreen.withValues(alpha: 0.45),
                ),
              ),
              child: const Row(
                children: [
                  Icon(Icons.analytics_outlined, color: AppTheme.primaryGreen),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Viewing exported report — open Summary for full chart, categories & report rows.',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: AppTheme.primaryGreen),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSummaryPage({required bool includeReports}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!_isViewingReport) ...[
          _buildBudgetHealthGrid(),
          const SizedBox(height: 18),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Expenses Overview',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            _buildChartTypeSelector(),
          ],
        ),
        const SizedBox(height: 14),
        if (_activeTotalExpenses > 0)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildActiveChart(),
              const SizedBox(height: 16),
              ListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: _buildLegend(),
              ),
            ],
          )
        else
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text('No expenses yet'),
            ),
          ),
        if (_isViewingReport) ...[
          const SizedBox(height: 22),
          _buildTransactionsSection(isReportSection: true),
        ],
        if (includeReports) ...[
          const SizedBox(height: 20),
          _buildExportPanel(),
        ],
      ],
    );
  }

  Widget _buildTransactionsSection({required bool isReportSection}) {
    final visible = _activeRecentExpenses;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              isReportSection ? 'Report Transactions' : 'Recent Transactions',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            if (isReportSection && _loadedReportData!.expenses.length > 4)
              TextButton(
                onPressed: () => setState(
                  () => _showAllReportTransactions = !_showAllReportTransactions,
                ),
                child: Text(
                  _showAllReportTransactions
                      ? 'Show Less'
                      : 'Show All (${_loadedReportData!.expenses.length})',
                  style: const TextStyle(color: AppTheme.primaryGreen),
                ),
              )
            else if (!isReportSection)
              TextButton(
                onPressed: widget.onViewAllPressed,
                child: const Text(
                  'View All',
                  style: TextStyle(color: AppTheme.primaryGreen),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (isReportSection && visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No records in this report yet. Tap "Add Record" above to add one.',
              style: TextStyle(
                color: AppTheme.getTextMuted(context),
                fontSize: 13,
              ),
            ),
          )
        else if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Text(
                'No expenses yet',
                style: TextStyle(
                  color: AppTheme.getTextMuted(context),
                  fontSize: 13,
                ),
              ),
            ),
          )
        else
          ...visible.asMap().entries.map((entry) {
            final index = entry.key;
            final exp = entry.value;
            final cat = _activeCategories.firstWhere(
              (c) => c.id == exp.categoryId,
              orElse: () => ExpenseCategory(
                name: 'Unknown',
                colorValue: 0xFF9E9E9E,
                iconCodePoint: Icons.error.codePoint,
              ),
            );
            return _buildTransactionItem(
              exp,
              cat,
              reportIndex: isReportSection ? index : null,
            );
          }),
      ],
    );
  }

  Widget _buildBudgetHealthGrid() {
    final income = _activeMonthlyIncome;
    final now = DateTime.now();
    final daysInMonth = DateUtils.getDaysInMonth(now.year, now.month);
    final elapsedDays = now.day.clamp(1, daysInMonth);
    final remainingDays = (daysInMonth - elapsedDays).clamp(0, daysInMonth);
    final spent = _activeTotalExpenses;
    final dailyPace = spent / elapsedDays;
    final projectedTotal = dailyPace * daysInMonth;

    final hasIncome = income != null && income > 0;
    final remaining = hasIncome ? income - spent : 0.0;
    final safeDaily = hasIncome && remaining > 0
        ? remaining / (remainingDays > 0 ? remainingDays : 1)
        : null;

    final forecastColor = !hasIncome
        ? AppTheme.primaryBlue
        : (projectedTotal > income
            ? AppTheme.primaryRed
            : (projectedTotal >= income * 0.85
                ? AppTheme.primaryYellow
                : AppTheme.primaryGreen));

    final safeValueText = !hasIncome
        ? 'No income'
        : (safeDaily != null
            ? '${_formatCurrency(safeDaily)}/d'
            : 'Over pace');
    final safeColor = !hasIncome
        ? AppTheme.getTextMuted(context)
        : (safeDaily != null ? AppTheme.primaryBlue : AppTheme.primaryRed);

    return Row(
      children: [
        Expanded(
          child: _buildHealthMetricTile(
            label: 'Pace / day',
            value: '${_formatCurrency(dailyPace)}/d',
            color: AppTheme.primaryBlue,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildHealthMetricTile(
            label: 'Forecast',
            value: _formatCurrency(projectedTotal),
            color: forecastColor,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildHealthMetricTile(
            label: 'Safe / day',
            value: safeValueText,
            color: safeColor,
          ),
        ),
      ],
    );
  }

  Widget _buildHealthMetricTile({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: AppTheme.getTextMuted(context),
              fontSize: 11,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBudgetReviewBanner() {
    if (_isViewingReport ||
        _pendingBudgetReviewMonth == null ||
        _budgetSuggestions.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.primaryBlue.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, color: AppTheme.primaryBlue, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'New Month · Review Suggested Budgets',
                  style: TextStyle(
                    color: AppTheme.primaryBlue,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.close, size: 18, color: AppTheme.getTextMuted(context)),
                tooltip: 'Dismiss budget suggestions',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: _dismissBudgetReview,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Past expenses were archived. Review and tweak monthly budgets suggested from your historical reports.',
            style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _openBudgetReviewDialog,
            icon: const Icon(Icons.tune, size: 16, color: AppTheme.primaryBlue),
            label: const Text(
              'Review Budgets',
              style: TextStyle(color: AppTheme.primaryBlue),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: AppTheme.primaryBlue.withValues(alpha: 0.6)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(String title, String value, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16)),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: color),
              )
            ],
          )
        ],
      ),
    );
  }

  Widget _buildChartTypeSelector() {
    const options = [
      (type: DashboardChartType.pie, icon: Icons.pie_chart_outline, label: 'Pie'),
      (type: DashboardChartType.bar, icon: Icons.bar_chart_rounded, label: 'Bar'),
      (type: DashboardChartType.trend, icon: Icons.show_chart_rounded, label: 'Trend'),
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((option) {
          final isSelected = _chartType == option.type;
          return InkWell(
            onTap: () => _setChartType(option.type),
            borderRadius: BorderRadius.circular(7),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppTheme.primaryGreen.withValues(alpha: 0.16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    option.icon,
                    size: 15,
                    color: isSelected
                        ? AppTheme.primaryGreen
                        : AppTheme.getTextMuted(context),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    option.label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                      color: isSelected
                          ? AppTheme.primaryGreen
                          : AppTheme.getTextMuted(context),
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildActiveChart() {
    return switch (_chartType) {
      DashboardChartType.pie => _buildPieChart(),
      DashboardChartType.bar => _buildCategoryBarChart(),
      DashboardChartType.trend => _buildDailyTrendChart(),
    };
  }

  Widget _buildMonthlyIncomeCard() {
    final income = _activeMonthlyIncome;
    final now = DateTime.now();
    final daysInMonth = DateUtils.getDaysInMonth(now.year, now.month);
    final elapsedDays = now.day.clamp(1, daysInMonth);
    final remainingDays = (daysInMonth - elapsedDays).clamp(0, daysInMonth);
    final spent = _activeTotalExpenses;

    if (income == null || income <= 0) {
      if (_isViewingReport) return const SizedBox.shrink();
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.getCardColor(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.getBorderColor(context)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.primaryGreen.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.savings_outlined,
                color: AppTheme.primaryGreen,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Monthly Income',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Set income for ${DateFormat('MMM yyyy').format(now)} to track savings dip',
                    style: TextStyle(
                      color: AppTheme.getTextMuted(context),
                      fontSize: 11,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _openMonthlyIncomeDialog,
              style: OutlinedButton.styleFrom(
                side: BorderSide(
                  color: AppTheme.primaryGreen.withValues(alpha: 0.6),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Set Income',
                style: TextStyle(color: AppTheme.primaryGreen, fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    final remaining = income - spent;
    final isOver = remaining < 0;
    final ratio = (spent / income).clamp(0.0, 1.0);
    final pct = (spent / income) * 100;
    final statusColor = isOver
        ? AppTheme.primaryRed
        : (pct >= 85 ? AppTheme.primaryYellow : AppTheme.primaryGreen);
    final safeDailyRemaining =
        remaining > 0 ? remaining / (remainingDays > 0 ? remainingDays : 1) : null;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isOver
              ? AppTheme.primaryRed.withValues(alpha: 0.55)
              : AppTheme.getBorderColor(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isOver ? Icons.warning_amber_rounded : Icons.savings_outlined,
                color: statusColor,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Income: ${_formatCurrency(income)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              if (!_isViewingReport)
                InkWell(
                  onTap: _openMonthlyIncomeDialog,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryGreen.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.add_circle_outline,
                          size: 13,
                          color: AppTheme.primaryGreen,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Add / Edit',
                          style: TextStyle(
                            color: AppTheme.primaryGreen,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: AppTheme.getBgColor(context),
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${pct.toStringAsFixed(0)}% spent (${_formatCurrency(spent)})',
                  style: TextStyle(
                    color: AppTheme.getTextMuted(context),
                    fontSize: 11,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (safeDailyRemaining != null && !_isViewingReport)
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Safe: ${_formatCurrency(safeDailyRemaining)}/day',
                    style: const TextStyle(
                      color: AppTheme.primaryBlue,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Text(
                isOver
                    ? 'Savings dip: ${_formatCurrency(-remaining)}'
                    : 'Left: ${_formatCurrency(remaining)}',
                style: TextStyle(
                  color: statusColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatBillingMonthLabel(String billingMonthKey) {
    final parsed = DateTime.tryParse('$billingMonthKey-01');
    if (parsed == null) return billingMonthKey;
    return DateFormat('MMM yyyy').format(parsed);
  }

  Widget _buildCreditCardBillsSection() {
    if (_isViewingReport) return const SizedBox.shrink();
    final hasCcFeature =
        _categories.any((c) => c.isCreditCard) || _creditCardExpenses.isNotEmpty;
    if (!hasCcFeature) return const SizedBox.shrink();

    final summaries = CreditCardBillSummary.buildUnpaidSummaries(
      _categories,
      _creditCardExpenses,
    );
    final totalUnpaidCc = summaries.fold<double>(
      0,
      (sum, s) => sum + s.totalAmount,
    );

    if (summaries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: InkWell(
          onTap: widget.onViewCcPressed,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.getCardColor(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.getBorderColor(context)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.credit_card_outlined,
                  size: 16,
                  color: AppTheme.primaryBlue,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'CC Pool Used: ${_formatCurrency(0)} unpaid',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (widget.onViewCcPressed != null)
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View CC',
                        style: TextStyle(
                          color: AppTheme.primaryBlue,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 15,
                        color: AppTheme.primaryBlue,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final dueBills = summaries.where((s) => s.isDueNow).toList();
    final upcomingBills = summaries.where((s) => !s.isDueNow).toList();

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final bill in dueBills) ...[
            InkWell(
              onTap: () => showCategoryTransactionsSheet(
                context,
                category: bill.category,
                onChanged: () {
                  _loadData();
                  widget.onDataRestored?.call();
                },
              ),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.getCardColor(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppTheme.primaryYellow.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: bill.category.color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.credit_card_outlined,
                        color: bill.category.color,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${bill.category.name} Bill Due',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_formatBillingMonthLabel(bill.billingMonthKey)} • ${bill.items.length} swipe${bill.items.length == 1 ? '' : 's'} • ${_formatCurrency(bill.totalAmount)}',
                            style: TextStyle(
                              color: AppTheme.getTextMuted(context),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () => _openPayCreditCardBillDialog(bill),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Mark Paid',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (upcomingBills.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.getCardColor(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.getBorderColor(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.schedule_outlined,
                        size: 16,
                        color: AppTheme.primaryBlue,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Next-Month Credit Card Pool · ${_formatCurrency(totalUnpaidCc)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (widget.onViewCcPressed != null)
                        InkWell(
                          onTap: widget.onViewCcPressed,
                          borderRadius: BorderRadius.circular(8),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            child: Text(
                              'CC Tab >',
                              style: TextStyle(
                                color: AppTheme.primaryBlue,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final pool in upcomingBills)
                    InkWell(
                      onTap: () => showCategoryTransactionsSheet(
                        context,
                        category: pool.category,
                        onChanged: () {
                          _loadData();
                          widget.onDataRestored?.call();
                        },
                      ),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${pool.category.name} (${_formatBillingMonthLabel(pool.billingMonthKey)}) • ${pool.items.length} swipe${pool.items.length == 1 ? '' : 's'}',
                                style: TextStyle(
                                  color: AppTheme.getTextMuted(context),
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            Text(
                              _formatCurrency(pool.totalAmount),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryBlue,
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: () => _openPayCreditCardBillDialog(pool),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryGreen
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Pay',
                                  style: TextStyle(
                                    color: AppTheme.primaryGreen,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.chevron_right,
                              size: 15,
                              color: AppTheme.getTextMuted(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openPayCreditCardBillDialog(CreditCardBillSummary bill) async {
    final monthLabel = _formatBillingMonthLabel(bill.billingMonthKey);
    await showDialog<void>(
      context: context,
      builder: (ctx) => _PayCreditCardBillDialog(
        bill: bill,
        monthLabel: monthLabel,
        onConfirm: (finalAmount, paidDate, note) async {
          await _dbHelper.payCreditCardBill(
            category: bill.category,
            billingMonthKey: bill.billingMonthKey,
            amount: finalAmount,
            paidDate: paidDate,
            note: note,
          );
          if (!mounted) return;
          await _loadData();
          widget.onDataRestored?.call();
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Marked ${bill.category.name} paid (${_formatCurrency(finalAmount)})',
              ),
              backgroundColor: AppTheme.primaryGreen,
            ),
          );
        },
      ),
    );
  }

  Widget _buildPieChart() {
    final slices = _activeCategoryTotals.entries.map((entry) {
      final cat = _resolveCategory(entry.key);
      final pct = _activeTotalExpenses > 0
          ? ((entry.value / _activeTotalExpenses) * 100).toStringAsFixed(1)
          : '0.0';
      return InteractivePieSlice(
        label: cat.name,
        value: entry.value,
        color: cat.color,
        formattedAmount: _formatCurrency(entry.value),
        percentageLabel: '$pct%',
      );
    }).toList();

    return InteractivePieChart(
      slices: slices,
      centerTopText: _formatCurrency(_activeTotalExpenses),
      centerBottomText: 'Total',
      height: 205,
      centerSpaceRadius: 42,
      sectionRadius: 50,
    );
  }

  String _formatCompactCurrency(double amount) {
    if (amount >= 100000) {
      return '₹${(amount / 100000).toStringAsFixed(1)}L';
    }
    if (amount >= 1000) {
      return '₹${(amount / 1000).toStringAsFixed(amount % 1000 == 0 ? 0 : 1)}k';
    }
    return '₹${amount.toInt()}';
  }

  ExpenseCategory _resolveCategory(int categoryId) {
    return _activeCategories.firstWhere(
      (c) => c.id == categoryId,
      orElse: () => ExpenseCategory(
        name: 'Unknown',
        colorValue: 0xFF9E9E9E,
        iconCodePoint: Icons.error.codePoint,
      ),
    );
  }

  Widget _buildCategoryBarChart() {
    final entries = _activeCategoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maxAmount = entries.isEmpty
        ? 100.0
        : entries.map((e) => e.value).reduce((a, b) => a > b ? a : b);
    final maxY = maxAmount <= 0 ? 100.0 : maxAmount * 1.2;
    final useVerticalLabels = entries.length > 5;
    final rodWidth = entries.length > 8 ? 10.0 : (entries.length > 5 ? 14.0 : 22.0);

    return Container(
      height: useVerticalLabels ? 270 : 220,
      padding: const EdgeInsets.fromLTRB(8, 16, 12, 8),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: BarChart(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          maxY: maxY,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(
              color: AppTheme.getBorderColor(context),
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => AppTheme.getCardColor(context),
              tooltipBorder: BorderSide(color: AppTheme.getBorderColor(context)),
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final cat = _resolveCategory(entries[group.x].key);
                return BarTooltipItem(
                  '${cat.name}\n${_formatCurrency(rod.toY)}',
                  TextStyle(
                    color: AppTheme.getTextMain(context),
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                );
              },
            ),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 48,
                getTitlesWidget: (value, meta) {
                  if (value == meta.max) return const SizedBox.shrink();
                  return SideTitleWidget(
                    meta: meta,
                    child: Text(
                      _formatCompactCurrency(value),
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontSize: 10,
                      ),
                    ),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: useVerticalLabels ? 68 : 28,
                getTitlesWidget: (value, meta) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= entries.length) {
                    return const SizedBox.shrink();
                  }
                  final name = _resolveCategory(entries[idx].key).name;
                  final maxChars = useVerticalLabels ? 10 : 7;
                  final shortName = name.length > maxChars
                      ? '${name.substring(0, maxChars - 1)}…'
                      : name;
                  final labelWidget = Text(
                    shortName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign:
                        useVerticalLabels ? TextAlign.right : TextAlign.center,
                    style: TextStyle(
                      color: AppTheme.getTextMuted(context),
                      fontSize: 10,
                    ),
                  );
                  return SideTitleWidget(
                    meta: meta,
                    space: 6,
                    child: useVerticalLabels
                        ? RotatedBox(
                            quarterTurns: 3,
                            child: SizedBox(width: 58, child: labelWidget),
                          )
                        : labelWidget,
                  );
                },
              ),
            ),
          ),
          barGroups: entries.asMap().entries.map((entry) {
            final idx = entry.key;
            final cat = _resolveCategory(entry.value.key);
            return BarChartGroupData(
              x: idx,
              barRods: [
                BarChartRodData(
                  toY: entry.value.value,
                  color: cat.color,
                  width: rodWidth,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildDailyTrendChart() {
    final amountsByDay = <DateTime, double>{};
    final countsByDay = <DateTime, int>{};
    final catTotalsByDay = <DateTime, Map<int, double>>{};

    for (final exp in _activeAllExpenses) {
      final day = DateTime(exp.date.year, exp.date.month, exp.date.day);
      amountsByDay[day] = (amountsByDay[day] ?? 0) + exp.amount;
      countsByDay[day] = (countsByDay[day] ?? 0) + 1;
      final dayCats = catTotalsByDay.putIfAbsent(day, () => {});
      dayCats[exp.categoryId] = (dayCats[exp.categoryId] ?? 0) + exp.amount;
    }

    if (amountsByDay.isEmpty) {
      return const SizedBox.shrink();
    }

    final sortedDays = amountsByDay.keys.toList()..sort();
    var firstDay = sortedDays.first;
    var lastDay = sortedDays.last;
    if (!_isViewingReport) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      if (today.year == lastDay.year &&
          today.month == lastDay.month &&
          today.isAfter(lastDay)) {
        lastDay = today;
      }
    }
    if (lastDay.difference(firstDay).inDays > 90) {
      firstDay = lastDay.subtract(const Duration(days: 90));
    }

    final points = <({
      DateTime day,
      double daily,
      double cumulative,
      int txCount,
      String? topCategory,
    })>[];

    double runningTotal = 0;
    for (var d = firstDay;
        !d.isAfter(lastDay);
        d = DateTime(d.year, d.month, d.day + 1)) {
      final amt = amountsByDay[d] ?? 0.0;
      runningTotal += amt;
      final dayCats = catTotalsByDay[d];
      String? topCat;
      if (dayCats != null && dayCats.isNotEmpty) {
        final topEntry =
            dayCats.entries.reduce((a, b) => a.value >= b.value ? a : b);
        topCat = _resolveCategory(topEntry.key).name;
      }
      points.add((
        day: d,
        daily: amt,
        cumulative: runningTotal,
        txCount: countsByDay[d] ?? 0,
        topCategory: topCat,
      ));
    }

    final peakPoint =
        points.reduce((a, b) => a.daily >= b.daily ? a : b);
    final avgPerDay = runningTotal / points.length;
    final income = _activeMonthlyIncome;
    final hasIncome = income != null && income > 0;

    final seriesMax = points
        .map((p) => _trendCumulative ? p.cumulative : p.daily)
        .reduce((a, b) => a > b ? a : b);
    final refLineMax = (_trendCumulative && hasIncome) ? income : 0.0;
    final rawMaxY = seriesMax > refLineMax ? seriesMax : refLineMax;
    final maxY = rawMaxY <= 0 ? 100.0 : rawMaxY * 1.2;

    final spots = points
        .asMap()
        .entries
        .map(
          (e) => FlSpot(
            e.key.toDouble(),
            _trendCumulative ? e.value.cumulative : e.value.daily,
          ),
        )
        .toList();

    final labelStep =
        points.length <= 4 ? 1 : (points.length / 4).ceil();

    final lineColor = _trendCumulative && hasIncome && runningTotal > income
        ? AppTheme.primaryRed
        : AppTheme.primaryGreen;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 14, 10),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _buildTrendStatChip(
                      'Avg ${_formatCompactCurrency(avgPerDay)}/day',
                      AppTheme.primaryBlue,
                    ),
                    _buildTrendStatChip(
                      'Peak ${_formatCompactCurrency(peakPoint.daily)} (${DateFormat('d MMM').format(peakPoint.day)})',
                      AppTheme.primaryYellow,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: AppTheme.getBgColor(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTrendModePill(
                      'Daily',
                      !_trendCumulative,
                      () => setState(() => _trendCumulative = false),
                    ),
                    _buildTrendModePill(
                      'Cumulative',
                      _trendCumulative,
                      () => setState(() => _trendCumulative = true),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 195,
            child: LineChart(
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutCubic,
              LineChartData(
                minX: points.length == 1 ? -0.5 : 0,
                maxX: points.length == 1
                    ? 0.5
                    : (points.length - 1).toDouble(),
                minY: 0,
                maxY: maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: AppTheme.getBorderColor(context),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    if (_trendCumulative && hasIncome)
                      HorizontalLine(
                        y: income,
                        color: AppTheme.primaryRed.withValues(alpha: 0.8),
                        strokeWidth: 1.5,
                        dashArray: const [6, 4],
                        label: HorizontalLineLabel(
                          show: true,
                          alignment: Alignment.topRight,
                          padding: const EdgeInsets.only(right: 4, bottom: 2),
                          style: const TextStyle(
                            color: AppTheme.primaryRed,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                          labelResolver: (_) =>
                              'Income ${_formatCompactCurrency(income)}',
                        ),
                      )
                    else if (!_trendCumulative && avgPerDay > 0)
                      HorizontalLine(
                        y: avgPerDay,
                        color: AppTheme.primaryBlue.withValues(alpha: 0.65),
                        strokeWidth: 1.2,
                        dashArray: const [4, 4],
                        label: HorizontalLineLabel(
                          show: true,
                          alignment: Alignment.topRight,
                          padding: const EdgeInsets.only(right: 4, bottom: 2),
                          style: const TextStyle(
                            color: AppTheme.primaryBlue,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                          labelResolver: (_) =>
                              'Avg ${_formatCompactCurrency(avgPerDay)}',
                        ),
                      ),
                  ],
                ),
                lineTouchData: LineTouchData(
                  enabled: true,
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => AppTheme.getCardColor(context),
                    tooltipBorder:
                        BorderSide(color: AppTheme.getBorderColor(context)),
                    getTooltipItems: (touchedSpots) {
                      return touchedSpots.map((spot) {
                        final idx = spot.x.round();
                        if (idx < 0 || idx >= points.length) return null;
                        final pt = points[idx];
                        final dateLabel =
                            DateFormat('EEE, d MMM').format(pt.day);
                        final subLine = _trendCumulative
                            ? (pt.txCount > 0
                                ? '+${_formatCurrency(pt.daily)} (${pt.txCount} txn${pt.txCount == 1 ? '' : 's'})'
                                : 'No spend on this day')
                            : (pt.txCount > 0
                                ? '${pt.txCount} txn${pt.txCount == 1 ? '' : 's'}${pt.topCategory != null ? ' · Top: ${pt.topCategory}' : ''}'
                                : 'No transactions');
                        return LineTooltipItem(
                          '$dateLabel\n${_formatCurrency(spot.y)}\n$subLine',
                          TextStyle(
                            color: AppTheme.getTextMain(context),
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        );
                      }).toList();
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 48,
                      getTitlesWidget: (value, meta) {
                        if (value == meta.max) return const SizedBox.shrink();
                        return SideTitleWidget(
                          meta: meta,
                          child: Text(
                            _formatCompactCurrency(value),
                            style: TextStyle(
                              color: AppTheme.getTextMuted(context),
                              fontSize: 10,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        if (value != value.roundToDouble()) {
                          return const SizedBox.shrink();
                        }
                        final idx = value.toInt();
                        if (idx < 0 || idx >= points.length) {
                          return const SizedBox.shrink();
                        }
                        final isEdge = idx == 0 || idx == points.length - 1;
                        final tooCloseToEnd = points.length > 2 &&
                            !isEdge &&
                            (points.length - 1 - idx) < (labelStep / 2);
                        if ((!isEdge && idx % labelStep != 0) ||
                            tooCloseToEnd) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                          meta: meta,
                          space: 6,
                          child: Text(
                            DateFormat('d MMM').format(points[idx].day),
                            style: TextStyle(
                              color: AppTheme.getTextMuted(context),
                              fontSize: 10,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: points.length > 2,
                    preventCurveOverShooting: true,
                    color: lineColor,
                    barWidth: 3,
                    isStrokeCapRound: true,
                    dotData: FlDotData(
                      show: true,
                      checkToShowDot: (spot, _) {
                        final idx = spot.x.round();
                        if (idx < 0 || idx >= points.length) return false;
                        return points.length <= 12 || points[idx].txCount > 0;
                      },
                    ),
                    belowBarData: BarAreaData(
                      show: true,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          lineColor.withValues(alpha: 0.28),
                          lineColor.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrendStatChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildTrendModePill(
    String label,
    bool selected,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.primaryGreen.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            color: selected
                ? AppTheme.primaryGreen
                : AppTheme.getTextMuted(context),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildLegend() {
    final sortedEntries = _activeCategoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sortedEntries.map((entry) {
      final cat = _resolveCategory(entry.key);
      final budget = cat.monthlyBudget;
      final hasBudget = budget != null && budget > 0;
      final isOverBudget = hasBudget && entry.value > budget;
      final shareRatio = _activeTotalExpenses > 0
          ? (entry.value / _activeTotalExpenses).clamp(0.0, 1.0)
          : 0.0;
      final ratio = hasBudget ? (entry.value / budget).clamp(0.0, 1.0) : shareRatio;
      final barColor = isOverBudget
          ? AppTheme.primaryRed
          : (hasBudget && entry.value / budget >= 0.8
              ? AppTheme.primaryYellow
              : (hasBudget ? cat.color : cat.color.withValues(alpha: 0.6)));

      return InkWell(
        onTap: () => showCategoryTransactionsSheet(
          context,
          category: cat,
          reportExpensesOverride: _isViewingReport
              ? _loadedReportData!.expenses
              : null,
          onChanged: () {
            _loadData();
            widget.onDataRestored?.call();
          },
        ),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: cat.color,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(cat.icon, size: 14, color: Colors.white),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            cat.name,
                            style: const TextStyle(fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isOverBudget) ...[
                          const SizedBox(width: 4),
                          const Tooltip(
                            message: 'Over monthly budget',
                            child: Icon(
                              Icons.warning_amber_rounded,
                              size: 15,
                              color: AppTheme.primaryRed,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Text(
                    hasBudget
                        ? '${_formatCurrency(entry.value)} / ${_formatCurrency(budget)}'
                        : _formatCurrency(entry.value),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isOverBudget ? AppTheme.primaryRed : null,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '(${((entry.value / _activeTotalExpenses) * 100).toStringAsFixed(1)}%)',
                    style: TextStyle(fontSize: 10, color: AppTheme.getTextMuted(context)),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right,
                    size: 14,
                    color: AppTheme.getTextMuted(context),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 32),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 4,
                    backgroundColor: AppTheme.getBorderColor(context),
                    valueColor: AlwaysStoppedAnimation<Color>(barColor),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }).toList();
  }

  Future<void> _editLiveExpense(ExpenseItem expense) async {
    await showDialog(
      context: context,
      builder: (ctx) => ExpenseEditorDialog(
        title: 'Edit Expense',
        expense: expense,
        categories: _categories,
        onSaved: (updated) async {
          await _dbHelper.updateExpense(updated);
          await WidgetSyncService.sync();
          if (!mounted) return;
          await _loadData();
          widget.onDataRestored?.call();
        },
      ),
    );
  }

  Widget _buildTransactionItem(
    ExpenseItem expense,
    ExpenseCategory category, {
    int? reportIndex,
  }) {
    return SwipeToEditTile(
      dismissKey: ValueKey(
        reportIndex != null
            ? 'dash_report_${reportIndex}_${expense.date.microsecondsSinceEpoch}'
            : 'dash_live_${expense.id ?? expense.date.microsecondsSinceEpoch}',
      ),
      margin: const EdgeInsets.only(bottom: 12),
      onEdit: reportIndex != null
          ? () => _editReportRecord(reportIndex, expense)
          : () => _editLiveExpense(expense),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.getCardColor(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.getBorderColor(context)),
        ),
      child: Row(
        children: [
          // Color indicator
          Container(
            width: 8,
            height: 70,
            decoration: BoxDecoration(
              color: category.color,
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(12), bottomLeft: Radius.circular(12)),
            ),
          ),
          const SizedBox(width: 12),
          // Icon
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: category.color,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(category.icon, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 16),
          // Details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(category.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16), overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text(expense.note, style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12), overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          // Amount and Date
          Padding(
            padding: EdgeInsets.only(right: reportIndex != null ? 4 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  children: [
                    Icon(Icons.calendar_today, size: 12, color: AppTheme.getTextMuted(context)),
                    const SizedBox(width: 4),
                    Text(DateFormat('dd-MM-yyyy').format(expense.date), style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(_formatCurrency(expense.amount), style: const TextStyle(color: AppTheme.primaryGreen, fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
          ),
          if (reportIndex != null) ...[
            IconButton(
              icon: Icon(Icons.edit_outlined, size: 18, color: AppTheme.getTextMuted(context)),
              tooltip: 'Edit record',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(),
              onPressed: () => _editReportRecord(reportIndex, expense),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 18, color: AppTheme.primaryRed),
              tooltip: 'Delete record',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(),
              onPressed: () => _deleteReportRecord(reportIndex, expense, category),
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
    ),
    );
  }
}

class _PayCreditCardBillDialog extends StatefulWidget {
  final CreditCardBillSummary bill;
  final String monthLabel;
  final Future<void> Function(double amount, DateTime paidDate, String note)
      onConfirm;

  const _PayCreditCardBillDialog({
    required this.bill,
    required this.monthLabel,
    required this.onConfirm,
  });

  @override
  State<_PayCreditCardBillDialog> createState() =>
      _PayCreditCardBillDialogState();
}

class _PayCreditCardBillDialogState extends State<_PayCreditCardBillDialog> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late DateTime _paidDate;
  String? _amountError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final total = widget.bill.totalAmount;
    _amountController = TextEditingController(
      text: total.toStringAsFixed(total.truncateToDouble() == total ? 0 : 2),
    );
    _noteController = TextEditingController(
      text: '${widget.bill.category.name} Bill (${widget.monthLabel})',
    );
    _paidDate = DateTime.now();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _amountError = 'Enter a valid positive amount');
      return;
    }
    setState(() {
      _amountError = null;
      _isSaving = true;
    });
    final note = _noteController.text.trim().isEmpty
        ? '${widget.bill.category.name} Bill (${widget.monthLabel})'
        : _noteController.text.trim();
    Navigator.pop(context);
    await widget.onConfirm(amount, _paidDate, note);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: Text('Pay ${widget.bill.category.name} Bill'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.monthLabel} • Aggregating ${widget.bill.items.length} swipe${widget.bill.items.length == 1 ? '' : 's'} into live expenses.',
              style: TextStyle(
                color: AppTheme.getTextMuted(context),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Bill Amount (₹)',
                border: const OutlineInputBorder(),
                errorText: _amountError,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              decoration: const InputDecoration(
                labelText: 'Expense Note',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _paidDate,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 30)),
                );
                if (picked != null) {
                  setState(() => _paidDate = picked);
                }
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.getBgColor(context),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_today,
                      size: 16,
                      color: AppTheme.getTextMuted(context),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Paid on ${DateFormat('dd MMM yyyy').format(_paidDate)}',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(color: AppTheme.getTextMuted(context)),
          ),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _submit,
          child: const Text('Confirm Paid'),
        ),
      ],
    );
  }
}

class _ExportExpensesDialog extends StatefulWidget {
  final Future<void> Function(DateTime startDate, DateTime endDate, String customName) onExport;

  const _ExportExpensesDialog({required this.onExport});

  @override
  State<_ExportExpensesDialog> createState() => _ExportExpensesDialogState();
}

class _ExportExpensesDialogState extends State<_ExportExpensesDialog> {
  late DateTime _startDate;
  late DateTime _endDate;
  final TextEditingController _nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _endDate = DateTime(now.year, now.month, now.day);
    _startDate = _endDate.subtract(const Duration(days: 30));
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _selectPreviousMonth() {
    final now = DateTime.now();
    setState(() {
      _startDate = DateTime(now.year, now.month - 1, 1);
      _endDate = DateTime(now.year, now.month, 0);
      if (_nameController.text.trim().isEmpty) {
        _nameController.text = 'expenses_${DateFormat('yyyy_MM').format(_startDate)}';
      }
    });
  }

  void _selectLast30Days() {
    final now = DateTime.now();
    setState(() {
      _endDate = DateTime(now.year, now.month, now.day);
      _startDate = _endDate.subtract(const Duration(days: 30));
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: const Text('Export Expenses'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  label: const Text('Previous Month'),
                  onPressed: _selectPreviousMonth,
                ),
                ActionChip(
                  label: const Text('Last 30 Days'),
                  onPressed: _selectLast30Days,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Report Name (Optional)', style: TextStyle(color: AppTheme.getTextMuted(context))),
            const SizedBox(height: 8),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                hintText: 'e.g. October_2026',
                suffixText: '.xlsx',
              ),
            ),
            const SizedBox(height: 16),
            Text('Start Date', style: TextStyle(color: AppTheme.getTextMuted(context))),
            const SizedBox(height: 8),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _startDate,
                  firstDate: DateTime(2000),
                  lastDate: now,
                );
                if (picked != null) {
                  setState(() {
                    _startDate = picked;
                    if (_endDate.isBefore(_startDate)) {
                      _endDate = _startDate;
                    }
                  });
                }
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.getBgColor(context),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.calendar_today, size: 16, color: AppTheme.getTextMuted(context)),
                    const SizedBox(width: 8),
                    Text(DateFormat('dd MMM yyyy').format(_startDate)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('End Date', style: TextStyle(color: AppTheme.getTextMuted(context))),
            const SizedBox(height: 8),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _endDate.isBefore(_startDate) ? _startDate : _endDate,
                  firstDate: _startDate,
                  lastDate: now,
                );
                if (picked != null) {
                  setState(() => _endDate = picked);
                }
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.getBgColor(context),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.calendar_today, size: 16, color: AppTheme.getTextMuted(context)),
                    const SizedBox(width: 8),
                    Text(DateFormat('dd MMM yyyy').format(_endDate)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: TextStyle(color: AppTheme.getTextMuted(context))),
        ),
        ElevatedButton(
          onPressed: () async {
            final start = _startDate;
            final end = _endDate;
            final name = _nameController.text;
            Navigator.pop(context);
            await widget.onExport(start, end, name);
          },
          child: const Text('Export'),
        ),
      ],
    );
  }
}

class _RenameReportDialog extends StatefulWidget {
  final String initialName;

  const _RenameReportDialog({required this.initialName});

  @override
  State<_RenameReportDialog> createState() => _RenameReportDialogState();
}

class _RenameReportDialogState extends State<_RenameReportDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: const Text('Rename Report'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: 'Enter report name',
          suffixText: '.xlsx',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: TextStyle(color: AppTheme.getTextMuted(context))),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Rename'),
        ),
      ],
    );
  }
}

class _MonthlyBudgetReviewDialog extends StatefulWidget {
  final List<CategoryBudgetSuggestion> suggestions;
  final String Function(double amount) formatCurrency;
  final Future<void> Function(Map<int, double?> budgetsByCategoryId) onSave;

  const _MonthlyBudgetReviewDialog({
    required this.suggestions,
    required this.formatCurrency,
    required this.onSave,
  });

  @override
  State<_MonthlyBudgetReviewDialog> createState() =>
      _MonthlyBudgetReviewDialogState();
}

class _MonthlyBudgetReviewDialogState extends State<_MonthlyBudgetReviewDialog> {
  late final Map<int, TextEditingController> _controllers;
  String? _validationError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _controllers = {};
    for (final suggestion in widget.suggestions) {
      final id = suggestion.category.id;
      if (id == null) continue;
      final value = suggestion.suggestedBudget;
      _controllers[id] = TextEditingController(
        text: value <= 0
            ? ''
            : (value == value.roundToDouble()
                ? value.toInt().toString()
                : value.toString()),
      );
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    final budgets = <int, double?>{};
    for (final entry in _controllers.entries) {
      final raw = entry.value.text.trim();
      if (raw.isEmpty) {
        budgets[entry.key] = null;
        continue;
      }
      final parsed = double.tryParse(raw);
      if (parsed == null || parsed <= 0) {
        setState(() {
          _validationError = 'Enter valid positive numbers or leave blank.';
        });
        return;
      }
      budgets[entry.key] = parsed;
    }

    setState(() {
      _validationError = null;
      _isSaving = true;
    });
    try {
      await widget.onSave(budgets);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: const Text('Suggested Monthly Budgets'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pre-filled from your multi-month average spend. Adjust or clear any category.',
                style: TextStyle(
                  color: AppTheme.getTextMuted(context),
                  fontSize: 12,
                ),
              ),
              if (_validationError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _validationError!,
                  style: const TextStyle(color: AppTheme.primaryRed, fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              ...widget.suggestions.map((suggestion) {
                final cat = suggestion.category;
                final id = cat.id;
                if (id == null) return const SizedBox.shrink();
                final historyText = suggestion.monthsCount > 0
                    ? 'Avg ${widget.formatCurrency(suggestion.historicalAvgMonthlySpend)}/mo (${suggestion.monthsCount} mo${suggestion.monthsCount == 1 ? '' : 's'})'
                        '${suggestion.lastMonthSpend != null ? ' · Last: ${widget.formatCurrency(suggestion.lastMonthSpend!)}' : ''}'
                    : 'No spend history yet';

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: cat.color,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(cat.icon, color: Colors.white, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              cat.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              historyText,
                              style: TextStyle(
                                color: AppTheme.getTextMuted(context),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 105,
                        child: TextField(
                          controller: _controllers[id],
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            prefixText: '₹ ',
                            hintText: 'None',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(color: AppTheme.getTextMuted(context)),
          ),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _handleSave,
          child: const Text('Save Budgets'),
        ),
      ],
    );
  }
}

class _MonthlyIncomeDialog extends StatefulWidget {
  final String monthLabel;
  final double? currentIncome;
  final bool isAutoPrompt;
  final String Function(double) formatCurrency;
  final Future<void> Function(double nextAmount) onSaved;
  final Future<void> Function() onSkipped;
  final Future<void> Function() onCleared;

  const _MonthlyIncomeDialog({
    required this.monthLabel,
    required this.currentIncome,
    required this.isAutoPrompt,
    required this.formatCurrency,
    required this.onSaved,
    required this.onSkipped,
    required this.onCleared,
  });

  @override
  State<_MonthlyIncomeDialog> createState() => _MonthlyIncomeDialogState();
}

class _MonthlyIncomeDialogState extends State<_MonthlyIncomeDialog> {
  late final TextEditingController _controller;
  late bool _addMode;
  String? _error;
  bool _isSaving = false;

  bool get _hasExisting =>
      widget.currentIncome != null && widget.currentIncome! > 0;

  @override
  void initState() {
    super.initState();
    _addMode = _hasExisting;
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double? _computeTargetAmount() {
    final entered = double.tryParse(_controller.text.trim());
    if (entered == null || entered <= 0) return null;
    if (_hasExisting && _addMode) {
      return widget.currentIncome! + entered;
    }
    return entered;
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final target = _computeTargetAmount();
    if (target == null || target <= 0) {
      setState(() => _error = 'Enter a valid amount greater than 0');
      return;
    }
    setState(() {
      _error = null;
      _isSaving = true;
    });
    await widget.onSaved(target);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final previewTotal = _computeTargetAmount();

    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: Text(
        _hasExisting
            ? 'Income · ${widget.monthLabel}'
            : 'Set Income · ${widget.monthLabel}',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _hasExisting
                  ? 'Current total: ${widget.formatCurrency(widget.currentIncome!)}'
                  : 'Enter this month\'s income to track your buffer or any dip into savings.',
              style: TextStyle(
                color: AppTheme.getTextMuted(context),
                fontSize: 12,
              ),
            ),
            if (_hasExisting) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppTheme.getBgColor(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() {
                          _addMode = true;
                          _error = null;
                        }),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: _addMode
                                ? AppTheme.primaryGreen.withValues(alpha: 0.18)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '+ Add to Income',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  _addMode ? FontWeight.w600 : FontWeight.normal,
                              color: _addMode
                                  ? AppTheme.primaryGreen
                                  : AppTheme.getTextMuted(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() {
                          _addMode = false;
                          _error = null;
                          if (_controller.text.trim().isEmpty) {
                            final cur = widget.currentIncome!;
                            _controller.text = cur == cur.roundToDouble()
                                ? cur.toInt().toString()
                                : cur.toString();
                          }
                        }),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: !_addMode
                                ? AppTheme.primaryGreen.withValues(alpha: 0.18)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Set New Total',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  !_addMode ? FontWeight.w600 : FontWeight.normal,
                              color: !_addMode
                                  ? AppTheme.primaryGreen
                                  : AppTheme.getTextMuted(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixText: '₹ ',
                labelText: _hasExisting && _addMode
                    ? 'Amount to add'
                    : 'Monthly Income',
                hintText: _hasExisting && _addMode ? 'e.g. 2500' : 'e.g. 10000',
                errorText: _error,
              ),
            ),
            if (_hasExisting && _addMode && previewTotal != null) ...[
              const SizedBox(height: 8),
              Text(
                'New total: ${widget.formatCurrency(previewTotal)}',
                style: const TextStyle(
                  color: AppTheme.primaryGreen,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_hasExisting)
          TextButton(
            onPressed: _isSaving
                ? null
                : () async {
                    setState(() => _isSaving = true);
                    await widget.onCleared();
                    if (context.mounted) Navigator.pop(context);
                  },
            child: const Text(
              'Clear',
              style: TextStyle(color: AppTheme.primaryRed),
            ),
          ),
        TextButton(
          onPressed: _isSaving
              ? null
              : () async {
                  if (widget.isAutoPrompt) {
                    await widget.onSkipped();
                  }
                  if (context.mounted) Navigator.pop(context);
                },
          child: Text(
            widget.isAutoPrompt ? 'Skip' : 'Cancel',
            style: TextStyle(color: AppTheme.getTextMuted(context)),
          ),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          child: Text(_hasExisting ? 'Update' : 'Save Income'),
        ),
      ],
    );
  }
}
