import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:intl/intl.dart';
import '../theme.dart';
import '../models.dart';
import '../database/db_helper.dart';
import '../widgets/category_transactions_sheet.dart';

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  final _dbHelper = DatabaseHelper.instance;
  List<ExpenseCategory> _categories = [];
  Map<int, int> _transactionCounts = {};
  Map<int, int> _tripCounts = {};
  Map<int, int> _ccCounts = {};
  Map<int, double> _categorySpent = {};
  Map<int, double> _ccUnpaidSpent = {};

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final categories = await _dbHelper.readAllCategories();
    final expenses = await _dbHelper.readAllExpenses();
    final tripExpenses = await _dbHelper.readAllTripExpenses();
    final ccExpenses = await _dbHelper.readAllCreditCardExpenses();

    Map<int, int> counts = {};
    Map<int, int> tripCounts = {};
    Map<int, int> ccCounts = {};
    Map<int, double> spent = {};
    Map<int, double> ccUnpaid = {};
    for (var cat in categories) {
      counts[cat.id!] = 0;
      tripCounts[cat.id!] = 0;
      ccCounts[cat.id!] = 0;
      spent[cat.id!] = 0;
      ccUnpaid[cat.id!] = 0;
    }
    for (var exp in expenses) {
      if (counts.containsKey(exp.categoryId)) {
        counts[exp.categoryId] = counts[exp.categoryId]! + 1;
        spent[exp.categoryId] = (spent[exp.categoryId] ?? 0) + exp.amount;
      }
    }
    for (var exp in tripExpenses) {
      if (tripCounts.containsKey(exp.categoryId)) {
        tripCounts[exp.categoryId] = tripCounts[exp.categoryId]! + 1;
      }
    }
    for (var exp in ccExpenses) {
      if (ccCounts.containsKey(exp.categoryId)) {
        ccCounts[exp.categoryId] = ccCounts[exp.categoryId]! + 1;
        if (!exp.isPaid) {
          ccUnpaid[exp.categoryId] =
              (ccUnpaid[exp.categoryId] ?? 0) + exp.amount;
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _categories = categories;
      _transactionCounts = counts;
      _tripCounts = tripCounts;
      _ccCounts = ccCounts;
      _categorySpent = spent;
      _ccUnpaidSpent = ccUnpaid;
    });
  }

  String _formatCurrency(double amount) {
    final format =
        NumberFormat.currency(locale: 'en_IN', symbol: '₹ ', decimalDigits: 0);
    return format.format(amount);
  }

  Future<void> _deleteCategory(int id) async {
    final count = _transactionCounts[id] ?? 0;
    final tripCount = _tripCounts[id] ?? 0;
    final ccCount = _ccCounts[id] ?? 0;
    if (count > 0 || tripCount > 0 || ccCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count > 0
                ? 'Cannot delete category because it is used in existing expenses.'
                : (ccCount > 0
                    ? 'Cannot delete category because it is used in credit card transactions.'
                    : 'Cannot delete category because it is used in existing trip expenses.'),
          ),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
      return;
    }
    await _dbHelper.deleteCategory(id);
    _loadData();
  }

  void _showAddCategorySheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _CategoryFormSheet(onSaved: _loadData),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Categories'),
        actions: [
          TextButton.icon(
            onPressed: _showAddCategorySheet,
            icon: const Icon(Icons.add, color: AppTheme.primaryGreen, size: 18),
            label: const Text('Add Category', style: TextStyle(color: AppTheme.primaryGreen)),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),
          Center(
            child: Text('Manage your expense categories', style: TextStyle(color: AppTheme.getTextMuted(context))),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _categories.length,
              itemBuilder: (context, index) {
                final cat = _categories[index];
                final count = _transactionCounts[cat.id!] ?? 0;
                final spent = _categorySpent[cat.id!] ?? 0;
                return _buildCategoryItem(cat, count, spent);
              },
            ),
          )
        ],
      ),
    );
  }

  Widget _buildCategoryItem(
    ExpenseCategory category,
    int count,
    double spent,
  ) {
    final budget = category.monthlyBudget;
    final hasBudget = budget != null && budget > 0;
    final isOverBudget = hasBudget && spent > budget;
    final ratio = hasBudget ? (spent / budget).clamp(0.0, 1.0) : 0.0;
    final barColor = isOverBudget
        ? AppTheme.primaryRed
        : (hasBudget && spent / budget >= 0.8
            ? AppTheme.primaryYellow
            : category.color);
    final ccCount = _ccCounts[category.id!] ?? 0;
    final ccUnpaid = _ccUnpaidSpent[category.id!] ?? 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isOverBudget
              ? AppTheme.primaryRed.withValues(alpha: 0.6)
              : AppTheme.getBorderColor(context),
        ),
      ),
      child: InkWell(
        onTap: () => showCategoryTransactionsSheet(
          context,
          category: category,
          onChanged: _loadData,
        ),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: category.color,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(category.icon, color: Colors.white),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            category.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (category.isCreditCard) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  AppTheme.primaryBlue.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'CC · Day ${category.billingDay}',
                              style: const TextStyle(
                                color: AppTheme.primaryBlue,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        if (isOverBudget) ...[
                          const SizedBox(width: 6),
                          const Tooltip(
                            message: 'Over monthly budget',
                            child: Icon(
                              Icons.warning_amber_rounded,
                              color: AppTheme.primaryRed,
                              size: 18,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      category.isCreditCard && ccCount > 0
                          ? '$count main · $ccCount CC (${_formatCurrency(ccUnpaid)} unpaid)'
                          : '$count ${count == 1 ? 'Transaction' : 'Transactions'}',
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontSize: 12,
                      ),
                    ),
                    if (hasBudget) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              '${_formatCurrency(spent)} / ${_formatCurrency(budget)}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: isOverBudget
                                    ? AppTheme.primaryRed
                                    : AppTheme.getTextMuted(context),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isOverBudget)
                            Text(
                              'Over by ${_formatCurrency(spent - budget)}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryRed,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 5,
                          backgroundColor: AppTheme.getBorderColor(context),
                          valueColor: AlwaysStoppedAnimation<Color>(barColor),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                children: [
                  _buildActionBtn(Icons.edit, AppTheme.primaryGreen, () {
                    _showEditCategorySheet(category);
                  }),
                  const SizedBox(width: 8),
                  _buildActionBtn(Icons.delete_outline, AppTheme.primaryRed,
                      () => _deleteCategory(category.id!)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionBtn(IconData icon, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppTheme.getBgColor(context),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
    );
  }

  void _showEditCategorySheet(ExpenseCategory category) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: _CategoryFormSheet(category: category, onSaved: _loadData),
      ),
    );
  }
}

