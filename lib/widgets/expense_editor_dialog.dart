import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models.dart';
import '../theme.dart';

/// Dialog for creating or editing an [ExpenseItem] in either live storage or an
/// imported/exported report.
class ExpenseEditorDialog extends StatefulWidget {
  final String title;
  final ExpenseItem? expense;
  final List<ExpenseCategory> categories;
  final DateTime? defaultDate;
  final Future<void> Function(ExpenseItem updated) onSaved;

  const ExpenseEditorDialog({
    super.key,
    required this.title,
    required this.categories,
    required this.onSaved,
    this.expense,
    this.defaultDate,
  });

  @override
  State<ExpenseEditorDialog> createState() => _ExpenseEditorDialogState();
}

class _ExpenseEditorDialogState extends State<ExpenseEditorDialog> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late int? _selectedCategoryId;
  late DateTime _selectedDate;
  String? _amountError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.expense;
    _amountController = TextEditingController(
      text: existing != null ? _formatInitialAmount(existing.amount) : '',
    );
    _noteController = TextEditingController(text: existing?.note ?? '');

    if (existing != null &&
        widget.categories.any((c) => c.id == existing.categoryId)) {
      _selectedCategoryId = existing.categoryId;
    } else if (widget.categories.isNotEmpty) {
      _selectedCategoryId = widget.categories.first.id;
    } else {
      _selectedCategoryId = existing?.categoryId;
    }

    _selectedDate = existing?.date ?? widget.defaultDate ?? DateTime.now();
  }

  static String _formatInitialAmount(double amount) {
    return amount == amount.roundToDouble()
        ? amount.toInt().toString()
        : amount.toString();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _amountError = 'Enter a valid amount greater than 0');
      return;
    }
    if (_selectedCategoryId == null) return;

    setState(() {
      _amountError = null;
      _isSaving = true;
    });

    final selectedCategory = widget.categories
        .where((c) => c.id == _selectedCategoryId)
        .firstOrNull;

    final updated = ExpenseItem(
      id: widget.expense?.id,
      categoryId: _selectedCategoryId!,
      amount: amount,
      date: _selectedDate,
      note: _noteController.text.trim(),
      category: selectedCategory,
    );

    try {
      await widget.onSaved(updated);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final validCategories =
        widget.categories.where((c) => c.id != null).toList();
    final hasSelected =
        validCategories.any((c) => c.id == _selectedCategoryId);

    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _amountController,
              autofocus: widget.expense == null,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
                errorText: _amountError,
              ),
              onChanged: (_) {
                if (_amountError != null) {
                  setState(() => _amountError = null);
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: hasSelected ? _selectedCategoryId : null,
              decoration: const InputDecoration(labelText: 'Category'),
              dropdownColor: AppTheme.getCardColor(context),
              items: validCategories
                  .map(
                    (c) => DropdownMenuItem<int>(
                      value: c.id,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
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
                  setState(() {
                    _selectedDate = DateTime(
                      picked.year,
                      picked.month,
                      picked.day,
                      _selectedDate.hour,
                      _selectedDate.minute,
                    );
                  });
                }
              },
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Date'),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(DateFormat('dd MMM yyyy').format(_selectedDate)),
                    Icon(
                      Icons.calendar_today,
                      size: 16,
                      color: AppTheme.getTextMuted(context),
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
          onPressed: _isSaving ? null : _handleSave,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Dialog for creating or editing a [CreditCardExpense] with billing pool
/// month override and individual Paid toggle support.
class CreditCardExpenseEditorDialog extends StatefulWidget {
  final CreditCardExpense expense;
  final List<ExpenseCategory> categories;
  final Future<void> Function(CreditCardExpense updated, bool wasPaid) onSaved;

  const CreditCardExpenseEditorDialog({
    super.key,
    required this.expense,
    required this.categories,
    required this.onSaved,
  });

  @override
  State<CreditCardExpenseEditorDialog> createState() =>
      _CreditCardExpenseEditorDialogState();
}

class _CreditCardExpenseEditorDialogState
    extends State<CreditCardExpenseEditorDialog> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late int? _selectedCategoryId;
  late DateTime _selectedDate;
  late String _selectedBillingMonthKey;
  late bool _isPaid;
  bool _manualPoolSelected = false;
  String? _amountError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.expense;
    _amountController = TextEditingController(
      text: existing.amount == existing.amount.roundToDouble()
          ? existing.amount.toInt().toString()
          : existing.amount.toString(),
    );
    _noteController = TextEditingController(text: existing.note);
    if (widget.categories.any((c) => c.id == existing.categoryId)) {
      _selectedCategoryId = existing.categoryId;
    } else if (widget.categories.isNotEmpty) {
      _selectedCategoryId = widget.categories.first.id;
    } else {
      _selectedCategoryId = existing.categoryId;
    }
    _selectedDate = existing.date;
    _selectedBillingMonthKey = existing.billingMonthKey;
    _isPaid = existing.isPaid;

    final autoKey = _autoBillingMonthKey();
    _manualPoolSelected = autoKey != _selectedBillingMonthKey;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  int get _activeBillingDay {
    final cat = widget.categories
        .where((c) => c.id == _selectedCategoryId)
        .firstOrNull;
    return cat?.billingDay ?? 1;
  }

  String _autoBillingMonthKey() => ExpenseCategory.billingMonthKeyFor(
        _selectedDate,
        billingDay: _activeBillingDay,
      );

  List<String> _buildPoolOptions() {
    final now = DateTime.now();
    final keys = <String>{
      _autoBillingMonthKey(),
      _selectedBillingMonthKey,
      widget.expense.billingMonthKey,
      for (var offset = -2; offset <= 3; offset++)
        '${DateTime(now.year, now.month + offset, 1).year}-'
            '${DateTime(now.year, now.month + offset, 1).month.toString().padLeft(2, '0')}',
    };
    final list = keys.toList()..sort();
    return list;
  }

  String _formatMonthOption(String key) {
    final parsed = DateTime.tryParse('$key-01');
    final label = parsed != null ? DateFormat('MMM yyyy').format(parsed) : key;
    return key == _autoBillingMonthKey() ? '$label (Auto)' : label;
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    final parsedAmount = double.tryParse(_amountController.text.trim());
    if (parsedAmount == null || parsedAmount <= 0) {
      setState(() => _amountError = 'Enter a valid amount greater than 0');
      return;
    }
    if (_selectedCategoryId == null) return;

    setState(() {
      _amountError = null;
      _isSaving = true;
    });

    final updated = widget.expense.copyWith(
      categoryId: _selectedCategoryId!,
      amount: double.parse(parsedAmount.toStringAsFixed(2)),
      date: _selectedDate,
      note: _noteController.text.trim(),
      billingMonthKey: _selectedBillingMonthKey,
      isPaid: _isPaid,
    );

    await widget.onSaved(updated, widget.expense.isPaid);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final poolOptions = _buildPoolOptions();
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: const Text('Edit CC Transaction'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryBlue,
              ),
              decoration: InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
                errorText: _amountError,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue:
                  widget.categories.any((c) => c.id == _selectedCategoryId)
                      ? _selectedCategoryId
                      : null,
              decoration: const InputDecoration(labelText: 'Card Category'),
              dropdownColor: AppTheme.getCardColor(context),
              items: widget.categories
                  .map(
                    (c) => DropdownMenuItem<int>(
                      value: c.id,
                      child: Row(
                        children: [
                          Icon(c.icon, color: c.color, size: 18),
                          const SizedBox(width: 8),
                          Text(c.name, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() {
                  _selectedCategoryId = val;
                  if (!_manualPoolSelected) {
                    _selectedBillingMonthKey = _autoBillingMonthKey();
                  }
                });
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
                  setState(() {
                    _selectedDate = DateTime(
                      picked.year,
                      picked.month,
                      picked.day,
                      _selectedDate.hour,
                      _selectedDate.minute,
                    );
                    if (!_manualPoolSelected) {
                      _selectedBillingMonthKey = _autoBillingMonthKey();
                    }
                  });
                }
              },
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Date'),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(DateFormat('dd MMM yyyy').format(_selectedDate)),
                    Icon(
                      Icons.calendar_today,
                      size: 16,
                      color: AppTheme.getTextMuted(context),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: poolOptions.contains(_selectedBillingMonthKey)
                  ? _selectedBillingMonthKey
                  : poolOptions.first,
              decoration: const InputDecoration(labelText: 'Billing Pool'),
              dropdownColor: AppTheme.getCardColor(context),
              items: poolOptions
                  .map(
                    (k) => DropdownMenuItem<String>(
                      value: k,
                      child: Text(
                        _formatMonthOption(k),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() {
                  _selectedBillingMonthKey = val;
                  _manualPoolSelected = val != _autoBillingMonthKey();
                });
              },
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.getBgColor(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isPaid
                      ? AppTheme.primaryGreen.withValues(alpha: 0.6)
                      : AppTheme.getBorderColor(context),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Mark Paid Now',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          _isPaid
                              ? 'Creates a live expense and clears from unpaid CC pool'
                              : 'Keep in unpaid CC pool for billing month',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.getTextMuted(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _isPaid,
                    activeThumbColor: AppTheme.primaryGreen,
                    onChanged: (val) => setState(() => _isPaid = val),
                  ),
                ],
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
          onPressed: _isSaving ? null : _handleSave,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Wraps a transaction card so swiping left opens its editor without dismissing
/// the card from the list.
class SwipeToEditTile extends StatelessWidget {
  final Key dismissKey;
  final bool enabled;
  final Future<void> Function()? onEdit;
  final EdgeInsetsGeometry margin;
  final double borderRadius;
  final Widget child;

  const SwipeToEditTile({
    super.key,
    required this.dismissKey,
    required this.onEdit,
    required this.child,
    this.enabled = true,
    this.margin = EdgeInsets.zero,
    this.borderRadius = 12,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled || onEdit == null) {
      return Padding(padding: margin, child: child);
    }

    return Padding(
      padding: margin,
      child: Dismissible(
        key: dismissKey,
        direction: DismissDirection.endToStart,
        dismissThresholds: const {DismissDirection.endToStart: 0.25},
        confirmDismiss: (_) async {
          await onEdit!();
          return false;
        },
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: AppTheme.primaryGreen.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: AppTheme.primaryGreen.withValues(alpha: 0.55),
            ),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.edit_outlined,
                color: AppTheme.primaryGreen,
                size: 18,
              ),
              SizedBox(width: 6),
              Text(
                'Edit',
                style: TextStyle(
                  color: AppTheme.primaryGreen,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        child: child,
      ),
    );
  }
}
