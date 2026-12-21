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
