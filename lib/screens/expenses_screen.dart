import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme.dart';
import '../models.dart';
import '../database/db_helper.dart';
import '../services/shortcut_service.dart';
import '../services/widget_sync_service.dart';
import '../widgets/expense_editor_dialog.dart';

class ExpensesScreen extends StatefulWidget {
  final bool initialShowCreditCard;

  const ExpensesScreen({
    super.key,
    this.initialShowCreditCard = false,
  });

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final _dbHelper = DatabaseHelper.instance;
  List<ExpenseItem> _allExpenses = [];
  List<CreditCardExpense> _allCcExpenses = [];
  List<ExpenseCategory> _categories = [];

  // Filter/Sort State
  List<ExpenseItem> _filteredExpenses = [];
  List<CreditCardExpense> _filteredCcExpenses = [];
  bool _showCreditCardPool = false;
  int? _selectedCategoryId;
  DateTime? _startDate;
  DateTime? _endDate;
  bool _sortAscending = false; // default to newest first

  @override
  void initState() {
    super.initState();
    _showCreditCardPool = widget.initialShowCreditCard;
    _loadData();
  }

  Future<void> _loadData() async {
    final expenses = await _dbHelper.readAllExpenses();
    final ccExpenses = await _dbHelper.readAllCreditCardExpenses();
    final categories = await _dbHelper.readAllCategories();
    if (!mounted) return;
    setState(() {
      _allExpenses = expenses;
      _allCcExpenses = ccExpenses;
      _categories = categories;
      _applyFiltersAndSort();
    });
  }

  bool _matchesFilters(int categoryId, DateTime date) {
    if (_selectedCategoryId != null && categoryId != _selectedCategoryId) {
      return false;
    }
    if (_startDate != null && _endDate != null) {
      final inRange =
          (date.isAfter(_startDate!) &&
                  date.isBefore(_endDate!.add(const Duration(days: 1)))) ||
              (date.year == _startDate!.year &&
                  date.month == _startDate!.month &&
                  date.day == _startDate!.day) ||
              (date.year == _endDate!.year &&
                  date.month == _endDate!.month &&
                  date.day == _endDate!.day);
      if (!inRange) return false;
    }
    return true;
  }

  void _applyFiltersAndSort() {
    final result = _allExpenses
        .where((e) => _matchesFilters(e.categoryId, e.date))
        .toList()
      ..sort(
        (a, b) => _sortAscending
            ? a.date.compareTo(b.date)
            : b.date.compareTo(a.date),
      );

    final ccResult = _allCcExpenses
        .where((e) => !e.isPaid && _matchesFilters(e.categoryId, e.date))
        .toList()
      ..sort(
        (a, b) => _sortAscending
            ? a.date.compareTo(b.date)
            : b.date.compareTo(a.date),
      );

    setState(() {
      _filteredExpenses = result;
      _filteredCcExpenses = ccResult;
    });
  }

  String _formatCurrency(double amount) {
    final format = NumberFormat.currency(locale: 'en_IN', symbol: '₹ ', decimalDigits: 0);
    return format.format(amount);
  }

  Future<void> _deleteExpense(int id) async {
    await _dbHelper.deleteExpense(id);
    await WidgetSyncService.sync();
    _loadData();
  }

  Future<void> _deleteCcExpense(int id) async {
    await _dbHelper.deleteCreditCardExpense(id);
    await WidgetSyncService.sync();
    _loadData();
  }

