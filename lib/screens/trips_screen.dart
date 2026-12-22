import 'dart:io';
import 'dart:ui' as ui;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../database/db_helper.dart';
import '../models.dart';
import '../services/receipt_storage_service.dart';
import '../services/shortcut_service.dart';
import '../theme.dart';
import '../widgets/expense_editor_dialog.dart';
import '../widgets/interactive_pie_chart.dart';

enum _TripDetailTab { transactions, balances, breakdown }

const Color _tripPendingColor = Color(0xFFF59E0B);

enum _TripChartMode { pie, bar }

String buildTripUpiUri({
  required String upiId,
  required String payeeName,
  required double amount,
  required String tripName,
}) {
  return Uri(
    scheme: 'upi',
    host: 'pay',
    queryParameters: {
      'pa': upiId.trim(),
      'pn': payeeName.trim(),
      'am': amount.toStringAsFixed(2),
      'cu': 'INR',
      'tn': 'PaisaPulse - $tripName',
    },
  ).toString();
}

Future<void> _showReceiptPhotoViewer(
  BuildContext context,
  String storedPath,
) async {
  final file = await ReceiptStorageService.resolveReceiptFile(storedPath);
  if (!context.mounted) return;
  if (file == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Receipt image file was not found on this device.'),
        backgroundColor: AppTheme.primaryRed,
      ),
    );
    return;
  }

  await showDialog(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(16),
      child: Stack(
        children: [
          InteractiveViewer(
            minScale: 0.5,
            maxScale: 4.0,
            child: Center(
              child: Image.file(file, fit: BoxFit.contain),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: CircleAvatar(
              backgroundColor: Colors.black54,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

String _formatTripCurrency(double amount) {
  final format = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹ ',
    decimalDigits: amount == amount.roundToDouble() ? 0 : 2,
  );
  return format.format(amount);
}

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
    final allSettlements = await _dbHelper.readAllTripSettlements();

    final byTrip = <int, List<TripExpense>>{};
    for (final exp in allTripExpenses) {
      byTrip.putIfAbsent(exp.tripId, () => []).add(exp);
    }
    final settlementsByTrip = <int, List<TripSettlementPayment>>{};
    for (final s in allSettlements) {
      settlementsByTrip.putIfAbsent(s.tripId, () => []).add(s);
    }

    final breakdowns = <int, TripBreakdown>{};
    for (final trip in trips) {
      if (trip.id != null) {
        breakdowns[trip.id!] = TripBreakdown.compute(
          trip,
          byTrip[trip.id!] ?? const [],
          settlements: settlementsByTrip[trip.id!] ?? const [],
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _trips = trips;
      _breakdowns = breakdowns;
    });
  }

  Future<void> _showTripEditor({Trip? existing}) async {
    await showDialog(
      context: context,
      builder: (context) => TripFormDialog(
        existing: existing,
        onSaved: (trip) async {
          if (existing == null) {
            await _dbHelper.createTrip(trip);
          } else {
            final renames = _computeParticipantRenames(
              existing.participants,
              trip.participants,
            );
            await _dbHelper.updateTripWithParticipantRenames(trip, renames);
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
    final tripExpenses = await _dbHelper.readTripExpenses(trip.id!);
    for (final exp in tripExpenses) {
      await ReceiptStorageService.deleteReceiptFile(exp.receiptImagePath);
    }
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
          IconButton(
            icon: const Icon(Icons.add_to_home_screen),
            tooltip: 'Pin Trip Expense Shortcut',
            onPressed: () => ShortcutService.pinAddTripExpenseShortcut(context),
          ),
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
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryBlue.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.luggage_rounded,
                        color: AppTheme.primaryBlue,
                        size: 38,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'No trips yet',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Track trip spending separately from your monthly budget and post your split share when ready.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: () => _showTripEditor(),
                      icon: const Icon(Icons.add),
                      label: const Text('Create First Trip'),
                    ),
                  ],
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
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.getCardColor(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.getBorderColor(context)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: (trip.isSettled
                                        ? AppTheme.primaryGreen
                                        : AppTheme.primaryBlue)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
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
                                      ] else if (summary.pendingSharedTotal > 0) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _tripPendingColor
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(20),
                                          ),
                                          child: Text(
                                            'Pending ${_formatTripCurrency(summary.pendingSharedTotal)}',
                                            style: const TextStyle(
                                              color: _tripPendingColor,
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
                            PopupMenuButton<String>(
                              icon: Icon(
                                Icons.more_vert,
                                color: AppTheme.getTextMuted(context),
                                size: 20,
                              ),
                              color: AppTheme.getCardColor(context),
                              onSelected: (action) {
                                if (action == 'edit') {
                                  _showTripEditor(existing: trip);
                                } else if (action == 'delete') {
                                  _deleteTrip(trip);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit Trip'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text(
                                    'Delete Trip',
                                    style: TextStyle(color: AppTheme.primaryRed),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.getBgColor(context),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _buildCardMetric(
                                  context,
                                  'Total (${summary.transactionCount})',
                                  _formatTripCurrency(summary.totalSpent),
                                  AppTheme.getTextMain(context),
                                ),
                              ),
                              Expanded(
                                child: _buildCardMetric(
                                  context,
                                  'Split ÷ ${trip.peopleCount}',
                                  _formatTripCurrency(
                                    summary.sharedTotal / trip.peopleCount,
                                  ),
                                  AppTheme.primaryBlue,
                                ),
                              ),
                              Expanded(
                                child: _buildCardMetric(
                                  context,
                                  'Your Share',
                                  _formatTripCurrency(summary.yourShare),
                                  AppTheme.primaryGreen,
                                  alignEnd: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildCardMetric(
    BuildContext context,
    String label,
    String value,
    Color valueColor, {
    bool alignEnd = false,
  }) {
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppTheme.getTextMuted(context),
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}

Map<String, String> _computeParticipantRenames(
  List<String> previous,
  List<String> next,
) {
  final renames = <String, String>{};
  final nextLower = next.map((e) => e.trim().toLowerCase()).toSet();
  final limit = previous.length < next.length ? previous.length : next.length;
  for (var i = 0; i < limit; i++) {
    final oldName = previous[i];
    final newName = next[i];
    if (oldName != newName && !nextLower.contains(oldName.toLowerCase())) {
      renames[oldName] = newName;
    }
  }
  return renames;
}

class TripDetailScreen extends StatefulWidget {
  final Trip initialTrip;
  final VoidCallback? onMainExpensesChanged;
  final bool openAddExpenseOnStart;

  const TripDetailScreen({
    super.key,
    required this.initialTrip,
    this.onMainExpensesChanged,
    this.openAddExpenseOnStart = false,
  });

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  final _dbHelper = DatabaseHelper.instance;
  late Trip _trip;
  List<TripExpense> _expenses = [];
  List<TripSettlementPayment> _settlements = [];
  List<ExpenseCategory> _categories = [];
  _TripDetailTab _activeTab = _TripDetailTab.transactions;
  _TripChartMode _chartMode = _TripChartMode.pie;
  bool _didOpenInitialExpense = false;

  @override
  void initState() {
    super.initState();
    _trip = widget.initialTrip;
    _loadData().then((_) {
      if (widget.openAddExpenseOnStart && !_didOpenInitialExpense && mounted) {
        _didOpenInitialExpense = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _addOrEditTripExpense();
          }
        });
      }
    });
  }

  Future<void> _loadData() async {
    final trips = await _dbHelper.readAllTrips();
    final updatedTrip = trips.where((t) => t.id == _trip.id).firstOrNull;
    final expenses = _trip.id != null
        ? await _dbHelper.readTripExpenses(_trip.id!)
        : <TripExpense>[];
    final settlements = _trip.id != null
        ? await _dbHelper.readTripSettlements(_trip.id!)
        : <TripSettlementPayment>[];
    final categories = await _dbHelper.readAllCategories();

    if (!mounted) return;
    setState(() {
      if (updatedTrip != null) {
        _trip = updatedTrip;
      }
      _expenses = expenses;
      _settlements = settlements;
      _categories = categories;
    });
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

  Future<void> _updatePeopleCount(int delta) async {
    final next = (_trip.peopleCount + delta).clamp(1, 999);
    if (next == _trip.peopleCount) return;
    final updated = _trip.copyWith(peopleCount: next);
    setState(() => _trip = updated);
    await _dbHelper.updateTrip(updated);
  }

  Future<void> _editTrip() async {
    final previous = _trip;
    await showDialog(
      context: context,
      builder: (context) => TripFormDialog(
        existing: previous,
        onSaved: (updated) async {
          final renames = _computeParticipantRenames(
            previous.participants,
            updated.participants,
          );
          await _dbHelper.updateTripWithParticipantRenames(updated, renames);
          await _loadData();
        },
      ),
    );
  }

  Future<void> _manageParticipants() async {
    final previous = _trip;
    await showDialog(
      context: context,
      builder: (context) => _TripMembersDialog(
        participants: previous.participants,
        participantShares: previous.participantShares,
        participantUpiIds: previous.participantUpiIds,
        onSaved: (nextParticipants, nextShares, nextUpiIds) async {
          final totalShares = nextParticipants.fold<int>(
            0,
            (sum, m) => sum + (nextShares[m] ?? 1),
          );
          final updated = previous.copyWith(
            peopleCount: totalShares,
            participants: nextParticipants,
            participantShares: nextShares,
            participantUpiIds: nextUpiIds,
          );
          final renames = _computeParticipantRenames(
            previous.participants,
            updated.participants,
          );
          await _dbHelper.updateTripWithParticipantRenames(updated, renames);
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
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: _TripExpenseDialog(
          tripId: _trip.id!,
          categories: cats,
          participants: _trip.participants,
          selfName: _trip.selfName,
          existing: existing,
          defaultDate: _trip.startDate,
          onSaved: (item) async {
            if (existing == null) {
              await _dbHelper.createTripExpense(item);
            } else {
              await _dbHelper.updateTripExpense(item);
              if (existing.receiptImagePath != null &&
                  existing.receiptImagePath != item.receiptImagePath) {
                await ReceiptStorageService.deleteReceiptFile(
                  existing.receiptImagePath,
                );
              }
            }
            await _loadData();
          },
        ),
      ),
    );
  }

  Future<void> _cycleSplitMode(TripExpense item) async {
    const order = TripSplitMode.values;
    final nextMode = order[(order.indexOf(item.splitMode) + 1) % order.length];
    final updated = item.copyWith(
      splitMode: nextMode,
      paidBy: nextMode == TripSplitMode.personal ? _trip.selfName : item.paidBy,
      isSettled: nextMode == TripSplitMode.split ? item.isSettled : false,
    );
    await _dbHelper.updateTripExpense(updated);
    await _loadData();
  }

  Future<void> _toggleSettled(TripExpense item) async {
    if (item.splitMode != TripSplitMode.split) return;
    final updated = item.copyWith(isSettled: !item.isSettled);
    await _dbHelper.updateTripExpense(updated);
    await _loadData();
  }

  Future<void> _markAllPendingSettled() async {
    if (_trip.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.getCardColor(context),
        title: const Text('Mark All Pending Settled'),
        content: const Text(
          'Mark every unsettled split expense in this trip as settled? The amounts will remain in your trip total.',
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
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Mark All Settled'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _dbHelper.markAllPendingTripExpensesSettled(_trip.id!);
    await _loadData();
  }

  Future<void> _deleteTripExpense(TripExpense item) async {
    if (item.id == null) return;
    await ReceiptStorageService.deleteReceiptFile(item.receiptImagePath);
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
                'Added ${_formatTripCurrency(amount)} to Expenses under "Trip"',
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
    final breakdown = TripBreakdown.compute(
      _trip,
      _expenses,
      settlements: _settlements,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(_trip.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_to_home_screen),
            tooltip: 'Pin Shortcut for This Trip',
            onPressed: () => ShortcutService.pinAddTripExpenseShortcut(
              context,
              tripId: _trip.id,
              tripName: _trip.name,
            ),
          ),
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
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 92),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeroSummaryCard(breakdown),
            const SizedBox(height: 16),
            _buildTabSwitch(),
            const SizedBox(height: 14),
            if (_activeTab == _TripDetailTab.transactions)
              _buildTransactionsSection()
            else if (_activeTab == _TripDetailTab.balances)
              _buildBalancesSection(breakdown)
            else
              _buildBreakdownSection(breakdown),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroSummaryCard(TripBreakdown breakdown) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppTheme.primaryGreen.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your Share',
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatTripCurrency(breakdown.yourShare),
                      style: const TextStyle(
                        color: AppTheme.primaryGreen,
                        fontWeight: FontWeight.bold,
                        fontSize: 24,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.getBgColor(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove, size: 16),
                      tooltip: 'Decrease people',
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(4),
                      constraints: const BoxConstraints(),
                      onPressed: _trip.peopleCount > 1
                          ? () => _updatePeopleCount(-1)
                          : null,
                    ),
                    InkWell(
                      onTap: _manageParticipants,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          '${_trip.peopleCount} ${_trip.peopleCount == 1 ? 'person' : 'people'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add, size: 16),
                      tooltip: 'Increase people',
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(4),
                      constraints: const BoxConstraints(),
                      onPressed: () => _updatePeopleCount(1),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _buildChip(
                'Total: ${_formatTripCurrency(breakdown.totalSpent)}',
                AppTheme.getTextMain(context),
              ),
              _buildChip(
                'Split: ${_formatTripCurrency(breakdown.sharedTotal)} ÷ ${_trip.peopleCount}',
                AppTheme.primaryBlue,
              ),
              if (breakdown.pendingSharedTotal > 0)
                _buildChip(
                  'Pending: ${_formatTripCurrency(breakdown.pendingSharedTotal)}',
                  _tripPendingColor,
                )
              else if (breakdown.sharedTotal > 0)
                _buildChip(
                  'Splits Settled',
                  AppTheme.primaryGreen,
                ),
              if (breakdown.personalTotal > 0)
                _buildChip(
                  'Personal: ${_formatTripCurrency(breakdown.personalTotal)}',
                  AppTheme.primaryGreen,
                ),
              if (breakdown.excludedTotal > 0)
                _buildChip(
                  'Excluded: ${_formatTripCurrency(breakdown.excludedTotal)}',
                  AppTheme.getTextMuted(context),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _postShareToMainExpenses(breakdown),
              icon: const Icon(Icons.post_add_rounded, size: 18),
              label: Text(
                _trip.isSettled
                    ? 'Post Another Share to Main Expenses'
                    : 'Post Share to Main Expenses',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppTheme.getBgColor(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildTabSwitch() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Row(
        children: [
          _buildSegmentItem(
            label: 'Transactions (${_expenses.length})',
            icon: Icons.receipt_long_rounded,
            selected: _activeTab == _TripDetailTab.transactions,
            onTap: () =>
                setState(() => _activeTab = _TripDetailTab.transactions),
          ),
          _buildSegmentItem(
            label: 'Balances',
            icon: Icons.swap_horiz_rounded,
            selected: _activeTab == _TripDetailTab.balances,
            onTap: () => setState(() => _activeTab = _TripDetailTab.balances),
          ),
          _buildSegmentItem(
            label: 'Breakdown',
            icon: Icons.pie_chart_outline_rounded,
            selected: _activeTab == _TripDetailTab.breakdown,
            onTap: () => setState(() => _activeTab = _TripDetailTab.breakdown),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentItem({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            color: selected
                ? AppTheme.primaryGreen.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected
                    ? AppTheme.primaryGreen
                    : AppTheme.getTextMuted(context),
              ),
              const SizedBox(width: 4),
              Flexible(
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTransactionsSection() {
    if (_expenses.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.getCardColor(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.getBorderColor(context)),
        ),
        child: Column(
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 32,
              color: AppTheme.getTextMuted(context),
            ),
            const SizedBox(height: 8),
            Text(
              'No trip expenses yet. Tap + to add one.',
              style: TextStyle(color: AppTheme.getTextMuted(context)),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Tap card to edit, tap split tag to switch mode, or tap Pending/Settled.',
            style: TextStyle(
              color: AppTheme.getTextMuted(context),
              fontSize: 11,
            ),
          ),
        ),
        ..._expenses.map((item) {
          final cat = _resolveCategory(item.categoryId);
          final modeColor = switch (item.splitMode) {
            TripSplitMode.split => AppTheme.primaryBlue,
            TripSplitMode.personal => AppTheme.primaryGreen,
            TripSplitMode.excluded => AppTheme.getTextMuted(context),
          };
          final shortLabel = switch (item.splitMode) {
            TripSplitMode.split => 'Split',
            TripSplitMode.personal => '100% Mine',
            TripSplitMode.excluded => 'Excluded',
          };
          final dateStr = DateFormat('dd MMM yyyy').format(item.date);
          final metaLabel = item.splitMode == TripSplitMode.personal
              ? '$dateStr · ${_trip.selfName}'
              : '$dateStr · Paid by ${item.paidBy}';

          return SwipeToEditTile(
            dismissKey: ValueKey('trip_exp_${item.id ?? item.date.microsecondsSinceEpoch}'),
            margin: const EdgeInsets.only(bottom: 10),
            onEdit: () => _addOrEditTripExpense(existing: item),
            child: InkWell(
              onTap: () => _addOrEditTripExpense(existing: item),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                decoration: BoxDecoration(
                  color: AppTheme.getCardColor(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      decoration: BoxDecoration(
                        color: cat.color,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(12),
                          bottomLeft: Radius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      margin: const EdgeInsets.symmetric(vertical: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cat.color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(cat.icon, color: cat.color, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              cat.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                              overflow: TextOverflow.ellipsis,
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
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    metaLabel,
                                    style: TextStyle(
                                      color: AppTheme.getTextMuted(context),
                                      fontSize: 11,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (item.receiptImagePath != null) ...[
                                  const SizedBox(width: 6),
                                  InkWell(
                                    onTap: () => _showReceiptPhotoViewer(
                                      context,
                                      item.receiptImagePath!,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryBlue
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.receipt_long_outlined,
                                            size: 11,
                                            color: AppTheme.primaryBlue,
                                          ),
                                          SizedBox(width: 3),
                                          Text(
                                            'Receipt',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color: AppTheme.primaryBlue,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _formatTripCurrency(item.amount),
                            style: TextStyle(
                              color: item.splitMode == TripSplitMode.excluded
                                  ? AppTheme.getTextMuted(context)
                                  : AppTheme.primaryGreen,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              decoration:
                                  item.splitMode == TripSplitMode.excluded
                                      ? TextDecoration.lineThrough
                                      : null,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () => _cycleSplitMode(item),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: modeColor.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    shortLabel,
                                    style: TextStyle(
                                      color: modeColor,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              if (item.splitMode == TripSplitMode.split) ...[
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: () => _toggleSettled(item),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (item.isSettled
                                              ? AppTheme.primaryGreen
                                              : _tripPendingColor)
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      item.isSettled ? 'Settled' : 'Pending',
                                      style: TextStyle(
                                        color: item.isSettled
                                            ? AppTheme.primaryGreen
                                            : _tripPendingColor,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close,
                        size: 18,
                        color: AppTheme.primaryRed,
                      ),
                      tooltip: 'Delete trip expense',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _deleteTripExpense(item),
                    ),
                  ],
                ),
              ),
            ),
          ),
          );
        }),
      ],
    );
  }

  Widget _buildBalancesSection(TripBreakdown breakdown) {
    final maxPaid = breakdown.participantSummaries.fold<double>(
      0,
      (prev, s) => s.totalPaidAll > prev ? s.totalPaidAll : prev,
    );
    String countLabel(int count) => '$count ${count == 1 ? 'item' : 'items'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.getCardColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.getBorderColor(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Running Totals & Pending',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  TextButton.icon(
                    onPressed: _manageParticipants,
                    icon: const Icon(Icons.group_outlined, size: 16),
                    label: const Text('Members', style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildBalanceStatTile(
                      label: 'Trip Total',
                      value: _formatTripCurrency(breakdown.totalSpent),
                      subtitle: countLabel(breakdown.transactionCount),
                      color: AppTheme.getTextMain(context),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildBalanceStatTile(
                      label: 'Settled Split',
                      value: _formatTripCurrency(breakdown.settledSharedTotal),
                      subtitle: countLabel(breakdown.settledSplitCount),
                      color: AppTheme.primaryGreen,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildBalanceStatTile(
                      label: 'Pending Pool',
                      value: _formatTripCurrency(breakdown.pendingSharedTotal),
                      subtitle: countLabel(breakdown.pendingSplitCount),
                      color: _tripPendingColor,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.getCardColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.getBorderColor(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Who Paid How Much',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                'Includes settled & pending payments; net status is for pending splits.',
                style: TextStyle(
                  color: AppTheme.getTextMuted(context),
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 12),
              ...breakdown.participantSummaries.map((member) {
                final progress =
                    maxPaid > 0 ? (member.totalPaidAll / maxPaid).clamp(0.0, 1.0) : 0.0;
                final String netText;
                final Color netColor;
                if (breakdown.pendingSharedTotal <= 0) {
                  netText = 'Settled up';
                  netColor = AppTheme.primaryGreen;
                } else if (member.netPendingBalance > 0.005) {
                  netText =
                      'Gets ${_formatTripCurrency(member.netPendingBalance)}';
                  netColor = AppTheme.primaryGreen;
                } else if (member.netPendingBalance < -0.005) {
                  netText =
                      'Owes ${_formatTripCurrency(-member.netPendingBalance)}';
                  netColor = _tripPendingColor;
                } else {
                  netText = 'Settled up';
                  netColor = AppTheme.getTextMuted(context);
                }

                final parts = <String>[];
                if (member.paidSharedPending > 0) {
                  parts.add(
                    'Pending: ${_formatTripCurrency(member.paidSharedPending)}',
                  );
                }
                if (member.paidSharedSettled > 0) {
                  parts.add(
                    'Settled: ${_formatTripCurrency(member.paidSharedSettled)}',
                  );
                }
                if (member.paidPersonal > 0) {
                  parts.add(
                    'Personal: ${_formatTripCurrency(member.paidPersonal)}',
                  );
                }
                final subText =
                    parts.isEmpty ? 'No payments yet' : parts.join(' · ');

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.getBgColor(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.getBorderColor(context)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 15,
                            backgroundColor:
                                AppTheme.primaryBlue.withValues(alpha: 0.16),
                            child: Text(
                              member.name[0].toUpperCase(),
                              style: const TextStyle(
                                color: AppTheme.primaryBlue,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        member.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (member.isSelf) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppTheme.primaryGreen
                                              .withValues(alpha: 0.15),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: const Text(
                                          'You',
                                          style: TextStyle(
                                            color: AppTheme.primaryGreen,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (member.shareCount > 1) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppTheme.primaryBlue
                                              .withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'Covers ${member.shareCount}',
                                          style: const TextStyle(
                                            color: AppTheme.primaryBlue,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subText,
                                  style: TextStyle(
                                    color: AppTheme.getTextMuted(context),
                                    fontSize: 11,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                _formatTripCurrency(member.totalPaidAll),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: netColor.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  netText,
                                  style: TextStyle(
                                    color: netColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (maxPaid > 0) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 5,
                            backgroundColor: AppTheme.getCardColor(context),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              member.isSelf
                                  ? AppTheme.primaryGreen
                                  : AppTheme.primaryBlue,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.getCardColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.getBorderColor(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Pending Settlements',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  if (breakdown.pendingSplitCount > 0)
                    TextButton.icon(
                      onPressed: _markAllPendingSettled,
                      icon: const Icon(
                        Icons.done_all_rounded,
                        size: 16,
                        color: AppTheme.primaryGreen,
                      ),
                      label: const Text(
                        'Settle All',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.primaryGreen,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Calculated only from unsettled Split expenses. Tap a transfer for UPI QR.',
                style: TextStyle(
                  color: AppTheme.getTextMuted(context),
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 12),
              if (breakdown.pendingSharedTotal <= 0)
                Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      color: AppTheme.primaryGreen,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        breakdown.sharedTotal > 0
                            ? 'All split expenses are marked settled.'
                            : 'No pending split expenses yet.',
                        style: TextStyle(
                          color: AppTheme.getTextMuted(context),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                )
              else if (breakdown.pendingTransfers.isEmpty)
                Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      color: AppTheme.primaryGreen,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        breakdown.recordedSettlements.isNotEmpty
                            ? 'All pending settlements are cleared.'
                            : 'Everyone has paid their exact share.',
                        style: TextStyle(
                          color: AppTheme.getTextMuted(context),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                )
              else
                ...breakdown.pendingTransfers.map(
                  (t) {
                    final hasUpi = (_trip.upiIdFor(t.to) ?? '').isNotEmpty;
                    return InkWell(
                      onTap: () => _showPaymentQrDialog(t),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.getBgColor(context),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.getBorderColor(context),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      t.from,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Padding(
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 6),
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 15,
                                      color: AppTheme.getTextMuted(context),
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      t.to,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                        color: AppTheme.primaryGreen,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _formatTripCurrency(t.amount),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: _tripPendingColor,
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: () => _markTransferSettled(t),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryGreen
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Mark Paid',
                                  style: TextStyle(
                                    color: AppTheme.primaryGreen,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: (hasUpi
                                        ? AppTheme.primaryGreen
                                        : AppTheme.primaryBlue)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(
                                Icons.qr_code_2_rounded,
                                size: 17,
                                color: hasUpi
                                    ? AppTheme.primaryGreen
                                    : AppTheme.primaryBlue,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        if (breakdown.recordedSettlements.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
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
                    const Icon(
                      Icons.task_alt_rounded,
                      color: AppTheme.primaryGreen,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Recorded Settlements (${breakdown.recordedSettlements.length})',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...breakdown.recordedSettlements.map(
                  (s) => Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.getBgColor(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.getBorderColor(context),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${s.fromMember} → ${s.toMember}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                'Paid on ${DateFormat('dd MMM yyyy').format(s.date)}',
                                style: TextStyle(
                                  color: AppTheme.getTextMuted(context),
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          _formatTripCurrency(s.amount),
                          style: const TextStyle(
                            color: AppTheme.primaryGreen,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (s.id != null)
                          IconButton(
                            icon: const Icon(
                              Icons.undo_rounded,
                              size: 17,
                              color: AppTheme.primaryRed,
                            ),
                            tooltip: 'Undo settlement',
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(),
                            onPressed: () => _deleteRecordedSettlement(s),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _markTransferSettled(TripSettlementTransfer transfer) async {
    if (_trip.id == null) return;
    await _dbHelper.createTripSettlement(
      TripSettlementPayment(
        tripId: _trip.id!,
        fromMember: transfer.from,
        toMember: transfer.to,
        amount: transfer.amount,
        date: DateTime.now(),
      ),
    );
    await _loadData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Settled ${transfer.from} → ${transfer.to} (${_formatTripCurrency(transfer.amount)})',
        ),
        backgroundColor: AppTheme.primaryGreen,
      ),
    );
  }

  Future<void> _deleteRecordedSettlement(TripSettlementPayment payment) async {
    if (payment.id == null) return;
    await _dbHelper.deleteTripSettlement(payment.id!);
    await _loadData();
  }

  Future<void> _showPaymentQrDialog(TripSettlementTransfer transfer) async {
    var currentUpi = _trip.upiIdFor(transfer.to) ?? '';
    if (currentUpi.isEmpty) {
      final entered = await _promptUpiIdForMember(transfer.to, currentUpi);
      if (entered == null || entered.isEmpty || !mounted) return;
      currentUpi = entered;
    }

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => _TripPaymentQrDialog(
        trip: _trip,
        transfer: transfer,
        initialUpiId: currentUpi,
        onMarkSettled: () => _markTransferSettled(transfer),
        onEditUpiId: (nextUpi) async {
          final updatedMap = Map<String, String>.from(_trip.participantUpiIds);
          if (nextUpi.trim().isEmpty) {
            updatedMap.remove(transfer.to);
          } else {
            updatedMap[transfer.to] = nextUpi.trim();
          }
          final updatedTrip = _trip.copyWith(participantUpiIds: updatedMap);
          await _dbHelper.updateTrip(updatedTrip);
          await _loadData();
        },
      ),
    );
  }

  Future<String?> _promptUpiIdForMember(
    String memberName,
    String initialUpi,
  ) async {
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => _UpiIdPromptDialog(
        title: 'UPI ID for $memberName',
        subtitle:
            'Add $memberName\'s UPI ID so PaisaPulse can generate a scannable payment QR.',
        initialUpi: initialUpi,
        confirmLabel: 'Save & Show QR',
      ),
    );
    if (result == null || result.isEmpty) return null;
    final updatedMap = Map<String, String>.from(_trip.participantUpiIds)
      ..[memberName] = result;
    await _dbHelper.updateTrip(_trip.copyWith(participantUpiIds: updatedMap));
    await _loadData();
    return result;
  }

  Widget _buildBalanceStatTile({
    required String label,
    required String value,
    required String subtitle,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.getBgColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: AppTheme.getTextMuted(context),
              fontSize: 10,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              color: AppTheme.getTextMuted(context),
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownSection(TripBreakdown breakdown) {
    if (breakdown.totalSpent <= 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Add trip expenses to see the category breakdown.',
            style: TextStyle(color: AppTheme.getTextMuted(context)),
          ),
        ),
      );
    }

    final sortedEntries = breakdown.categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Category Breakdown',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: AppTheme.getBgColor(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildChartToggleChip(
                      'Pie',
                      Icons.pie_chart_outline,
                      _chartMode == _TripChartMode.pie,
                      () => setState(() => _chartMode = _TripChartMode.pie),
                    ),
                    _buildChartToggleChip(
                      'Bar',
                      Icons.bar_chart_rounded,
                      _chartMode == _TripChartMode.bar,
                      () => setState(() => _chartMode = _TripChartMode.bar),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_chartMode == _TripChartMode.pie)
            InteractivePieChart(
              height: 195,
              centerSpaceRadius: 40,
              sectionRadius: 46,
              centerTopText: _formatTripCurrency(breakdown.totalSpent),
              centerBottomText: 'Trip Total',
              slices: sortedEntries.map((entry) {
                final cat = _resolveCategory(entry.key);
                final pct = breakdown.totalSpent > 0
                    ? ((entry.value / breakdown.totalSpent) * 100)
                        .toStringAsFixed(0)
                    : '0';
                return InteractivePieSlice(
                  label: cat.name,
                  value: entry.value,
                  color: cat.color,
                  formattedAmount: _formatTripCurrency(entry.value),
                  percentageLabel: '$pct%',
                );
              }).toList(),
            )
          else
            SizedBox(
              height: 190,
              child: BarChart(
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: sortedEntries.first.value * 1.2,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: AppTheme.getBorderColor(context),
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 44,
                        getTitlesWidget: (value, meta) {
                          if (value == meta.max) return const SizedBox.shrink();
                          final label = value >= 1000
                              ? '₹${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 1)}k'
                              : '₹${value.toInt()}';
                          return SideTitleWidget(
                            meta: meta,
                            child: Text(
                              label,
                              style: TextStyle(
                                color: AppTheme.getTextMuted(context),
                                fontSize: 10,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 26,
                        getTitlesWidget: (value, meta) {
                          final idx = value.toInt();
                          if (idx < 0 || idx >= sortedEntries.length) {
                            return const SizedBox.shrink();
                          }
                          final name =
                              _resolveCategory(sortedEntries[idx].key).name;
                          final short = name.length > 7
                              ? '${name.substring(0, 6)}…'
                              : name;
                          return SideTitleWidget(
                            meta: meta,
                            space: 5,
                            child: Text(
                              short,
                              style: TextStyle(
                                color: AppTheme.getTextMuted(context),
                                fontSize: 10,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: sortedEntries.asMap().entries.map((entry) {
                    final cat = _resolveCategory(entry.value.key);
                    return BarChartGroupData(
                      x: entry.key,
                      barRods: [
                        BarChartRodData(
                          toY: entry.value.value,
                          color: cat.color,
                          width: sortedEntries.length > 6 ? 14 : 22,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
          const SizedBox(height: 16),
          ...sortedEntries.map((entry) {
            final cat = _resolveCategory(entry.key);
            final pct = (entry.value / breakdown.totalSpent) * 100;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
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
                  Expanded(
                    child: Text(
                      cat.name,
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    _formatTripCurrency(entry.value),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '(${pct.toStringAsFixed(1)}%)',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppTheme.getTextMuted(context),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildChartToggleChip(
    String label,
    IconData icon,
    bool selected,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.primaryGreen.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected
                  ? AppTheme.primaryGreen
                  : AppTheme.getTextMuted(context),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                color: selected
                    ? AppTheme.primaryGreen
                    : AppTheme.getTextMuted(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TripFormDialog extends StatefulWidget {
  final Trip? existing;
  final Future<void> Function(Trip trip) onSaved;

  const TripFormDialog({super.key, this.existing, required this.onSaved});

  @override
  State<TripFormDialog> createState() => _TripFormDialogState();
}

class _TripFormDialogState extends State<TripFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _peopleController;
  late List<String> _participants;
  late Map<String, int> _participantShares;
  late Map<String, String> _participantUpiIds;
  late DateTime _startDate;
  DateTime? _endDate;
  String? _error;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final initialCount = widget.existing?.peopleCount ?? 2;
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _peopleController = TextEditingController(
      text: initialCount.toString(),
    );
    _participants = List<String>.from(
      widget.existing?.participants ??
          Trip.normalizeParticipants(null, initialCount),
    );
    _participantShares = {
      for (final m in _participants) m: widget.existing?.sharesFor(m) ?? 1,
    };
    _participantUpiIds = {
      for (final m in _participants)
        if ((widget.existing?.upiIdFor(m) ?? '').isNotEmpty)
          m: widget.existing!.upiIdFor(m)!,
    };
    _startDate = widget.existing?.startDate ?? DateTime.now();
    _endDate = widget.existing?.endDate;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _peopleController.dispose();
    super.dispose();
  }

  void _syncParticipantsForCount(int count) {
    final normalized = Trip(
      name: _nameController.text.trim().isEmpty
          ? 'Trip'
          : _nameController.text.trim(),
      peopleCount: count,
      participants: _participants,
      participantShares: _participantShares,
      participantUpiIds: _participantUpiIds,
      startDate: _startDate,
    );
    setState(() {
      _participants = List<String>.from(normalized.participants);
      _participantShares = {
        for (final m in _participants) m: normalized.sharesFor(m),
      };
      _participantUpiIds = Map<String, String>.from(normalized.participantUpiIds);
    });
  }

  Future<void> _renameMemberAt(int index) async {
    final oldName = _participants[index];
    final otherNamesLower = {
      for (var i = 0; i < _participants.length; i++)
        if (i != index) _participants[i].trim().toLowerCase(),
    };
    final result = await showDialog<({String name, int shares, String upiId})>(
      context: context,
      builder: (ctx) => _TripMemberEditDialog(
        isSelf: index == 0,
        initialName: oldName,
        initialUpiId: _participantUpiIds[oldName] ?? '',
        initialShares: _participantShares[oldName] ?? 1,
        otherNamesLower: otherNamesLower,
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _participants[index] = result.name;
        _participantShares.remove(oldName);
        _participantShares[result.name] = result.shares;
        _participantUpiIds.remove(oldName);
        if (result.upiId.isNotEmpty) {
          _participantUpiIds[result.name] = result.upiId;
        }
        final totalShares = _participants.fold<int>(
          0,
          (sum, m) => sum + (_participantShares[m] ?? 1),
        );
        _peopleController.text = totalShares.toString();
      });
    }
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
      participants: _participants,
      participantShares: _participantShares,
      participantUpiIds: _participantUpiIds,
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
          crossAxisAlignment: CrossAxisAlignment.start,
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
              onChanged: (raw) {
                final parsed = int.tryParse(raw.trim());
                if (parsed != null && parsed >= 1 && parsed <= 50) {
                  _syncParticipantsForCount(parsed);
                }
              },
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
            const SizedBox(height: 12),
            Text(
              'Members (tap to rename or cover 2+)',
              style: TextStyle(
                color: AppTheme.getTextMuted(context),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _participants.asMap().entries.map((entry) {
                final shares = _participantShares[entry.value] ?? 1;
                final labelText =
                    shares > 1 ? '${entry.value} (${shares}x)' : entry.value;
                return ActionChip(
                  label: Text(
                    labelText,
                    style: const TextStyle(fontSize: 12),
                  ),
                  avatar: Icon(
                    entry.key == 0 ? Icons.person : Icons.edit_outlined,
                    size: 14,
                    color: AppTheme.primaryGreen,
                  ),
                  backgroundColor: AppTheme.getBgColor(context),
                  side: BorderSide(color: AppTheme.getBorderColor(context)),
                  onPressed: () => _renameMemberAt(entry.key),
                );
              }).toList(),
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

class _TripMembersDialog extends StatefulWidget {
  final List<String> participants;
  final Map<String, int> participantShares;
  final Map<String, String> participantUpiIds;
  final Future<void> Function(
    List<String> updated,
    Map<String, int> updatedShares,
    Map<String, String> updatedUpiIds,
  ) onSaved;

  const _TripMembersDialog({
    required this.participants,
    required this.participantShares,
    required this.participantUpiIds,
    required this.onSaved,
  });

  @override
  State<_TripMembersDialog> createState() => _TripMembersDialogState();
}

class _TripMembersDialogState extends State<_TripMembersDialog> {
  late final List<TextEditingController> _controllers;
  late final List<TextEditingController> _upiControllers;
  final List<TextEditingController> _retiredControllers = [];
  late final List<int> _shares;
  String? _error;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _controllers = widget.participants
        .map((name) => TextEditingController(text: name))
        .toList();
    _upiControllers = widget.participants
        .map((name) => TextEditingController(text: widget.participantUpiIds[name] ?? ''))
        .toList();
    _shares = widget.participants
        .map((name) => widget.participantShares[name] ?? 1)
        .toList();
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final c in _upiControllers) {
      c.dispose();
    }
    for (final c in _retiredControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _addMember() {
    final existingLower =
        _controllers.map((c) => c.text.trim().toLowerCase()).toSet();
    var idx = _controllers.length + 1;
    var candidate = 'Person $idx';
    while (existingLower.contains(candidate.toLowerCase())) {
      idx++;
      candidate = 'Person $idx';
    }
    setState(() {
      _controllers.add(TextEditingController(text: candidate));
      _upiControllers.add(TextEditingController());
      _shares.add(1);
    });
  }

  void _removeMember(int index) {
    if (_controllers.length <= 1 || index == 0) return;
    setState(() {
      final removed = _controllers.removeAt(index);
      final removedUpi = _upiControllers.removeAt(index);
      _shares.removeAt(index);
      _retiredControllers.addAll([removed, removedUpi]);
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final names = _controllers.map((c) => c.text.trim()).toList();
    if (names.any((n) => n.isEmpty)) {
      setState(() => _error = 'Member names cannot be empty');
      return;
    }
    final seen = <String>{};
    for (final n in names) {
      if (!seen.add(n.toLowerCase())) {
        setState(() => _error = 'Duplicate name: $n');
        return;
      }
    }
    final nextShares = <String, int>{
      for (var i = 0; i < names.length; i++) names[i]: _shares[i],
    };
    final nextUpiIds = <String, String>{};
    for (var i = 0; i < names.length; i++) {
      final upi = _upiControllers[i].text.trim();
      if (upi.isNotEmpty) {
        nextUpiIds[names[i]] = upi;
      }
    }
    setState(() {
      _error = null;
      _isSaving = true;
    });
    await widget.onSaved(names, nextShares, nextUpiIds);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final totalShares = _shares.fold<int>(0, (a, b) => a + b);
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: const Text('Trip Members'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Adjust 1x/2x if one person covers extra shares. Add optional UPI ID for settlement QRs.',
              style: TextStyle(
                color: AppTheme.getTextMuted(context),
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 10),
            ..._controllers.asMap().entries.map((entry) {
              final idx = entry.key;
              final weight = _shares[idx];
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: entry.value,
                            decoration: InputDecoration(
                              labelText:
                                  idx == 0 ? 'You (Member 1)' : 'Member ${idx + 1}',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.getBgColor(context),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: weight > 1
                                  ? AppTheme.primaryBlue
                                  : AppTheme.getBorderColor(context),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove, size: 14),
                                tooltip: 'Decrease shares',
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.all(2),
                                constraints: const BoxConstraints(),
                                onPressed: weight > 1
                                    ? () => setState(() => _shares[idx]--)
                                    : null,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Text(
                                  '${weight}x',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: weight > 1
                                        ? AppTheme.primaryBlue
                                        : AppTheme.getTextMain(context),
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add, size: 14),
                                tooltip: 'Increase shares',
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.all(2),
                                constraints: const BoxConstraints(),
                                onPressed: weight < 20
                                    ? () => setState(() => _shares[idx]++)
                                    : null,
                              ),
                            ],
                          ),
                        ),
                        if (idx > 0 && _controllers.length > 1)
                          IconButton(
                            icon: const Icon(
                              Icons.remove_circle_outline,
                              color: AppTheme.primaryRed,
                              size: 20,
                            ),
                            tooltip: 'Remove member',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _removeMember(idx),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _upiControllers[idx],
                      keyboardType: TextInputType.emailAddress,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'UPI ID (Optional)',
                        hintText: 'name@bank',
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              );
            }),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: _addMember,
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('Add Member'),
                ),
                Text(
                  '$totalShares ${totalShares == 1 ? 'share' : 'shares'} total',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.getTextMuted(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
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
  final List<String> participants;
  final String selfName;
  final TripExpense? existing;
  final DateTime defaultDate;
  final Future<void> Function(TripExpense item) onSaved;

  const _TripExpenseDialog({
    required this.tripId,
    required this.categories,
    required this.participants,
    required this.selfName,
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
  late String _paidBy;
  late bool _isSettled;
  String? _receiptImagePath;
  bool _isPickingReceipt = false;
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
    _paidBy = _splitMode == TripSplitMode.personal
        ? widget.selfName
        : (existing?.paidBy ?? widget.selfName);
    _isSettled = existing?.isSettled ?? false;
    _receiptImagePath = existing?.receiptImagePath;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickReceipt(ImageSource source) async {
    if (_isPickingReceipt) return;
    setState(() => _isPickingReceipt = true);
    try {
      final savedPath = await ReceiptStorageService.pickAndSaveReceipt(source);
      if (!mounted) return;
      if (savedPath != null) {
        setState(() => _receiptImagePath = savedPath);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not pick receipt image on this device.'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isPickingReceipt = false);
      }
    }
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
      paidBy: _splitMode == TripSplitMode.personal ? widget.selfName : _paidBy,
      isSettled: _splitMode == TripSplitMode.split ? _isSettled : false,
      receiptImagePath: _receiptImagePath,
    );

    await widget.onSaved(item);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final validCats = widget.categories.where((c) => c.id != null).toList();
    final maxDialogHeight =
        (MediaQuery.of(context).size.height -
                MediaQuery.of(context).viewInsets.bottom -
                32)
            .clamp(240.0, 720.0);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxDialogHeight),
      child: Container(
        color: AppTheme.getCardColor(context),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.existing == null
                      ? 'Add Trip Expense'
                      : 'Edit Trip Expense',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: AppTheme.getTextMuted(context)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _amountController,
                      autofocus: widget.existing == null,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryGreen,
                      ),
                      decoration: InputDecoration(
                        hintText: '0.00',
                        prefixText: '₹ ',
                        prefixStyle: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.primaryGreen,
                        ),
                        errorText: _amountError,
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      initialValue:
                          validCats.any((c) => c.id == _selectedCategoryId)
                              ? _selectedCategoryId
                              : null,
                      decoration: const InputDecoration(labelText: 'Category'),
                      dropdownColor: AppTheme.getCardColor(context),
                      items: validCats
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
                        if (val != null) {
                          setState(() => _selectedCategoryId = val);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _noteController,
                      decoration:
                          const InputDecoration(labelText: 'Note (Optional)'),
                    ),
                    const SizedBox(height: 10),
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
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              DateFormat('dd MMM yyyy').format(_selectedDate),
                            ),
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
                    Text(
                      'Split Mode',
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppTheme.getBgColor(context),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppTheme.getBorderColor(context),
                        ),
                      ),
                      child: Row(
                        children: TripSplitMode.values.map((mode) {
                          final selected = _splitMode == mode;
                          return Expanded(
                            child: InkWell(
                              onTap: () => setState(() {
                                _splitMode = mode;
                                if (mode == TripSplitMode.personal) {
                                  _paidBy = widget.selfName;
                                }
                              }),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                  horizontal: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppTheme.primaryGreen
                                          .withValues(alpha: 0.18)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  mode.label,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    color: selected
                                        ? AppTheme.primaryGreen
                                        : AppTheme.getTextMuted(context),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_splitMode == TripSplitMode.personal)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.getBgColor(context),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.getBorderColor(context),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.person_outline,
                              size: 16,
                              color: AppTheme.primaryGreen,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Personal expense assigned to ${widget.selfName}',
                                style: TextStyle(
                                  color: AppTheme.getTextMuted(context),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      Text(
                        'Paid by',
                        style: TextStyle(
                          color: AppTheme.getTextMuted(context),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Builder(
                        builder: (context) {
                          final payers = <String>[
                            ...widget.participants,
                            if (!widget.participants.any(
                              (p) => p.toLowerCase() == _paidBy.toLowerCase(),
                            ))
                              _paidBy,
                          ];
                          return Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: payers.map((member) {
                              final isSelected =
                                  member.toLowerCase() == _paidBy.toLowerCase();
                              return InkWell(
                                onTap: () => setState(() => _paidBy = member),
                                borderRadius: BorderRadius.circular(20),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? AppTheme.primaryBlue
                                            .withValues(alpha: 0.18)
                                        : AppTheme.getBgColor(context),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: isSelected
                                          ? AppTheme.primaryBlue
                                          : AppTheme.getBorderColor(context),
                                    ),
                                  ),
                                  child: Text(
                                    member,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                      color: isSelected
                                          ? AppTheme.primaryBlue
                                          : AppTheme.getTextMain(context),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                      if (_splitMode == TripSplitMode.split) ...[
                        const SizedBox(height: 10),
                        InkWell(
                          onTap: () =>
                              setState(() => _isSettled = !_isSettled),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.getBgColor(context),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _isSettled
                                    ? AppTheme.primaryGreen
                                        .withValues(alpha: 0.6)
                                    : AppTheme.getBorderColor(context),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Already settled',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        'Keep in trip total, exclude from pending balances',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: AppTheme.getTextMuted(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: _isSettled,
                                  activeThumbColor: AppTheme.primaryGreen,
                                  onChanged: (val) =>
                                      setState(() => _isSettled = val),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Bill / Receipt Photo (Optional)',
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_receiptImagePath != null &&
                        _receiptImagePath!.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.getBgColor(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.primaryBlue.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            InkWell(
                              onTap: () => _showReceiptPhotoViewer(
                                context,
                                _receiptImagePath!,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: FutureBuilder<File?>(
                                    future: ReceiptStorageService
                                        .resolveReceiptFile(_receiptImagePath),
                                    builder: (context, snapshot) {
                                      final file = snapshot.data;
                                      if (file == null) {
                                        return Container(
                                          color: AppTheme.getCardColor(context),
                                          child: const Icon(
                                            Icons.receipt_long_outlined,
                                            color: AppTheme.primaryBlue,
                                          ),
                                        );
                                      }
                                      return Image.file(
                                        file,
                                        fit: BoxFit.cover,
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Receipt attached',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    'Tap thumbnail to preview',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: AppTheme.primaryBlue,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                                color: AppTheme.primaryBlue,
                              ),
                              tooltip: 'Replace photo',
                              visualDensity: VisualDensity.compact,
                              onPressed: _isPickingReceipt
                                  ? null
                                  : () => _pickReceipt(ImageSource.gallery),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: AppTheme.primaryRed,
                              ),
                              tooltip: 'Remove photo',
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  setState(() => _receiptImagePath = null),
                            ),
                          ],
                        ),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isPickingReceipt
                                  ? null
                                  : () => _pickReceipt(ImageSource.camera),
                              icon: const Icon(Icons.camera_alt_outlined, size: 16),
                              label: const Text(
                                'Camera',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isPickingReceipt
                                  ? null
                                  : () => _pickReceipt(ImageSource.gallery),
                              icon: const Icon(Icons.photo_library_outlined, size: 16),
                              label: const Text(
                                'Gallery',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TripPaymentQrDialog extends StatefulWidget {
  final Trip trip;
  final TripSettlementTransfer transfer;
  final String initialUpiId;
  final Future<void> Function(String nextUpi) onEditUpiId;
  final Future<void> Function()? onMarkSettled;

  const _TripPaymentQrDialog({
    required this.trip,
    required this.transfer,
    required this.initialUpiId,
    required this.onEditUpiId,
    this.onMarkSettled,
  });

  @override
  State<_TripPaymentQrDialog> createState() => _TripPaymentQrDialogState();
}

class _TripPaymentQrDialogState extends State<_TripPaymentQrDialog> {
  final GlobalKey _qrCardKey = GlobalKey();
  late String _upiId;
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    _upiId = widget.initialUpiId;
  }

  Future<void> _editUpi() async {
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => _UpiIdPromptDialog(
        title: 'Edit ${widget.transfer.to}\'s UPI ID',
        initialUpi: _upiId,
        confirmLabel: 'Save',
      ),
    );
    if (updated == null || updated.isEmpty) return;
    await widget.onEditUpiId(updated);
    if (!mounted) return;
    setState(() => _upiId = updated);
  }

  Future<void> _shareQrImage() async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    try {
      final boundary = _qrCardKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/paisapulse_qr_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text:
              '${widget.transfer.from} owes ${widget.transfer.to} ${_formatTripCurrency(widget.transfer.amount)} for ${widget.trip.name} (UPI: $_upiId)',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to share QR code.'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final upiUri = buildTripUpiUri(
      upiId: _upiId,
      payeeName: widget.transfer.to,
      amount: widget.transfer.amount,
      tripName: widget.trip.name,
    );

    return Dialog(
      backgroundColor: AppTheme.getCardColor(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                key: _qrCardKey,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Pay ${widget.transfer.to}',
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'From ${widget.transfer.from} • ${widget.trip.name}',
                        style: const TextStyle(
                          color: Colors.black54,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _formatTripCurrency(widget.transfer.amount),
                        style: const TextStyle(
                          color: AppTheme.primaryGreen,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: 190,
                        height: 190,
                        child: QrImageView(
                          data: upiUri,
                          version: QrVersions.auto,
                          size: 190,
                          backgroundColor: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _upiId,
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _upiId));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('UPI ID copied to clipboard'),
                          backgroundColor: AppTheme.primaryGreen,
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy UPI', style: TextStyle(fontSize: 12)),
                  ),
                  TextButton.icon(
                    onPressed: _editUpi,
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit', style: TextStyle(fontSize: 12)),
                  ),
                  ElevatedButton.icon(
                    onPressed: _isSharing ? null : _shareQrImage,
                    icon: const Icon(Icons.share_outlined, size: 16),
                    label: const Text('Share QR', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (widget.onMarkSettled != null)
                    TextButton.icon(
                      onPressed: () async {
                        Navigator.pop(context);
                        await widget.onMarkSettled!();
                      },
                      icon: const Icon(
                        Icons.check_circle_outline,
                        size: 16,
                        color: AppTheme.primaryGreen,
                      ),
                      label: const Text(
                        'Mark Settled',
                        style: TextStyle(
                          color: AppTheme.primaryGreen,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      'Close',
                      style: TextStyle(color: AppTheme.getTextMuted(context)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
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

class _UpiIdPromptDialog extends StatefulWidget {
  final String title;
  final String? subtitle;
  final String initialUpi;
  final String confirmLabel;

  const _UpiIdPromptDialog({
    required this.title,
    required this.initialUpi,
    required this.confirmLabel,
    this.subtitle,
  });

  @override
  State<_UpiIdPromptDialog> createState() => _UpiIdPromptDialogState();
}

class _UpiIdPromptDialogState extends State<_UpiIdPromptDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialUpi);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final val = _controller.text.trim();
    if (!val.contains('@') || val.length < 4) {
      setState(() => _error = 'Enter a valid UPI ID (e.g. name@bank)');
      return;
    }
    Navigator.pop(context, val);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.subtitle != null) ...[
            Text(
              widget.subtitle!,
              style: TextStyle(
                color: AppTheme.getTextMuted(context),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'UPI ID',
              hintText: 'e.g. rahul@okaxis',
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(color: AppTheme.getTextMuted(context)),
          ),
        ),
        ElevatedButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _TripMemberEditDialog extends StatefulWidget {
  final bool isSelf;
  final String initialName;
  final String initialUpiId;
  final int initialShares;
  final Set<String> otherNamesLower;

  const _TripMemberEditDialog({
    required this.isSelf,
    required this.initialName,
    required this.initialUpiId,
    required this.initialShares,
    required this.otherNamesLower,
  });

  @override
  State<_TripMemberEditDialog> createState() => _TripMemberEditDialogState();
}

class _TripMemberEditDialogState extends State<_TripMemberEditDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _upiController;
  late int _shareCount;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _upiController = TextEditingController(text: widget.initialUpiId);
    _shareCount = widget.initialShares;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _upiController.dispose();
    super.dispose();
  }

  void _submit() {
    final val = _nameController.text.trim();
    if (val.isEmpty) {
      setState(() => _error = 'Enter a name');
      return;
    }
    if (widget.otherNamesLower.contains(val.toLowerCase())) {
      setState(() => _error = 'Name already exists');
      return;
    }
    Navigator.pop(
      context,
      (name: val, shares: _shareCount, upiId: _upiController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.getCardColor(context),
      title: Text(widget.isSelf ? 'Edit Yourself' : 'Edit Member'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Member Name',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _upiController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'UPI ID (Optional)',
                hintText: 'e.g. name@okaxis',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Covers people',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Share weight in group split',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.getTextMuted(context),
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.getBgColor(context),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.getBorderColor(context)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove, size: 16),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(4),
                        constraints: const BoxConstraints(),
                        onPressed: _shareCount > 1
                            ? () => setState(() => _shareCount--)
                            : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          '${_shareCount}x',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add, size: 16),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(4),
                        constraints: const BoxConstraints(),
                        onPressed: _shareCount < 20
                            ? () => setState(() => _shareCount++)
                            : null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(color: AppTheme.getTextMuted(context)),
          ),
        ),
        ElevatedButton(
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
