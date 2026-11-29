import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../theme.dart';
import '../models.dart';
import '../database/db_helper.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final _dbHelper = DatabaseHelper.instance;
  List<ExpenseItem> _allExpenses = [];
  List<ExpenseCategory> _categories = [];

  // Filter/Sort State
  List<ExpenseItem> _filteredExpenses = [];
  int? _selectedCategoryId;
  DateTime? _startDate;
  DateTime? _endDate;
  bool _sortAscending = false; // default to newest first

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final expenses = await _dbHelper.readAllExpenses();
    final categories = await _dbHelper.readAllCategories();
    setState(() {
      _allExpenses = expenses;
      _categories = categories;
      _applyFiltersAndSort();
    });
  }

  void _applyFiltersAndSort() {
    List<ExpenseItem> result = List.from(_allExpenses);

    // Filter by Category
    if (_selectedCategoryId != null) {
      result = result.where((e) => e.categoryId == _selectedCategoryId).toList();
    }

    // Filter by Date Range
    if (_startDate != null && _endDate != null) {
      result = result.where((e) {
        return e.date.isAfter(_startDate!) && e.date.isBefore(_endDate!.add(const Duration(days: 1))) ||
               (e.date.year == _startDate!.year && e.date.month == _startDate!.month && e.date.day == _startDate!.day) ||
               (e.date.year == _endDate!.year && e.date.month == _endDate!.month && e.date.day == _endDate!.day);
      }).toList();
    }

    // Sort by Date
    result.sort((a, b) {
      if (_sortAscending) {
        return a.date.compareTo(b.date);
      } else {
        return b.date.compareTo(a.date);
      }
    });

    setState(() {
      _filteredExpenses = result;
    });
  }

  String _formatCurrency(double amount) {
    final format = NumberFormat.currency(locale: 'en_IN', symbol: '₹ ', decimalDigits: 0);
    return format.format(amount);
  }

  Future<void> _deleteExpense(int id) async {
    await _dbHelper.deleteExpense(id);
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

  static const MethodChannel _shortcutChannel = MethodChannel('com.example.paisa_pulse/shortcuts');

  Future<void> _pinAddExpenseShortcut() async {
    try {
      final supported = await _shortcutChannel.invokeMethod<bool>('pinAddExpenseShortcut') ?? false;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            supported
                ? 'Confirm the launcher prompt to add "Add Expense" to your home screen.'
                : 'Pinned home-screen shortcuts are not supported by this launcher. Long-press the app icon instead.',
          ),
          backgroundColor: supported ? AppTheme.primaryGreen : AppTheme.primaryRed,
        ),
      );
    } on MissingPluginException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Home-screen shortcut pinning is supported on Android.'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    double totalAmount = _filteredExpenses.fold(0, (sum, item) => sum + item.amount);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Expenses'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_to_home_screen),
            tooltip: 'Pin Add Expense Shortcut',
            onPressed: _pinAddExpenseShortcut,
          ),
        ],
      ),
      body: Column(
        children: [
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
                        value: _selectedCategoryId,
                        hint: Text('Category', style: TextStyle(color: AppTheme.getTextMuted(context))),
                        dropdownColor: AppTheme.getCardColor(context),
                        icon: Icon(Icons.filter_list, color: AppTheme.getTextMuted(context)),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('All Categories')),
                          ..._categories.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis))),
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
                    icon: Icon(_sortAscending ? Icons.arrow_upward : Icons.arrow_downward, color: AppTheme.primaryGreen),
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

          // Expenses List
          Expanded(
            child: _filteredExpenses.isEmpty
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
                  ),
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
                      decoration: BoxDecoration(color: AppTheme.primaryGreen.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.account_balance_wallet, color: AppTheme.primaryGreen),
                    ),
                    const SizedBox(width: 12),
                    Text('TOTAL', style: TextStyle(color: AppTheme.getTextMuted(context), fontWeight: FontWeight.bold, letterSpacing: 1)),
                  ],
                ),
                Flexible(
                  child: Text(
                    _formatCurrency(totalAmount),
                    style: TextStyle(color: AppTheme.primaryGreen, fontSize: 24, fontWeight: FontWeight.bold),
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

  Widget _buildExpenseCard(ExpenseItem expense, ExpenseCategory category) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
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
    );
  }

  void _showEditExpenseDialog(ExpenseItem expense) {
    showDialog(
      context: context,
      builder: (context) => _EditExpenseDialog(
        expense: expense,
        categories: _categories,
        onSaved: (updated) async {
          await _dbHelper.updateExpense(updated);
          if (mounted) _loadData();
        },
      ),
    );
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

class _EditExpenseDialog extends StatefulWidget {
  final ExpenseItem expense;
  final List<ExpenseCategory> categories;
  final Future<void> Function(ExpenseItem updated) onSaved;

  const _EditExpenseDialog({
    required this.expense,
    required this.categories,
    required this.onSaved,
  });

  @override
  State<_EditExpenseDialog> createState() => _EditExpenseDialogState();
}

class _EditExpenseDialogState extends State<_EditExpenseDialog> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late int _selectedCategoryId;
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(text: widget.expense.amount.toString());
    _noteController = TextEditingController(text: widget.expense.note);
    _selectedCategoryId = widget.categories.any((c) => c.id == widget.expense.categoryId)
        ? widget.expense.categoryId
        : (widget.categories.isNotEmpty ? widget.categories.first.id! : widget.expense.categoryId);
    _selectedDate = widget.expense.date;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: const Text('Edit Expense'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount', prefixText: '₹ '),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: widget.categories.any((c) => c.id == _selectedCategoryId) ? _selectedCategoryId : null,
              decoration: const InputDecoration(labelText: 'Category'),
              dropdownColor: AppTheme.getCardColor(context),
              items: widget.categories.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedCategoryId = val);
                }
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              decoration: const InputDecoration(labelText: 'Note (Optional)'),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _selectedDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );
                if (picked != null) {
                  setState(() => _selectedDate = picked);
                }
              },
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Date'),
                child: Text(DateFormat('dd MMM yyyy').format(_selectedDate)),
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
            final amount = double.tryParse(_amountController.text.trim());
            if (amount == null) return;
            final updated = ExpenseItem(
              id: widget.expense.id,
              categoryId: _selectedCategoryId,
              amount: amount,
              date: _selectedDate,
              note: _noteController.text.trim(),
            );
            await widget.onSaved(updated);
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