  Future<void> _pickDateRange() async {
    final activeTheme = Theme.of(context);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : null,
      builder: (context, child) {
        return Theme(
          data: activeTheme.copyWith(
            colorScheme: activeTheme.colorScheme.copyWith(
              primary: AppTheme.primaryGreen,
              onPrimary: Colors.white,
              surface: AppTheme.getCardColor(context),
              onSurface: AppTheme.getTextMain(context),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _startDate = picked.start;
        _endDate = picked.end;
        _applyFiltersAndSort();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalAmount = _showCreditCardPool
        ? _filteredCcExpenses
            .where((e) => !e.isPaid)
            .fold<double>(0, (sum, item) => sum + item.amount)
        : _filteredExpenses.fold<double>(0, (sum, item) => sum + item.amount);
    final totalUnpaidCc = _allCcExpenses
        .where((e) => !e.isPaid)
        .fold<double>(0, (sum, item) => sum + item.amount);
    final hasCcFeature = _categories.any((c) => c.isCreditCard) ||
        _allCcExpenses.isNotEmpty ||
        _showCreditCardPool;
    final dropdownCategories = _showCreditCardPool
        ? _categories.where((c) => c.isCreditCard).toList()
        : _categories;
    final safeCategoryId = dropdownCategories.any((c) => c.id == _selectedCategoryId)
        ? _selectedCategoryId
        : null;

    final ccSummaries = CreditCardBillSummary.buildUnpaidSummaries(
      _categories,
      _allCcExpenses,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Expenses'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_to_home_screen),
            tooltip: 'Pin Add Expense Shortcut',
            onPressed: () => ShortcutService.pinAddExpenseShortcut(context),
          ),
        ],
      ),
      body: Column(
        children: [
          if (hasCcFeature)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppTheme.getCardColor(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          if (!_showCreditCardPool) return;
                          setState(() {
                            _showCreditCardPool = false;
                            _selectedCategoryId = null;
                          });
                          _applyFiltersAndSort();
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: !_showCreditCardPool
                                ? AppTheme.primaryGreen.withValues(alpha: 0.16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Live (${_allExpenses.length})',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: !_showCreditCardPool
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: !_showCreditCardPool
                                  ? AppTheme.primaryGreen
                                  : AppTheme.getTextMuted(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          if (_showCreditCardPool) return;
                          setState(() {
                            _showCreditCardPool = true;
                            _selectedCategoryId = null;
                          });
                          _applyFiltersAndSort();
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: _showCreditCardPool
                                ? AppTheme.primaryBlue.withValues(alpha: 0.16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'CC Pool · ${_formatCurrency(totalUnpaidCc)}',
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: _showCreditCardPool
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: _showCreditCardPool
                                  ? AppTheme.primaryBlue
                                  : AppTheme.getTextMuted(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          // Filter & Sort Controls
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
            child: Row(
              children: [
                // Date Range Filter
                Expanded(
                  child: InkWell(
                    onTap: _pickDateRange,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.getCardColor(context),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.calendar_today, size: 16, color: AppTheme.getTextMuted(context)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _startDate == null || _endDate == null
                                  ? 'All Dates'
                                  : '${DateFormat('dd MMM').format(_startDate!)} - ${DateFormat('dd MMM').format(_endDate!)}',
                              style: TextStyle(color: AppTheme.getTextMain(context)),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_startDate != null && _endDate != null) ...[
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () {
                                setState(() {
                                  _startDate = null;
                                  _endDate = null;
                                  _applyFiltersAndSort();
                                });
                              },
                              child: Icon(Icons.close, size: 16, color: AppTheme.primaryRed),
                            ),
                          ]
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Category Filter
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.getCardColor(context),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int?>(
                        isExpanded: true,
                        value: safeCategoryId,
                        hint: Text('Category', style: TextStyle(color: AppTheme.getTextMuted(context))),
                        dropdownColor: AppTheme.getCardColor(context),
                        icon: Icon(Icons.filter_list, color: AppTheme.getTextMuted(context)),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('All Categories')),
                          ...dropdownCategories.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis))),
                        ],
                        onChanged: (val) {
                          setState(() {
                            _selectedCategoryId = val;
                            _applyFiltersAndSort();
                          });
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Sort Toggle
                Container(
                  decoration: BoxDecoration(
                    color: AppTheme.getCardColor(context),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: IconButton(
                    icon: Icon(
                      _sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
                      color: _showCreditCardPool
                          ? AppTheme.primaryBlue
                          : AppTheme.primaryGreen,
                    ),
                    tooltip: 'Sort by Date',
                    onPressed: () {
                      setState(() {
                        _sortAscending = !_sortAscending;
                        _applyFiltersAndSort();
                      });
                    },
                  ),
                )
              ],
            ),
          ),

          if (_showCreditCardPool && ccSummaries.isNotEmpty)
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: ccSummaries.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final summary = ccSummaries[idx];
                  final parsed = DateTime.tryParse('${summary.billingMonthKey}-01');
                  final mLabel = parsed != null
                      ? DateFormat('MMM yy').format(parsed)
                      : summary.billingMonthKey;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.getCardColor(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: (summary.isDueNow
                                ? AppTheme.primaryYellow
                                : AppTheme.primaryBlue)
                            .withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${summary.category.name} · $mLabel (${_formatCurrency(summary.totalAmount)})',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => _payCcPoolSummary(summary),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryGreen,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'Pay Bill',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

          // Expenses List
          Expanded(
            child: _showCreditCardPool
                ? (_filteredCcExpenses.isEmpty
                    ? Center(
                        child: Text(
                          'No unpaid credit card transactions',
                          style: TextStyle(color: AppTheme.getTextMuted(context)),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                        itemCount: _filteredCcExpenses.length,
                        itemBuilder: (context, index) {
                          final cc = _filteredCcExpenses[index];
                          final cat = _categories.firstWhere(
                            (c) => c.id == cc.categoryId,
                            orElse: () => ExpenseCategory(
                              name: 'Card',
                              colorValue: AppTheme.primaryBlue.toARGB32(),
                              iconCodePoint: Icons.credit_card.codePoint,
                            ),
                          );
                          return _buildCcExpenseCard(cc, cat);
                        },
                      ))
                : (_filteredExpenses.isEmpty
                    ? Center(child: Text('No expenses found', style: TextStyle(color: AppTheme.getTextMuted(context))))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                        itemCount: _filteredExpenses.length,
                        itemBuilder: (context, index) {
                          final exp = _filteredExpenses[index];
                          final cat = _categories.firstWhere(
                            (c) => c.id == exp.categoryId,
                            orElse: () => ExpenseCategory(name: 'Unknown', colorValue: 0, iconCodePoint: Icons.error.codePoint),
                          );
                          return _buildExpenseCard(exp, cat);
                        },
                      )),
          ),

          // Footer Total
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppTheme.getCardColor(context),
              border: Border(top: BorderSide(color: AppTheme.getBorderColor(context))),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: (_showCreditCardPool
                                ? AppTheme.primaryBlue
                                : AppTheme.primaryGreen)
                            .withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        _showCreditCardPool
                            ? Icons.credit_card
                            : Icons.account_balance_wallet,
                        color: _showCreditCardPool
                            ? AppTheme.primaryBlue
                            : AppTheme.primaryGreen,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _showCreditCardPool ? 'CC UNPAID' : 'TOTAL',
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
                Flexible(
                  child: Text(
                    _formatCurrency(totalAmount),
                    style: TextStyle(
                      color: _showCreditCardPool
                          ? AppTheme.primaryBlue
                          : AppTheme.primaryGreen,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              ],
            ),
          )
        ],
      ),
    );
  }

  Widget _buildCcExpenseCard(
    CreditCardExpense expense,
    ExpenseCategory category,
  ) {
    final now = DateTime.now();
    final currentMonthKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final isDue = !expense.isPaid &&
        expense.billingMonthKey.compareTo(currentMonthKey) <= 0;
    final statusColor = expense.isPaid
        ? AppTheme.primaryGreen
        : (isDue ? AppTheme.primaryYellow : AppTheme.primaryBlue);
    final billDate = DateTime.tryParse('${expense.billingMonthKey}-01');
    final billLabel = billDate != null
        ? DateFormat('MMM yy').format(billDate)
        : expense.billingMonthKey;
    final statusLabel = expense.isPaid
        ? 'Paid'
        : (isDue ? 'Due · $billLabel' : 'Pool · $billLabel');

    return SwipeToEditTile(
      dismissKey: ValueKey('cc_exp_${expense.id ?? expense.date.microsecondsSinceEpoch}'),
      margin: const EdgeInsets.only(bottom: 12),
      onEdit: () => _showEditCcExpenseDialog(expense),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.getCardColor(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.getBorderColor(context)),
        ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 90,
            decoration: BoxDecoration(
              color: category.color,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                bottomLeft: Radius.circular(12),
              ),
            ),
          ),
          Container(
            width: 80,
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: category.color.withValues(alpha: 0.1),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                bottomLeft: Radius.circular(12),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(category.icon, color: category.color, size: 28),
                const SizedBox(height: 8),
                Text(
                  category.name,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today,
                      size: 12,
                      color: AppTheme.getTextMuted(context),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      DateFormat('dd-MM-yyyy').format(expense.date),
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _formatCurrency(expense.amount),
                  style: TextStyle(
                    color: AppTheme.getTextMain(context),
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (expense.note.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    expense.note,
                    style: TextStyle(
                      color: AppTheme.getTextMuted(context),
                      fontSize: 14,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildActionBtn(Icons.edit, AppTheme.primaryGreen, () {
                  _showEditCcExpenseDialog(expense);
                }),
                if (!expense.isPaid && expense.id != null) ...[
                  const SizedBox(width: 8),
                  _buildActionBtn(Icons.close, AppTheme.primaryRed, () {
                    _deleteCcExpense(expense.id!);
                  }),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildExpenseCard(ExpenseItem expense, ExpenseCategory category) {
    return SwipeToEditTile(
      dismissKey: ValueKey('live_exp_${expense.id ?? expense.date.microsecondsSinceEpoch}'),
      margin: const EdgeInsets.only(bottom: 12),
      onEdit: () => _showEditExpenseDialog(expense),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.getCardColor(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.getBorderColor(context)),
        ),
      child: Row(
        children: [
          // Colored edge indicator
          Container(
            width: 6,
            height: 90,
            decoration: BoxDecoration(
              color: category.color,
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(12), bottomLeft: Radius.circular(12)),
            ),
          ),
          // Category Icon section
          Container(
            width: 80,
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: category.color.withValues(alpha: 0.1),
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(12), bottomLeft: Radius.circular(12)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(category.icon, color: category.color, size: 28),
                const SizedBox(height: 8),
                Text(category.name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: 16),
          // Details section
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Icon(Icons.calendar_today, size: 12, color: AppTheme.getTextMuted(context)),
                    const SizedBox(width: 4),
                    Text(DateFormat('dd-MM-yyyy').format(expense.date), style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _formatCurrency(expense.amount),
                  style: TextStyle(color: AppTheme.getTextMain(context), fontSize: 20, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(expense.note, style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 14), overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          // Actions
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Row(
              children: [
                _buildActionBtn(Icons.edit, AppTheme.primaryGreen, () {
                  _showEditExpenseDialog(expense);
                }),
                const SizedBox(width: 8),
                _buildActionBtn(Icons.close, AppTheme.primaryRed, () {
                  _deleteExpense(expense.id!);
                }),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  Future<void> _showEditExpenseDialog(ExpenseItem expense) async {
    await showDialog(
      context: context,
      builder: (context) => ExpenseEditorDialog(
        title: 'Edit Expense',
        expense: expense,
        categories: _categories,
        onSaved: (updated) async {
          await _dbHelper.updateExpense(updated);
          await WidgetSyncService.sync();
          if (mounted) _loadData();
        },
      ),
    );
  }

  Future<void> _showEditCcExpenseDialog(CreditCardExpense expense) async {
    final ccCats = _categories.where((c) => c.isCreditCard).toList();
    final pickerCats = ccCats.isNotEmpty ? ccCats : _categories;
    await showDialog(
      context: context,
      builder: (context) => CreditCardExpenseEditorDialog(
        expense: expense,
        categories: pickerCats,
        onSaved: (updated, wasPaid) async {
          final targetCat = pickerCats.firstWhere(
            (c) => c.id == updated.categoryId,
            orElse: () => pickerCats.first,
          );
          await _dbHelper.saveCreditCardExpenseEdit(
            updated: updated,
            category: targetCat,
            wasPaid: wasPaid,
          );
          await WidgetSyncService.sync();
          if (mounted) _loadData();
        },
      ),
    );
  }

  Future<void> _payCcPoolSummary(CreditCardBillSummary summary) async {
    final parsed = DateTime.tryParse('${summary.billingMonthKey}-01');
    final mLabel = parsed != null
        ? DateFormat('MMM yyyy').format(parsed)
        : summary.billingMonthKey;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.getCardColor(ctx),
        title: Text('Pay ${summary.category.name} Pool'),
        content: Text(
          'Mark $mLabel (${summary.items.length} swipe${summary.items.length == 1 ? '' : 's'}) paid for ${_formatCurrency(summary.totalAmount)} and record it into live expenses?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: TextStyle(color: AppTheme.getTextMuted(ctx)),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mark Paid'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _dbHelper.payCreditCardBill(
      category: summary.category,
      billingMonthKey: summary.billingMonthKey,
      amount: summary.totalAmount,
      paidDate: DateTime.now(),
      note: '${summary.category.name} Bill ($mLabel)',
    );
    await WidgetSyncService.sync();
    if (mounted) _loadData();
  }

  Widget _buildActionBtn(IconData icon, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: color, size: 18),
      ),
    );
  }
}
