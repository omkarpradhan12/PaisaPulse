import 'dart:io';

import 'package:excel/excel.dart' as excel;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import '../theme.dart';
import '../models.dart';
import '../database/db_helper.dart';
import '../services/export_service.dart';
import '../main.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  final VoidCallback? onViewAllPressed;

  const DashboardScreen({super.key, this.onViewAllPressed});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _dbHelper = DatabaseHelper.instance;
  List<ExpenseItem> _recentExpenses = [];
  List<ExpenseCategory> _categories = [];
  double _totalExpenses = 0;
  int _transactionCount = 0;
  double _avgExpense = 0;
  Map<int, double> _categoryTotals = {};
  String _userName = 'Spendthrift';
  List<ExportedReport> _exportedReports = [];
  ExportedReport? _selectedExportedReport;

  @override
  void initState() {
    super.initState();
    _loadUserName();
    _loadData();
  }

  Future<void> _loadUserName() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _userName = prefs.getString('userName') ?? 'Spendthrift';
    });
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

    double total = 0;
    Map<int, double> totalsByCat = {};
    for (var exp in expenses) {
      total += exp.amount;
      totalsByCat[exp.categoryId] = (totalsByCat[exp.categoryId] ?? 0) + exp.amount;
    }

    setState(() {
      _categories = categories;
      _recentExpenses = expenses.take(4).toList();
      _totalExpenses = total;
      _transactionCount = expenses.length;
      _avgExpense = _transactionCount > 0 ? total / _transactionCount : 0;
      _categoryTotals = totalsByCat;
    });
    await _loadExportedReports();
  }

  Future<void> _loadExportedReports() async {
    final directory = await getApplicationDocumentsDirectory();
    final reportFiles = Directory(directory.path)
        .listSync()
        .whereType<File>()
        .where((file) => file.path.toLowerCase().endsWith('.xlsx'))
        .toList();

    reportFiles.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));

    setState(() {
      _exportedReports = reportFiles
          .map((file) => ExportedReport(
                fileName: path.basename(file.path),
                path: file.path,
                modifiedAt: file.lastModifiedSync(),
              ))
          .toList();
    });
  }

  Future<void> _loadExportedReport(ExportedReport report) async {
    try {
      final fileBytes = await File(report.path).readAsBytes();
      final excelBook = excel.Excel.decodeBytes(fileBytes);
      if (excelBook.tables.isEmpty) {
        return;
      }

      final sheet = excelBook.tables.values.first;
      double total = 0;
      int rows = 0;
      for (var row in sheet.rows.skip(1)) {
        if (row.isEmpty) continue;
        final amountCell = row.length > 2 ? row[2] : null;
        if (amountCell == null) continue;

        final raw = amountCell.value;
        double? numeric;
        if (raw is num) {
          numeric = (raw as num).toDouble();
        } else if (raw != null) {
          numeric = double.tryParse(raw.toString());
        }

        if (numeric != null) {
          total += numeric;
          rows++;
        }
      }

      setState(() {
        _selectedExportedReport = ExportedReport(
          fileName: report.fileName,
          path: report.path,
          modifiedAt: report.modifiedAt,
          rowCount: rows,
          totalAmount: total,
        );
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Loaded ${report.fileName} with $rows rows'),
            backgroundColor: AppTheme.primaryGreen,
          ),
        );
      }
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

  String _formatCurrency(double amount) {
    final format = NumberFormat.currency(locale: 'en_IN', symbol: '₹ ', decimalDigits: 0);
    return format.format(amount);
  }

  void _showExportDateRangeDialog() {
    DateTime startDate = DateTime.now().subtract(const Duration(days: 30));
    DateTime endDate = DateTime.now();

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          backgroundColor: AppTheme.getCardColor(context),
          title: const Text('Export Expenses'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Start Date', style: TextStyle(color: AppTheme.getTextMuted(context))),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: startDate,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) {
                      setStateDialog(() => startDate = picked);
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
                        Text(DateFormat('dd MMM yyyy').format(startDate)),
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
                      initialDate: endDate,
                      firstDate: startDate,
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) {
                      setStateDialog(() => endDate = picked);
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
                        Text(DateFormat('dd MMM yyyy').format(endDate)),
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
                final messenger = ScaffoldMessenger.of(context);
                Navigator.pop(context);
                final filePath = await ExportService.exportDateRange(startDate, endDate);
                if (!mounted) return;
                if (filePath != null) {
                  await _loadExportedReports();
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text('Exported to ${path.basename(filePath)}'),
                      backgroundColor: AppTheme.primaryGreen,
                    ),
                  );
                }
              },
              child: const Text('Export'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedReportCard() {
    if (_selectedExportedReport == null) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Loaded Export', style: TextStyle(color: AppTheme.primaryGreen, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(_selectedExportedReport!.fileName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text('Rows: ${_selectedExportedReport!.rowCount}', style: TextStyle(color: AppTheme.getTextMuted(context))),
          Text('Total: ${_formatCurrency(_selectedExportedReport!.totalAmount)}', style: TextStyle(color: AppTheme.getTextMuted(context))),
          Text('Modified: ${DateFormat('dd MMM yyyy').format(_selectedExportedReport!.modifiedAt)}', style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildExportPanel() {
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
              IconButton(
                icon: Icon(Icons.refresh, color: AppTheme.primaryGreen),
                onPressed: _loadExportedReports,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_exportedReports.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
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
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    tileColor: _selectedExportedReport?.path == report.path ? AppTheme.primaryGreen.withValues(alpha: 0.12) : AppTheme.getBgColor(context),
                    title: Text(report.fileName, style: TextStyle(color: AppTheme.getTextMain(context), fontSize: 14)),
                    subtitle: Text(DateFormat('dd MMM yyyy').format(report.modifiedAt), style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
                    trailing: Icon(Icons.upload_file, color: AppTheme.primaryGreen),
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
          IconButton(
            icon: const Icon(Icons.file_download),
            tooltip: 'Export',
            onPressed: _showExportDateRangeDialog,
          ),
          IconButton(
            icon: Icon(themeNotifier.value == ThemeMode.dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () {
              setState(() {
                themeNotifier.value = themeNotifier.value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
              });
            },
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
              const SizedBox(height: 24),

              // Summary Cards
              Row(
                children: [
                  Expanded(child: _buildSummaryCard('Total Expenses', _formatCurrency(_totalExpenses), AppTheme.primaryGreen, Icons.account_balance_wallet)),
                  const SizedBox(width: 12),
                  Expanded(child: _buildSummaryCard('Transactions', '$_transactionCount', AppTheme.primaryBlue, Icons.receipt_long)),
                  const SizedBox(width: 12),
                  Expanded(child: _buildSummaryCard('Avg. Expense', _formatCurrency(_avgExpense), const Color(0xFF8E24AA), Icons.show_chart)),
                ],
              ),
              const SizedBox(height: 24),

              // Chart Section
              const Text('Expenses Overview', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              if (_totalExpenses > 0)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 200,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          PieChart(
                            PieChartData(
                              sectionsSpace: 0,
                              centerSpaceRadius: 40,
                              sections: _buildChartSections(),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_formatCurrency(_totalExpenses), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                              Text('Total', style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    ListView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      children: _buildLegend(),
                    )
                  ],
                )
              else
                const Center(child: Padding(padding: EdgeInsets.all(32), child: Text("No expenses yet"))),
              const SizedBox(height: 24),

              // Recent Transactions
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Recent Transactions', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  TextButton(
                    onPressed: widget.onViewAllPressed,
                    child: const Text('View All', style: TextStyle(color: AppTheme.primaryGreen)),
                  )
                ],
              ),
              const SizedBox(height: 8),
              ..._recentExpenses.map((exp) {
                final cat = _categories.firstWhere(
                  (c) => c.id == exp.categoryId,
                  orElse: () => ExpenseCategory(name: 'Unknown', colorValue: 0xFF9E9E9E, iconCodePoint: Icons.error.codePoint),
                );
                return _buildTransactionItem(exp, cat);
              }),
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
                    child: _buildExportPanel(),
                  ),
                ),
              ],
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                mainColumn,
                const SizedBox(height: 16),
                _buildExportPanel(),
              ],
            ),
          );
        },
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

  List<PieChartSectionData> _buildChartSections() {
    return _categoryTotals.entries.map((entry) {
      final cat = _categories.firstWhere(
        (c) => c.id == entry.key,
        orElse: () => ExpenseCategory(name: 'Unknown', colorValue: 0xFF9E9E9E, iconCodePoint: Icons.error.codePoint),
      );
      return PieChartSectionData(
        color: cat.color,
        value: entry.value,
        title: '${((entry.value / _totalExpenses) * 100).toStringAsFixed(1)}%',
        radius: 50,
        titleStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
      );
    }).toList();
  }

  List<Widget> _buildLegend() {
    return _categoryTotals.entries.map((entry) {
      final cat = _categories.firstWhere(
        (c) => c.id == entry.key,
        orElse: () => ExpenseCategory(name: 'Unknown', colorValue: 0xFF9E9E9E, iconCodePoint: Icons.error.codePoint),
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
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
            Expanded(child: Text(cat.name, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
            Text(_formatCurrency(entry.value), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            const SizedBox(width: 4),
            Text('(${((entry.value / _totalExpenses) * 100).toStringAsFixed(1)}%)', style: TextStyle(fontSize: 10, color: AppTheme.getTextMuted(context))),
          ],
        ),
      );
    }).toList();
  }

  Widget _buildTransactionItem(ExpenseItem expense, ExpenseCategory category) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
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
                Text(category.name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16), overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text(expense.note, style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12), overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          // Amount and Date
          Padding(
            padding: const EdgeInsets.only(right: 16),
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
                Text(_formatCurrency(expense.amount), style: TextStyle(color: AppTheme.primaryGreen, fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