class _CategoryFormSheet extends StatefulWidget {
  final ExpenseCategory? category;
  final VoidCallback onSaved;

  const _CategoryFormSheet({this.category, required this.onSaved});

  @override
  State<_CategoryFormSheet> createState() => _CategoryFormSheetState();
}

class _CategoryFormSheetState extends State<_CategoryFormSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _budgetController;
  late int _selectedColor;
  late int _selectedIcon;
  late bool _isCreditCard;
  late int _billingDay;
  String? _budgetError;

  bool get _isEditing => widget.category != null;

  final List<int> _colors = const [
    0xFF00C458, // Green
    0xFF1E88E5, // Blue
    0xFFE53935, // Red
    0xFFFFB300, // Yellow
    0xFF8E24AA, // Purple
    0xFF00ACC1, // Cyan
    0xFFD81B60, // Pink
    0xFF455A64, // Blue Grey
  ];

  final List<IconData> _icons = ExpenseCategory.availableIcons;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.category?.name ?? '');
    final existingBudget = widget.category?.monthlyBudget;
    _budgetController = TextEditingController(
      text: existingBudget == null
          ? ''
          : (existingBudget == existingBudget.roundToDouble()
              ? existingBudget.toInt().toString()
              : existingBudget.toString()),
    );
    _selectedColor = widget.category?.colorValue ?? 0xFF00C458;
    _selectedIcon = widget.category?.iconCodePoint ?? Icons.restaurant.codePoint;
    _isCreditCard = widget.category?.isCreditCard ?? false;
    _billingDay = widget.category?.billingDay ?? 1;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  void _showColorPicker() {
    Color tempColor = Color(_selectedColor);
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Pick a color!'),
          backgroundColor: AppTheme.getCardColor(context),
          content: SingleChildScrollView(
            child: ColorPicker(
              pickerColor: tempColor,
              onColorChanged: (color) => tempColor = color,
              pickerAreaHeightPercent: 0.8,
              enableAlpha: false,
              labelTypes: const [],
              displayThumbColor: true,
            ),
          ),
          actions: <Widget>[
            TextButton(
              child: const Text('Got it', style: TextStyle(color: AppTheme.primaryGreen)),
              onPressed: () {
                setState(() => _selectedColor = tempColor.toARGB32());
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    final budgetText = _budgetController.text.trim();
    double? monthlyBudget;
    if (budgetText.isNotEmpty) {
      final parsed = double.tryParse(budgetText);
      if (parsed == null || parsed <= 0) {
        setState(() => _budgetError = 'Enter a valid budget greater than 0');
        return;
      }
      monthlyBudget = parsed;
    }

    if (_isEditing) {
      final updated = ExpenseCategory(
        id: widget.category!.id,
        name: name,
        colorValue: _selectedColor,
        iconCodePoint: _selectedIcon,
        iconFontFamily: widget.category!.iconFontFamily,
        monthlyBudget: monthlyBudget,
        isCreditCard: _isCreditCard,
        billingDay: _billingDay,
      );
      await DatabaseHelper.instance.updateCategory(updated);
    } else {
      final cat = ExpenseCategory(
        name: name,
        colorValue: _selectedColor,
        iconCodePoint: _selectedIcon,
        monthlyBudget: monthlyBudget,
        isCreditCard: _isCreditCard,
        billingDay: _billingDay,
      );
      await DatabaseHelper.instance.createCategory(cat);
    }

    widget.onSaved();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.getCardColor(context),
          borderRadius: _isEditing
              ? BorderRadius.circular(20)
              : const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          top: 24,
          left: 24,
          right: 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _isEditing ? 'Edit Category' : 'Add Category',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: AppTheme.getTextMuted(context)),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Category Name', style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
            const SizedBox(height: 8),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                hintText: 'Enter category name',
              ),
            ),
            const SizedBox(height: 16),
            Text('Monthly Budget (Optional)', style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
            const SizedBox(height: 8),
            TextField(
              controller: _budgetController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                hintText: 'Leave blank for no budget',
                prefixText: '₹ ',
                errorText: _budgetError,
              ),
              onChanged: (_) {
                if (_budgetError != null) {
                  setState(() => _budgetError = null);
                }
              },
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.getBgColor(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isCreditCard
                      ? AppTheme.primaryBlue.withValues(alpha: 0.6)
                      : AppTheme.getBorderColor(context),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.credit_card,
                        size: 18,
                        color: AppTheme.primaryBlue,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Credit Card (Pool to Next Bill)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Defer swipes out of this month until marked paid',
                              style: TextStyle(
                                fontSize: 10,
                                color: AppTheme.getTextMuted(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _isCreditCard,
                        activeThumbColor: AppTheme.primaryBlue,
                        onChanged: (val) => setState(() {
                          _isCreditCard = val;
                          if (val && !_isEditing && _selectedIcon == Icons.restaurant.codePoint) {
                            _selectedIcon = Icons.credit_card.codePoint;
                          }
                        }),
                      ),
                    ],
                  ),
                  if (_isCreditCard) ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Billing Cycle Start Day',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.getTextMuted(context),
                          ),
                        ),
                        DropdownButton<int>(
                          value: _billingDay,
                          isDense: true,
                          dropdownColor: AppTheme.getCardColor(context),
                          items: List.generate(
                            28,
                            (i) {
                              final day = i + 1;
                              final suffix = day == 1
                                  ? ' (Start of month)'
                                  : '';
                              return DropdownMenuItem<int>(
                                value: day,
                                child: Text(
                                  'Day $day$suffix',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              );
                            },
                          ),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _billingDay = val);
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text('Choose Color', style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  GestureDetector(
                    onTap: _showColorPicker,
                    child: Container(
                      margin: const EdgeInsets.only(right: 12),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: !_colors.contains(_selectedColor) ? AppTheme.primaryGreen : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: CircleAvatar(
                        backgroundColor: !_colors.contains(_selectedColor) ? Color(_selectedColor) : Colors.transparent,
                        radius: 16,
                        child: !_colors.contains(_selectedColor)
                            ? null
                            : Icon(Icons.add, color: AppTheme.getTextMuted(context)),
                      ),
                    ),
                  ),
                  ..._colors.map((c) {
                    final isSelected = c == _selectedColor;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedColor = c),
                      child: Container(
                        margin: const EdgeInsets.only(right: 12),
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: isSelected ? AppTheme.primaryGreen : Colors.transparent, width: 2),
                        ),
                        child: CircleAvatar(
                          backgroundColor: Color(c),
                          radius: 16,
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text('Choose Icon', style: TextStyle(color: AppTheme.getTextMuted(context), fontSize: 12)),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 125),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: _icons.map((icon) {
                    final isSelected = icon.codePoint == _selectedIcon;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedIcon = icon.codePoint),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.getBgColor(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isSelected ? AppTheme.primaryGreen : AppTheme.getBorderColor(context)),
                        ),
                        child: Icon(icon, color: isSelected ? AppTheme.primaryGreen : AppTheme.getTextMuted(context)),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      backgroundColor: AppTheme.getBgColor(context),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text('Cancel', style: TextStyle(color: AppTheme.getTextMuted(context))),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _save,
                    child: Text(_isEditing ? 'Save Changes' : 'Add Category'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
