import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../database/db_helper.dart';
import '../models.dart';
import '../services/receipt_storage_service.dart';
import '../services/widget_sync_service.dart';
import '../theme.dart';
import 'expense_editor_dialog.dart';

enum _CategoryTxScope { main, creditCard, trips }

Future<void> showCategoryTransactionsSheet(
  BuildContext context, {
  required ExpenseCategory category,
  List<ExpenseItem>? reportExpensesOverride,
  VoidCallback? onChanged,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _CategoryTransactionsSheet(
      category: category,
      reportExpensesOverride: reportExpensesOverride,
      onChanged: onChanged,
    ),
  );
}

class _CategoryTransactionsSheet extends StatefulWidget {
  final ExpenseCategory category;
  final List<ExpenseItem>? reportExpensesOverride;
  final VoidCallback? onChanged;

  const _CategoryTransactionsSheet({
    required this.category,
    this.reportExpensesOverride,
    this.onChanged,
  });

  @override
  State<_CategoryTransactionsSheet> createState() =>
      _CategoryTransactionsSheetState();
}

class _CategoryTransactionsSheetState
    extends State<_CategoryTransactionsSheet> {
  final _dbHelper = DatabaseHelper.instance;
  _CategoryTxScope _scope = _CategoryTxScope.main;
  bool _loading = true;
  List<ExpenseCategory> _allCategories = [];
  List<ExpenseItem> _mainExpenses = [];
  List<CreditCardExpense> _ccExpenses = [];
  List<TripExpense> _tripExpenses = [];
  Map<int, String> _tripNamesById = {};

  bool get _isReportMode => widget.reportExpensesOverride != null;

  @override
  void initState() {
    super.initState();
    if (widget.category.isCreditCard && !_isReportMode) {
      _scope = _CategoryTxScope.creditCard;
    }
    _load();
  }

  Future<void> _load() async {
    final catId = widget.category.id;
    if (catId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    if (_isReportMode) {
      final filtered = widget.reportExpensesOverride!
          .where((e) => e.categoryId == catId)
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      if (!mounted) return;
      setState(() {
        _mainExpenses = filtered;
        _ccExpenses = [];
        _tripExpenses = [];
        _loading = false;
      });
      return;
    }

    final categories = await _dbHelper.readAllCategories();
    final expenses = (await _dbHelper.readAllExpenses())
        .where((e) => e.categoryId == catId)
        .toList();
    final cc = (await _dbHelper.readAllCreditCardExpenses())
        .where((e) => e.categoryId == catId)
        .toList();
    final trips = await _dbHelper.readAllTrips();
    final tripNames = <int, String>{
      for (final t in trips)
        if (t.id != null) t.id!: t.name,
    };
    final tripExps = (await _dbHelper.readAllTripExpenses())
        .where((e) => e.categoryId == catId)
        .toList();

    if (!mounted) return;
    setState(() {
      _allCategories = categories;
      _mainExpenses = expenses;
      _ccExpenses = cc;
      _tripNamesById = tripNames;
      _tripExpenses = tripExps;
      if (_scope == _CategoryTxScope.creditCard &&
          cc.isEmpty &&
          expenses.isNotEmpty) {
        _scope = _CategoryTxScope.main;
      }
      _loading = false;
    });
  }

  String _formatCurrency(double amount) {
    final format = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹ ',
      decimalDigits: amount == amount.roundToDouble() ? 0 : 2,
    );
    return format.format(amount);
  }

  Future<void> _editMainExpense(ExpenseItem expense) async {
    await showDialog(
      context: context,
      builder: (ctx) => ExpenseEditorDialog(
        title: 'Edit Expense',
        expense: expense,
        categories: _allCategories,
        onSaved: (updated) async {
          await _dbHelper.updateExpense(updated);
          await WidgetSyncService.sync();
          await _load();
          widget.onChanged?.call();
        },
      ),
    );
  }

  Future<void> _deleteMainExpense(int id) async {
    await _dbHelper.deleteExpense(id);
    await WidgetSyncService.sync();
    await _load();
    widget.onChanged?.call();
  }

  Future<void> _deleteCcExpense(int id) async {
    await _dbHelper.deleteCreditCardExpense(id);
    await WidgetSyncService.sync();
    await _load();
    widget.onChanged?.call();
  }

  Future<void> _editCcExpense(CreditCardExpense item) async {
    final ccCats = _allCategories.where((c) => c.isCreditCard).toList();
    final pickerCats = ccCats.isNotEmpty ? ccCats : _allCategories;
    await showDialog(
      context: context,
      builder: (ctx) => ExpenseEditorDialog(
        title: 'Edit CC Transaction',
        expense: ExpenseItem(
          id: item.id,
          categoryId: item.categoryId,
          amount: item.amount,
          date: item.date,
          note: item.note,
        ),
        categories: pickerCats,
        onSaved: (updated) async {
          final targetCat = pickerCats.firstWhere(
            (c) => c.id == updated.categoryId,
            orElse: () => widget.category,
          );
          final nextMonthKey = ExpenseCategory.billingMonthKeyFor(
            updated.date,
            billingDay: targetCat.billingDay,
          );
          await _dbHelper.updateCreditCardExpense(
            item.copyWith(
              categoryId: updated.categoryId,
              amount: updated.amount,
              date: updated.date,
              note: updated.note,
              billingMonthKey: nextMonthKey,
            ),
          );
          await WidgetSyncService.sync();
          await _load();
          widget.onChanged?.call();
        },
      ),
    );
  }

  Future<void> _deleteTripExpense(TripExpense item) async {
    if (item.id == null) return;
    await ReceiptStorageService.deleteReceiptFile(item.receiptImagePath);
    await _dbHelper.deleteTripExpense(item.id!);
    await _load();
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final cat = widget.category;
    final mainTotal = _mainExpenses.fold<double>(0, (s, e) => s + e.amount);
    final ccUnpaidTotal = _ccExpenses
        .where((e) => !e.isPaid)
        .fold<double>(0, (s, e) => s + e.amount);
    final tripTotal = _tripExpenses.fold<double>(0, (s, e) => s + e.amount);

    final showTabs =
        !_isReportMode && (_ccExpenses.isNotEmpty || _tripExpenses.isNotEmpty);

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: AppTheme.getCardColor(context),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.getBorderColor(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: cat.color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(cat.icon, color: cat.color, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cat.name,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _isReportMode
                                ? '${_mainExpenses.length} report txns · ${_formatCurrency(mainTotal)}'
                                : '${_mainExpenses.length} main (${_formatCurrency(mainTotal)})'
                                    '${ccUnpaidTotal > 0 ? ' · CC Unpaid ${_formatCurrency(ccUnpaidTotal)}' : ''}',
                            style: TextStyle(
                              color: AppTheme.getTextMuted(context),
                              fontSize: 12,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.close,
                        color: AppTheme.getTextMuted(context),
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              if (showTabs)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppTheme.getBgColor(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.getBorderColor(context),
                      ),
                    ),
                    child: Row(
                      children: [
                        _buildScopeTab(
                          'Main (${_mainExpenses.length})',
                          _CategoryTxScope.main,
                        ),
                        if (_ccExpenses.isNotEmpty || cat.isCreditCard)
                          _buildScopeTab(
                            'CC Pool (${_ccExpenses.length})',
                            _CategoryTxScope.creditCard,
                          ),
                        if (_tripExpenses.isNotEmpty)
                          _buildScopeTab(
                            'Trips (${_tripExpenses.length})',
                            _CategoryTxScope.trips,
                          ),
                      ],
                    ),
                  ),
                ),
              const Divider(height: 1),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _buildScopeList(scrollController, tripTotal),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildScopeTab(String label, _CategoryTxScope scope) {
    final selected = _scope == scope;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _scope = scope),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: selected
                ? AppTheme.primaryGreen.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                color: selected
                    ? AppTheme.primaryGreen
                    : AppTheme.getTextMuted(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScopeList(ScrollController controller, double tripTotal) {
    if (_scope == _CategoryTxScope.creditCard) {
      if (_ccExpenses.isEmpty) {
        return Center(
          child: Text(
            'No credit card transactions for ${widget.category.name}.',
            style: TextStyle(color: AppTheme.getTextMuted(context)),
          ),
        );
      }
      return ListView.builder(
        controller: controller,
        padding: const EdgeInsets.all(16),
        itemCount: _ccExpenses.length,
        itemBuilder: (context, index) {
          final item = _ccExpenses[index];
          final monthParsed = DateTime.tryParse('${item.billingMonthKey}-01');
          final billLabel = monthParsed != null
              ? DateFormat('MMM yyyy').format(monthParsed)
              : item.billingMonthKey;
          return SwipeToEditTile(
            dismissKey: ValueKey('sheet_cc_${item.id ?? index}'),
            enabled: !item.isPaid,
            margin: const EdgeInsets.only(bottom: 10),
            onEdit: () => _editCcExpense(item),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.getBgColor(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.getBorderColor(context)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.note.isNotEmpty
                              ? item.note
                              : widget.category.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${DateFormat('dd MMM yyyy').format(item.date)} · Bill: $billLabel',
                          style: TextStyle(
                            color: AppTheme.getTextMuted(context),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatCurrency(item.amount),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppTheme.primaryBlue,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: (item.isPaid
                                  ? AppTheme.primaryGreen
                                  : AppTheme.primaryYellow)
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          item.isPaid ? 'Bill Paid' : 'Pooled',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: item.isPaid
                                ? AppTheme.primaryGreen
                                : AppTheme.primaryYellow,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!item.isPaid) ...[
                    IconButton(
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: AppTheme.primaryGreen,
                      ),
                      tooltip: 'Edit CC transaction',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _editCcExpense(item),
                    ),
                    if (item.id != null)
                      IconButton(
                        icon: const Icon(
                          Icons.close,
                          size: 18,
                          color: AppTheme.primaryRed,
                        ),
                        tooltip: 'Delete CC transaction',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _deleteCcExpense(item.id!),
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    }

    if (_scope == _CategoryTxScope.trips) {
      return ListView.builder(
        controller: controller,
        padding: const EdgeInsets.all(16),
        itemCount: _tripExpenses.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Trip Total: ${_formatCurrency(tripTotal)}',
                style: TextStyle(
                  color: AppTheme.getTextMuted(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            );
          }
          final item = _tripExpenses[index - 1];
          final tripName = _tripNamesById[item.tripId] ?? 'Trip';
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.getBgColor(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.getBorderColor(context)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.note.isNotEmpty
                            ? item.note
                            : widget.category.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$tripName · ${DateFormat('dd MMM yyyy').format(item.date)} · ${item.paidBy}',
                        style: TextStyle(
                          color: AppTheme.getTextMuted(context),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  _formatCurrency(item.amount),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: AppTheme.primaryBlue,
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.close,
                    size: 18,
                    color: AppTheme.primaryRed,
                  ),
                  onPressed: () => _deleteTripExpense(item),
                ),
              ],
            ),
          );
        },
      );
    }

    if (_mainExpenses.isEmpty) {
      return Center(
        child: Text(
          'No transactions in ${widget.category.name} yet.',
          style: TextStyle(color: AppTheme.getTextMuted(context)),
        ),
      );
    }

    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.all(16),
      itemCount: _mainExpenses.length,
      itemBuilder: (context, index) {
        final exp = _mainExpenses[index];
        return SwipeToEditTile(
          dismissKey: ValueKey('sheet_main_${exp.id ?? index}'),
          enabled: !_isReportMode,
          margin: const EdgeInsets.only(bottom: 10),
          onEdit: () => _editMainExpense(exp),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.getBgColor(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.getBorderColor(context)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        exp.note.isNotEmpty ? exp.note : widget.category.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        DateFormat('dd MMM yyyy').format(exp.date),
                        style: TextStyle(
                          color: AppTheme.getTextMuted(context),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  _formatCurrency(exp.amount),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppTheme.primaryGreen,
                  ),
                ),
                if (!_isReportMode) ...[
                  IconButton(
                    icon: const Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: AppTheme.primaryGreen,
                    ),
                    tooltip: 'Edit expense',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _editMainExpense(exp),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close,
                      size: 18,
                      color: AppTheme.primaryRed,
                    ),
                    tooltip: 'Delete expense',
                    visualDensity: VisualDensity.compact,
                    onPressed:
                        exp.id != null ? () => _deleteMainExpense(exp.id!) : null,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
