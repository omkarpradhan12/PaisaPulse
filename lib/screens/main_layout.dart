import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:intl/intl.dart';
import '../theme.dart';
import '../models.dart';
import '../database/db_helper.dart';
import '../services/shortcut_service.dart';
import '../services/widget_sync_service.dart';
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
  int _currentIndex = 0;
  bool _isAddExpenseDialogOpen = false;
  bool _isTripShortcutFlowOpen = false;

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

  Widget _buildScreenForIndex(int index, {bool showCcTab = false}) {
    return switch (index) {
      0 => DashboardScreen(
          key: UniqueKey(),
          onViewAllPressed: () => _onItemTapped(1),
          onViewCcPressed: () => _openExpensesTab(showCc: true),
          onDataRestored: _refreshAllScreens,
        ),
      1 => ExpensesScreen(
          key: UniqueKey(),
          initialShowCreditCard: showCcTab,
        ),
      2 => TripsScreen(
          key: UniqueKey(),
          onMainExpensesChanged: _refreshAllScreens,
        ),
      _ => CategoriesScreen(key: UniqueKey()),
    };
  }

  void _openExpensesTab({bool showCc = false}) {
    setState(() {
      _currentIndex = 1;
      _screens[1] = _buildScreenForIndex(1, showCcTab: showCc);
    });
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
      } else if (shortcutType == 'add_trip_expense') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _openAddTripExpenseFromShortcut();
        });
      }
    });

    quickActions.setShortcutItems(<ShortcutItem>[
      const ShortcutItem(
        type: 'add_expense',
        localizedTitle: 'Add Expense',
        icon: 'add_icon',
      ),
      const ShortcutItem(
        type: 'add_trip_expense',
        localizedTitle: 'Add Trip Expense',
        icon: 'trip_add_icon',
      ),
    ]);
  }

  Future<void> _setupPinnedShortcuts() async {
    ShortcutService.channel.setMethodCallHandler((call) async {
      if (call.method == 'onShortcutAction') {
        _dispatchShortcutArguments(call.arguments);
      }
    });

    try {
      final payload = await ShortcutService.channel
          .invokeMethod<dynamic>('getInitialShortcutPayload');
      if (payload != null) {
        _dispatchShortcutArguments(payload);
        return;
      }
      final initialAction = await ShortcutService.channel
          .invokeMethod<String>('getInitialShortcutAction');
      if (initialAction != null) {
        _dispatchShortcutArguments(initialAction);
      }
    } on MissingPluginException {
      // Platform shortcut channel is unavailable on non-Android targets and tests.
    }
  }

  void _dispatchShortcutArguments(dynamic rawArgs) {
    String? action;
    int? tripId;
    if (rawArgs is String) {
      action = rawArgs;
    } else if (rawArgs is Map) {
      action = rawArgs['action'] as String?;
      final rawTripId = rawArgs['tripId'];
      if (rawTripId is int) {
        tripId = rawTripId;
      }
    }

    if (action == 'add_expense') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openAddExpenseFromShortcut();
      });
    } else if (action == 'add_trip_expense') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openAddTripExpenseFromShortcut(tripId: tripId);
      });
    }
  }

  Future<void> _openAddTripExpenseFromShortcut({int? tripId}) async {
    if (!mounted || _isTripShortcutFlowOpen) return;
    _isTripShortcutFlowOpen = true;
    try {
      if (_currentIndex != 2) {
        _onItemTapped(2);
      }

      final trips = await DatabaseHelper.instance.readAllTrips();
      if (!mounted) return;

      Trip? targetTrip;
      if (tripId != null) {
        targetTrip = trips.where((t) => t.id == tripId).firstOrNull;
        if (targetTrip == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('That trip was deleted. Choose or create a trip.'),
              backgroundColor: AppTheme.primaryRed,
            ),
          );
          return;
        }
      } else if (trips.isEmpty) {
        Trip? createdTrip;
        await showDialog(
          context: context,
          builder: (context) => TripFormDialog(
            onSaved: (trip) async {
              createdTrip = await DatabaseHelper.instance.createTrip(trip);
            },
          ),
        );
        if (!mounted || createdTrip == null) return;
        _refreshAllScreens();
        targetTrip = createdTrip;
      } else if (trips.length == 1) {
        targetTrip = trips.first;
      } else {
        final unsettled = trips.where((t) => !t.isSettled).toList();
        if (unsettled.length == 1) {
          targetTrip = unsettled.first;
        } else {
          targetTrip = await showDialog<Trip>(
            context: context,
            builder: (ctx) => SimpleDialog(
              backgroundColor: AppTheme.getCardColor(ctx),
              title: const Text('Choose Trip'),
              children: trips
                  .map(
                    (trip) => SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, trip),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                trip.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${trip.peopleCount} ${trip.peopleCount == 1 ? 'person' : 'people'}',
                              style: TextStyle(
                                color: AppTheme.getTextMuted(ctx),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          );
        }
      }

      if (!mounted || targetTrip == null) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => TripDetailScreen(
            initialTrip: targetTrip!,
            openAddExpenseOnStart: true,
            onMainExpensesChanged: _refreshAllScreens,
          ),
        ),
      );
      _refreshAllScreens();
    } finally {
      _isTripShortcutFlowOpen = false;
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
  bool _poolToNextCcBill = true;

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
    if (amount == null || amount <= 0) return;

    final selectedCat = _categories
        .where((c) => c.id == _selectedCategoryId)
        .firstOrNull;
    if (selectedCat != null && selectedCat.isCreditCard && _poolToNextCcBill) {
      final billingMonthKey = ExpenseCategory.billingMonthKeyFor(
        _selectedDate,
        billingDay: selectedCat.billingDay,
      );
      await DatabaseHelper.instance.createCreditCardExpense(
        CreditCardExpense(
          categoryId: _selectedCategoryId!,
          amount: amount,
          date: _selectedDate,
          note: note,
          billingMonthKey: billingMonthKey,
        ),
      );
    } else {
      final expense = ExpenseItem(
        categoryId: _selectedCategoryId!,
        amount: amount,
        date: _selectedDate,
        note: note,
      );
      await DatabaseHelper.instance.createExpense(expense);
    }

    await WidgetSyncService.sync();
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

            Builder(
              builder: (context) {
                final selectedCat = _categories
                    .where((c) => c.id == _selectedCategoryId)
                    .firstOrNull;
                if (selectedCat == null || !selectedCat.isCreditCard) {
                  return const SizedBox.shrink();
                }
                final key = ExpenseCategory.billingMonthKeyFor(
                  _selectedDate,
                  billingDay: selectedCat.billingDay,
                );
                final billDate = DateTime.tryParse('$key-01');
                final billLabel = billDate != null
                    ? DateFormat('MMM yyyy').format(billDate)
                    : key;
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (_poolToNextCcBill
                            ? AppTheme.primaryBlue
                            : AppTheme.primaryGreen)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (_poolToNextCcBill
                              ? AppTheme.primaryBlue
                              : AppTheme.primaryGreen)
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () =>
                                  setState(() => _poolToNextCcBill = true),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                  horizontal: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: _poolToNextCcBill
                                      ? AppTheme.primaryBlue
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Ongoing Bill Pool',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: _poolToNextCcBill
                                        ? Colors.white
                                        : AppTheme.getTextMuted(context),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: InkWell(
                              onTap: () =>
                                  setState(() => _poolToNextCcBill = false),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                  horizontal: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: !_poolToNextCcBill
                                      ? AppTheme.primaryGreen
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Paid Bill (Count Now)',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: !_poolToNextCcBill
                                        ? Colors.white
                                        : AppTheme.getTextMuted(context),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            _poolToNextCcBill
                                ? Icons.credit_card
                                : Icons.check_circle_outline,
                            size: 15,
                            color: _poolToNextCcBill
                                ? AppTheme.primaryBlue
                                : AppTheme.primaryGreen,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _poolToNextCcBill
                                  ? 'Pools into $billLabel CC bill (excluded from current month spend)'
                                  : 'Counts directly into live expenses now (already-paid bill)',
                              style: TextStyle(
                                color: _poolToNextCcBill
                                    ? AppTheme.primaryBlue
                                    : AppTheme.primaryGreen,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(height: 24),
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
