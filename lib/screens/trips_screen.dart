import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../database/db_helper.dart';
import '../models.dart';
import '../theme.dart';

class TripsScreen extends StatefulWidget {
  final VoidCallback? onMainExpensesChanged;

  const TripsScreen({super.key, this.onMainExpensesChanged});

  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  final _dbHelper = DatabaseHelper.instance;
  List<Trip> _trips = [];
  Map<int, TripBreakdown> _breakdowns = {};

  @override
  void initState() {
    super.initState();
    _loadTrips();
  }

  Future<void> _loadTrips() async {
    final trips = await _dbHelper.readAllTrips();
    final allTripExpenses = await _dbHelper.readAllTripExpenses();

    final byTrip = <int, List<TripExpense>>{};
    for (final exp in allTripExpenses) {
      byTrip.putIfAbsent(exp.tripId, () => []).add(exp);
    }

    final breakdowns = <int, TripBreakdown>{};
    for (final trip in trips) {
      if (trip.id != null) {
        breakdowns[trip.id!] = TripBreakdown.compute(
          trip,
          byTrip[trip.id!] ?? const [],
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _trips = trips;
      _breakdowns = breakdowns;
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

  Future<void> _showTripEditor({Trip? existing}) async {
    await showDialog(
      context: context,
      builder: (context) => _TripFormDialog(
        existing: existing,
        onSaved: (trip) async {
          if (existing == null) {
            await _dbHelper.createTrip(trip);
          } else {
            await _dbHelper.updateTrip(trip);
          }
          await _loadTrips();
        },
      ),
    );
  }

  Future<void> _deleteTrip(Trip trip) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.getCardColor(context),
        title: const Text('Delete Trip'),
        content: Text(
          'Delete "${trip.name}" and all its trip expenses? Any share already posted to main Expenses will stay untouched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              'Cancel',
              style: TextStyle(color: AppTheme.getTextMuted(context)),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || trip.id == null) return;
    await _dbHelper.deleteTrip(trip.id!);
    await _loadTrips();
  }

  Future<void> _openTripDetail(Trip trip) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => TripDetailScreen(
          initialTrip: trip,
          onMainExpensesChanged: widget.onMainExpensesChanged,
        ),
      ),
    );
    await _loadTrips();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Trips'),
        actions: [
          TextButton.icon(
            onPressed: () => _showTripEditor(),
            icon: const Icon(Icons.add, color: AppTheme.primaryGreen, size: 18),
            label: const Text(
              'New Trip',
              style: TextStyle(color: AppTheme.primaryGreen),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _trips.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No trips yet.\nTap "New Trip" to track trip expenses separately and split your share when ready.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.getTextMuted(context),
                    fontSize: 14,
                  ),
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _trips.length,
              itemBuilder: (context, index) {
                final trip = _trips[index];
                final summary = _breakdowns[trip.id] ??
                    TripBreakdown.compute(trip, const []);
                final dateLabel = trip.endDate == null
                    ? DateFormat('dd MMM yyyy').format(trip.startDate)
                    : '${DateFormat('dd MMM').format(trip.startDate)} - ${DateFormat('dd MMM yyyy').format(trip.endDate!)}';

                return InkWell(
                  onTap: () => _openTripDetail(trip),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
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
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: (trip.isSettled
                                        ? AppTheme.primaryGreen
                                        : AppTheme.primaryBlue)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.flight_takeoff_rounded,
                                color: trip.isSettled
                                    ? AppTheme.primaryGreen
                                    : AppTheme.primaryBlue,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          trip.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (trip.isSettled) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppTheme.primaryGreen
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(20),
                                          ),
                                          child: const Text(
                                            'Settled',
                                            style: TextStyle(
                                              color: AppTheme.primaryGreen,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '$dateLabel · ${trip.peopleCount} ${trip.peopleCount == 1 ? 'person' : 'people'}',
                                    style: TextStyle(
                                      color: AppTheme.getTextMuted(context),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: AppTheme.getTextMuted(context),
                              ),
                              tooltip: 'Edit trip',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _showTripEditor(existing: trip),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: AppTheme.primaryRed,
                              ),
                              tooltip: 'Delete trip',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _deleteTrip(trip),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Total: ${_formatCurrency(summary.totalSpent)} (${summary.transactionCount} items)',
                              style: TextStyle(
                                color: AppTheme.getTextMuted(context),
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              'Your share: ${_formatCurrency(summary.yourShare)}',
                              style: const TextStyle(
                                color: AppTheme.primaryGreen,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class TripDetailScreen extends StatefulWidget {
  final Trip initialTrip;
  final VoidCallback? onMainExpensesChanged;

  const TripDetailScreen({
    super.key,
    required this.initialTrip,
    this.onMainExpensesChanged,
  });

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  final _dbHelper = DatabaseHelper.instance;
  late Trip _trip;
  List<TripExpense> _expenses = [];
  List<ExpenseCategory> _categories = [];

  @override
  void initState() {
    super.initState();
    _trip = widget.initialTrip;
    _loadData();
  }

  Future<void> _loadData() async {
    final trips = await _dbHelper.readAllTrips();
    final updatedTrip = trips.where((t) => t.id == _trip.id).firstOrNull;
    final expenses = _trip.id != null
        ? await _dbHelper.readTripExpenses(_trip.id!)
        : <TripExpense>[];
    final categories = await _dbHelper.readAllCategories();

    if (!mounted) return;
    setState(() {
      if (updatedTrip != null) {
        _trip = updatedTrip;
      }
      _expenses = expenses;
      _categories = categories;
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

  ExpenseCategory _resolveCategory(int categoryId) {
    return _categories.firstWhere(
      (c) => c.id == categoryId,
      orElse: () => ExpenseCategory(
        name: 'Other',
        colorValue: 0xFF9E9E9E,
        iconCodePoint: Icons.category.codePoint,
      ),
    );
  }

  Future<void> _editTrip() async {
    await showDialog(
      context: context,
      builder: (context) => _TripFormDialog(
        existing: _trip,
        onSaved: (updated) async {
          await _dbHelper.updateTrip(updated);
          await _loadData();
        },
      ),
    );
  }

  Future<void> _addOrEditTripExpense({TripExpense? existing}) async {
    if (_trip.id == null) return;
    final cats = await _dbHelper.readAllCategories();
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (context) => _TripExpenseDialog(
        tripId: _trip.id!,
        categories: cats,
        existing: existing,
        defaultDate: _trip.startDate,
        onSaved: (item) async {
          if (existing == null) {
            await _dbHelper.createTripExpense(item);
          } else {
            await _dbHelper.updateTripExpense(item);
          }
          await _loadData();
        },
      ),
    );
  }

  Future<void> _deleteTripExpense(TripExpense item) async {
    if (item.id == null) return;
    await _dbHelper.deleteTripExpense(item.id!);
    await _loadData();
  }

  Future<void> _postShareToMainExpenses(TripBreakdown breakdown) async {
    if (breakdown.yourShare <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Your calculated share is ₹ 0.'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
      return;
    }

    await showDialog(
      context: context,
      builder: (context) => _PostTripShareDialog(
        trip: _trip,
        suggestedAmount: breakdown.yourShare,
        onConfirm: (amount, date, note) async {
          await _dbHelper.postTripShareToMainExpenses(
            _trip,
            amount: amount,
            date: date,
            note: note,
          );
          widget.onMainExpensesChanged?.call();
          await _loadData();
          if (!mounted) return;
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text(
                'Added ${_formatCurrency(amount)} to Expenses under "Trip"',
              ),
              backgroundColor: AppTheme.primaryGreen,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final breakdown = TripBreakdown.compute(_trip, _expenses);

    return Scaffold(
      appBar: AppBar(
        title: Text(_trip.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit trip details',
            onPressed: _editTrip,
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton(
        onPressed: () => _addOrEditTripExpense(),
        backgroundColor: AppTheme.primaryGreen,
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _buildStatCard(
                    'Trip Total',
                    _formatCurrency(breakdown.totalSpent),
                    AppTheme.primaryBlue,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildStatCard(
                    'Your Share',
                    _formatCurrency(breakdown.yourShare),
                    AppTheme.primaryGreen,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildStatCard(
                    'People',
                    '${_trip.peopleCount}',
                    const Color(0xFF8E24AA),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.getCardColor(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppTheme.primaryGreen.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Split (${_formatCurrency(breakdown.sharedTotal)} ÷ ${_trip.peopleCount}) + Personal (${_formatCurrency(breakdown.personalTotal)}) = ${_formatCurrency(breakdown.yourShare)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  if (breakdown.excludedTotal > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Excluded from split: ${_formatCurrency(breakdown.excludedTotal)}',
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: () => _postShareToMainExpenses(breakdown),
                    icon: const Icon(Icons.post_add_rounded, size: 18),
                    label: Text(
                      _trip.isSettled
                          ? 'Post Another Share to Main Expenses'
                          : 'Post Share to Main Expenses',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Category Breakdown',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            if (breakdown.totalSpent > 0) ...[
              SizedBox(
                height: 170,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    PieChart(
                      PieChartData(
                        sectionsSpace: 0,
                        centerSpaceRadius: 36,
                        sections: breakdown.categoryTotals.entries.map((entry) {
                          final cat = _resolveCategory(entry.key);
                          return PieChartSectionData(
                            color: cat.color,
                            value: entry.value,
                            title:
                                '${((entry.value / breakdown.totalSpent) * 100).toStringAsFixed(0)}%',
                            radius: 44,
                            titleStyle: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatCurrency(breakdown.totalSpent),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Trip Total',
                          style: TextStyle(
                            color: AppTheme.getTextMuted(context),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              ...breakdown.categoryTotals.entries.map((entry) {
                final cat = _resolveCategory(entry.key);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: cat.color,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(cat.icon, size: 13, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          cat.name,
                          style: const TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        _formatCurrency(entry.value),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No trip expenses yet. Tap + to add one.',
                  style: TextStyle(color: AppTheme.getTextMuted(context)),
                ),
              ),
            const SizedBox(height: 20),
            const Text(
              'Trip Transactions',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            ..._expenses.map((item) {
              final cat = _resolveCategory(item.categoryId);
              final modeColor = switch (item.splitMode) {
                TripSplitMode.split => AppTheme.primaryBlue,
                TripSplitMode.personal => AppTheme.primaryGreen,
                TripSplitMode.excluded => AppTheme.getTextMuted(context),
              };
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.getCardColor(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cat.color,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(cat.icon, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  cat.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: modeColor.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  item.splitMode.label,
                                  style: TextStyle(
                                    color: modeColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (item.note.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              item.note,
                              style: TextStyle(
                                color: AppTheme.getTextMuted(context),
                                fontSize: 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          const SizedBox(height: 2),
                          Text(
                            DateFormat('dd-MM-yyyy').format(item.date),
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
                      style: TextStyle(
                        color: item.splitMode == TripSplitMode.excluded
                            ? AppTheme.getTextMuted(context)
                            : AppTheme.primaryGreen,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        decoration: item.splitMode == TripSplitMode.excluded
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: AppTheme.getTextMuted(context),
                      ),
                      tooltip: 'Edit trip expense',
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(),
                      onPressed: () => _addOrEditTripExpense(existing: item),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: AppTheme.primaryRed,
                      ),
                      tooltip: 'Delete trip expense',
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(),
                      onPressed: () => _deleteTripExpense(item),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(String title, String value, Color color) {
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
          Text(
            title,
            style: TextStyle(
              color: AppTheme.getTextMuted(context),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 6),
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
}

class _TripFormDialog extends StatefulWidget {
  final Trip? existing;
  final Future<void> Function(Trip trip) onSaved;

  const _TripFormDialog({this.existing, required this.onSaved});

  @override
  State<_TripFormDialog> createState() => _TripFormDialogState();
}

class _TripFormDialogState extends State<_TripFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _peopleController;
  late DateTime _startDate;
  DateTime? _endDate;
  String? _error;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _peopleController = TextEditingController(
      text: (widget.existing?.peopleCount ?? 2).toString(),
    );
    _startDate = widget.existing?.startDate ?? DateTime.now();
    _endDate = widget.existing?.endDate;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _peopleController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    final people = int.tryParse(_peopleController.text.trim());
    if (name.isEmpty) {
      setState(() => _error = 'Enter a trip name');
      return;
    }
    if (people == null || people < 1) {
      setState(() => _error = 'People count must be at least 1');
      return;
    }

    setState(() {
      _error = null;
      _isSaving = true;
    });

    final trip = Trip(
      id: widget.existing?.id,
      name: name,
      peopleCount: people,
      startDate: _startDate,
      endDate: _endDate,
      isSettled: widget.existing?.isSettled ?? false,
      settledExpenseId: widget.existing?.settledExpenseId,
      createdAt: widget.existing?.createdAt,
    );

    await widget.onSaved(trip);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: Text(widget.existing == null ? 'New Trip' : 'Edit Trip'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              autofocus: widget.existing == null,
              decoration: const InputDecoration(
                labelText: 'Trip Name',
                hintText: 'e.g. Goa 2026',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _peopleController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Number of People',
                hintText: 'e.g. 4',
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _startDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );
                if (picked != null) {
                  setState(() => _startDate = picked);
                }
              },
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Start Date'),
                child: Text(DateFormat('dd MMM yyyy').format(_startDate)),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: AppTheme.primaryRed, fontSize: 12),
              ),
            ],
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
          onPressed: _isSaving ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _TripExpenseDialog extends StatefulWidget {
  final int tripId;
  final List<ExpenseCategory> categories;
  final TripExpense? existing;
  final DateTime defaultDate;
  final Future<void> Function(TripExpense item) onSaved;

  const _TripExpenseDialog({
    required this.tripId,
    required this.categories,
    required this.defaultDate,
    required this.onSaved,
    this.existing,
  });

  @override
  State<_TripExpenseDialog> createState() => _TripExpenseDialogState();
}

class _TripExpenseDialogState extends State<_TripExpenseDialog> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late int? _selectedCategoryId;
  late DateTime _selectedDate;
  late TripSplitMode _splitMode;
  String? _amountError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _amountController = TextEditingController(
      text: existing == null
          ? ''
          : (existing.amount == existing.amount.roundToDouble()
              ? existing.amount.toInt().toString()
              : existing.amount.toString()),
    );
    _noteController = TextEditingController(text: existing?.note ?? '');
    _selectedCategoryId = existing != null &&
            widget.categories.any((c) => c.id == existing.categoryId)
        ? existing.categoryId
        : (widget.categories.isNotEmpty ? widget.categories.first.id : null);
    _selectedDate = existing?.date ?? widget.defaultDate;
    _splitMode = existing?.splitMode ?? TripSplitMode.split;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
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

    final item = TripExpense(
      id: widget.existing?.id,
      tripId: widget.tripId,
      categoryId: _selectedCategoryId!,
      amount: amount,
      date: _selectedDate,
      note: _noteController.text.trim(),
      splitMode: _splitMode,
    );

    await widget.onSaved(item);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final validCats = widget.categories.where((c) => c.id != null).toList();
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: Text(widget.existing == null ? 'Add Trip Expense' : 'Edit Trip Expense'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _amountController,
              autofocus: widget.existing == null,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
                errorText: _amountError,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: validCats.any((c) => c.id == _selectedCategoryId)
                  ? _selectedCategoryId
                  : null,
              decoration: const InputDecoration(labelText: 'Category'),
              dropdownColor: AppTheme.getCardColor(context),
              items: validCats
                  .map(
                    (c) => DropdownMenuItem<int>(
                      value: c.id,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _selectedCategoryId = val);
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
            const SizedBox(height: 14),
            Text(
              'Split Mode',
              style: TextStyle(
                color: AppTheme.getTextMuted(context),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: TripSplitMode.values.map((mode) {
                final selected = _splitMode == mode;
                return ChoiceChip(
                  label: Text(mode.label),
                  selected: selected,
                  onSelected: (_) => setState(() => _splitMode = mode),
                );
              }).toList(),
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
          onPressed: _isSaving ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _PostTripShareDialog extends StatefulWidget {
  final Trip trip;
  final double suggestedAmount;
  final Future<void> Function(double amount, DateTime date, String note) onConfirm;

  const _PostTripShareDialog({
    required this.trip,
    required this.suggestedAmount,
    required this.onConfirm,
  });

  @override
  State<_PostTripShareDialog> createState() => _PostTripShareDialogState();
}

class _PostTripShareDialogState extends State<_PostTripShareDialog> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late DateTime _selectedDate;
  String? _error;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final rounded = widget.suggestedAmount == widget.suggestedAmount.roundToDouble()
        ? widget.suggestedAmount.toInt().toString()
        : widget.suggestedAmount.toStringAsFixed(2);
    _amountController = TextEditingController(text: rounded);
    _noteController = TextEditingController(
      text: '${widget.trip.name} (split ÷ ${widget.trip.peopleCount})',
    );
    _selectedDate = DateTime.now();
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
      title: const Text('Post Share to Expenses'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Amount (Category: Trip)',
                prefixText: '₹ ',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              decoration: const InputDecoration(labelText: 'Note'),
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
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(color: AppTheme.getTextMuted(context)),
          ),
        ),
        ElevatedButton(
          onPressed: _isSaving
              ? null
              : () async {
                  final amount = double.tryParse(_amountController.text.trim());
                  if (amount == null || amount <= 0) {
                    setState(() => _error = 'Enter a valid positive amount');
                    return;
                  }
                  setState(() => _isSaving = true);
                  await widget.onConfirm(
                    amount,
                    _selectedDate,
                    _noteController.text.trim(),
                  );
                  if (context.mounted) Navigator.pop(context);
                },
          child: const Text('Post Expense'),
        ),
      ],
    );
  }
}
