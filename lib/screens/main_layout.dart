import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:intl/intl.dart';
import '../theme.dart';
import '../models.dart';
import '../database/db_helper.dart';
import 'dashboard_screen.dart';
import 'expenses_screen.dart';
import 'trips_screen.dart';
import 'categories_screen.dart';

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  static const MethodChannel _shortcutChannel = MethodChannel('com.example.paisa_pulse/shortcuts');

  int _currentIndex = 0;
  bool _isAddExpenseDialogOpen = false;

  final List<Widget> _screens = [];
  List<ExpenseCategory> _cachedCategories = [];

  @override
  void initState() {
    super.initState();
    _screens.addAll([
      _buildScreenForIndex(0),
      _buildScreenForIndex(1),
      _buildScreenForIndex(2),
      _buildScreenForIndex(3),
    ]);
    _preloadExpenseCategories();
    _setupQuickActions();
    _setupPinnedShortcuts();
  }

  Widget _buildScreenForIndex(int index) {
    return switch (index) {
      0 => DashboardScreen(
          key: UniqueKey(),
          onViewAllPressed: () => _onItemTapped(1),
          onDataRestored: _refreshAllScreens,
        ),
      1 => ExpensesScreen(key: UniqueKey()),
      2 => TripsScreen(
          key: UniqueKey(),
          onMainExpensesChanged: _refreshAllScreens,
        ),
      _ => CategoriesScreen(key: UniqueKey()),
    };
  }

  void _refreshAllScreens() {
    if (!mounted) return;
    setState(() {
      for (var i = 0; i < 4; i++) {
        _screens[i] = _buildScreenForIndex(i);
      }
    });
    _preloadExpenseCategories();
  }

  Future<void> _preloadExpenseCategories() async {
    final categories = await DatabaseHelper.instance.readAllCategories();
    if (mounted) {
      setState(() {
        _cachedCategories = categories;
      });
    }
  }

  void _onItemTapped(int index) {
    setState(() {
      _currentIndex = index;
      _screens[index] = _buildScreenForIndex(index);
    });
  }

  void _openAddExpenseFromShortcut() {
    if (!mounted) return;
    if (_currentIndex != 1) {
      _onItemTapped(1);
    }
    _showAddExpenseSheet();
  }

  Future<void> _showAddExpenseSheet() async {
    if (_isAddExpenseDialogOpen) return;
    _isAddExpenseDialogOpen = true;
    try {
      final freshCategories = await DatabaseHelper.instance.readAllCategories();
      if (!mounted) return;
      setState(() {
        _cachedCategories = freshCategories;
      });

      await showDialog(
        context: context,
        builder: (context) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: _AddExpenseSheet(
            onAdded: _refreshAllScreens,
            initialCategories: _cachedCategories,
          ),
        ),
      );
    } finally {
      _isAddExpenseDialogOpen = false;
    }
  }

  void _setupQuickActions() {
    const QuickActions quickActions = QuickActions();
    quickActions.initialize((String shortcutType) {
      if (shortcutType == 'add_expense') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _openAddExpenseFromShortcut();
        });
      }
    });

    quickActions.setShortcutItems(<ShortcutItem>[
      const ShortcutItem(
        type: 'add_expense',
        localizedTitle: 'Add Expense',
        icon: 'add_icon',
      ),
    ]);
  }

  Future<void> _setupPinnedShortcuts() async {
    _shortcutChannel.setMethodCallHandler((call) async {
      if (call.method == 'onShortcutAction' && call.arguments == 'add_expense') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _openAddExpenseFromShortcut();
        });
      }
    });

    try {
      final initialAction = await _shortcutChannel.invokeMethod<String>('getInitialShortcutAction');
      if (initialAction == 'add_expense') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _openAddExpenseFromShortcut();
        });
      }
    } on MissingPluginException {
      // Platform shortcut channel is unavailable on non-Android targets and tests.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: _onItemTapped,
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.grid_view_rounded),
            label: 'Dashboard',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.receipt_long_rounded),
            label: 'Expenses',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.flight_takeoff_rounded),
            label: 'Trips',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.category_rounded),
            label: 'Categories',
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _currentIndex == 1
          ? FloatingActionButton(
              onPressed: _showAddExpenseSheet,
              backgroundColor: AppTheme.primaryGreen,
              child: Icon(Icons.add, color: Colors.white),
            )
          : null,
    );
  }
}

class _AddExpenseSheet extends StatefulWidget {
  final VoidCallback onAdded;
  final List<ExpenseCategory> initialCategories;

  const _AddExpenseSheet({required this.onAdded, this.initialCategories = const []});

  @override
  State<_AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<_AddExpenseSheet> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  int? _selectedCategoryId;
  DateTime _selectedDate = DateTime.now();
  List<ExpenseCategory> _categories = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialCategories.isNotEmpty) {
      _categories = widget.initialCategories;
      _selectedCategoryId = widget.initialCategories.first.id;
    }
    _loadCategories();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    final cats = await DatabaseHelper.instance.readAllCategories();
    if (mounted) {
      setState(() {
        _categories = cats;
        if (cats.isNotEmpty && !cats.any((c) => c.id == _selectedCategoryId)) {
          _selectedCategoryId = cats.first.id;
        }
      });
    }
  }

  Future<void> _save() async {
    final amountText = _amountController.text.trim();
    final note = _noteController.text.trim();
    if (amountText.isEmpty || _selectedCategoryId == null) return;

    final amount = double.tryParse(amountText);
    if (amount == null) return;

    final expense = ExpenseItem(
      categoryId: _selectedCategoryId!,
      amount: amount,
      date: _selectedDate,
      note: note,
    );

    await DatabaseHelper.instance.createExpense(expense);
    widget.onAdded();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Container(
        color: AppTheme.getCardColor(context),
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
                Text('Add Expense', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                IconButton(
                  icon: Icon(Icons.close, color: AppTheme.getTextMuted(context)),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppTheme.primaryGreen),
              decoration: const InputDecoration(
                hintText: '0.00',
                prefixText: '₹ ',
                prefixStyle: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppTheme.primaryGreen),
              ),
            ),
            const SizedBox(height: 16),

            DropdownButtonFormField<int>(
              initialValue: _selectedCategoryId,
              decoration: const InputDecoration(labelText: 'Category'),
              dropdownColor: AppTheme.getCardColor(context),
              items: _categories.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
              onChanged: (val) => setState(() => _selectedCategoryId = val),
            ),
            const SizedBox(height: 16),

            TextField(
              controller: _noteController,
              decoration: const InputDecoration(labelText: 'Note (Optional)'),
            ),
            const SizedBox(height: 16),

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

            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                child: const Text('Save Expense'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
