import 'dart:convert';

import 'package:flutter/material.dart';

class ExpenseCategory {
  static const List<IconData> availableIcons = [
    // Food & Dining
    Icons.restaurant,
    Icons.local_drink,
    Icons.local_cafe,
    Icons.fastfood,
    Icons.bakery_dining,
    Icons.local_bar,
    Icons.sports_bar,
    Icons.smoking_rooms,
    // Groceries & Shopping
    Icons.shopping_cart,
    Icons.shopping_bag,
    Icons.storefront,
    Icons.checkroom,
    Icons.devices,
    Icons.local_offer,
    // Bills & Utilities
    Icons.bolt,
    Icons.water_drop,
    Icons.wifi,
    Icons.phone_android,
    Icons.receipt_long,
    Icons.subscriptions,
    // Transport & Fuel
    Icons.directions_transit,
    Icons.directions_car,
    Icons.two_wheeler,
    Icons.local_gas_station,
    Icons.local_taxi,
    Icons.train,
    Icons.flight,
    // Home & Family
    Icons.home,
    Icons.cleaning_services,
    Icons.build,
    Icons.handyman,
    Icons.child_care,
    Icons.pets,
    Icons.celebration,
    // Health & Wellness
    Icons.favorite,
    Icons.local_hospital,
    Icons.medication,
    Icons.fitness_center,
    Icons.spa,
    // Education & Work
    Icons.menu_book,
    Icons.school,
    Icons.work,
    Icons.laptop_mac,
    // Leisure & Travel
    Icons.tv,
    Icons.movie,
    Icons.music_note,
    Icons.sports_esports,
    Icons.hotel,
    // Finance & Other
    Icons.account_balance_wallet,
    Icons.credit_card,
    Icons.currency_rupee,
    Icons.payments,
    Icons.savings,
    Icons.trending_up,
    Icons.card_giftcard,
    Icons.volunteer_activism,
    Icons.more_horiz,
  ];

  static final Map<int, IconData> _iconByCodePoint = {
    for (final icon in availableIcons) icon.codePoint: icon,
    Icons.error.codePoint: Icons.error,
    Icons.category.codePoint: Icons.category,
  };

  final int? id;
  final String name;
  final int colorValue;
  final int iconCodePoint;
  final String? iconFontFamily;
  final double? monthlyBudget;

  ExpenseCategory({
    this.id,
    required this.name,
    required this.colorValue,
    required this.iconCodePoint,
    this.iconFontFamily,
    this.monthlyBudget,
  });

  Color get color => Color(colorValue);
  IconData get icon => _iconByCodePoint[iconCodePoint] ?? Icons.category;

  ExpenseCategory copyWith({
    int? id,
    String? name,
    int? colorValue,
    int? iconCodePoint,
    String? iconFontFamily,
    double? monthlyBudget,
    bool clearMonthlyBudget = false,
  }) {
    return ExpenseCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
      iconCodePoint: iconCodePoint ?? this.iconCodePoint,
      iconFontFamily: iconFontFamily ?? this.iconFontFamily,
      monthlyBudget:
          clearMonthlyBudget ? null : (monthlyBudget ?? this.monthlyBudget),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'colorValue': colorValue,
      'iconCodePoint': iconCodePoint,
      'iconFontFamily': iconFontFamily,
      'monthlyBudget': monthlyBudget,
    };
  }

  factory ExpenseCategory.fromMap(Map<String, dynamic> map) {
    return ExpenseCategory(
      id: map['id'],
      name: map['name'],
      colorValue: map['colorValue'],
      iconCodePoint: map['iconCodePoint'],
      iconFontFamily: map['iconFontFamily'],
      monthlyBudget: (map['monthlyBudget'] as num?)?.toDouble(),
    );
  }
}

class ReportSummary {
  final int? id;
  final String periodKey;
  final String fileName;
  final DateTime exportedAt;
  final double totalAmount;
  final int transactionCount;
  final bool isAutoMonthly;

  const ReportSummary({
    this.id,
    required this.periodKey,
    required this.fileName,
    required this.exportedAt,
    required this.totalAmount,
    required this.transactionCount,
    this.isAutoMonthly = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'periodKey': periodKey,
      'fileName': fileName,
      'exportedAt': exportedAt.toIso8601String(),
      'totalAmount': totalAmount,
      'transactionCount': transactionCount,
      'isAutoMonthly': isAutoMonthly ? 1 : 0,
    };
  }

  factory ReportSummary.fromMap(Map<String, dynamic> map) {
    return ReportSummary(
      id: map['id'] as int?,
      periodKey: map['periodKey'] as String,
      fileName: map['fileName'] as String,
      exportedAt: DateTime.parse(map['exportedAt'] as String),
      totalAmount: (map['totalAmount'] as num).toDouble(),
      transactionCount: map['transactionCount'] as int,
      isAutoMonthly: (map['isAutoMonthly'] as int? ?? 0) == 1,
    );
  }
}

class CategoryReportStat {
  final int? id;
  final int summaryId;
  final int? categoryId;
  final String categoryName;
  final double totalAmount;
  final int transactionCount;
  final double avgAmount;
  final double? budgetAmount;

  const CategoryReportStat({
    this.id,
    required this.summaryId,
    this.categoryId,
    required this.categoryName,
    required this.totalAmount,
    required this.transactionCount,
    required this.avgAmount,
    this.budgetAmount,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'summaryId': summaryId,
      'categoryId': categoryId,
      'categoryName': categoryName,
      'totalAmount': totalAmount,
      'transactionCount': transactionCount,
      'avgAmount': avgAmount,
      'budgetAmount': budgetAmount,
    };
  }

  factory CategoryReportStat.fromMap(Map<String, dynamic> map) {
    return CategoryReportStat(
      id: map['id'] as int?,
      summaryId: map['summaryId'] as int,
      categoryId: map['categoryId'] as int?,
      categoryName: map['categoryName'] as String,
      totalAmount: (map['totalAmount'] as num).toDouble(),
      transactionCount: map['transactionCount'] as int,
      avgAmount: (map['avgAmount'] as num).toDouble(),
      budgetAmount: (map['budgetAmount'] as num?)?.toDouble(),
    );
  }
}

class CategoryBudgetSuggestion {
  final ExpenseCategory category;
  final double suggestedBudget;
  final double historicalAvgMonthlySpend;
  final double? lastMonthSpend;
  final int monthsCount;

  const CategoryBudgetSuggestion({
    required this.category,
    required this.suggestedBudget,
    required this.historicalAvgMonthlySpend,
    required this.lastMonthSpend,
    required this.monthsCount,
  });
}

class ExpenseItem {
  final int? id;
  final int categoryId;
  final double amount;
  final DateTime date;
  final String note;

  // Transient field for UI convenience
  ExpenseCategory? category;

  ExpenseItem({
    this.id,
    required this.categoryId,
    required this.amount,
    required this.date,
    required this.note,
    this.category,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'categoryId': categoryId,
      'amount': amount,
      'date': date.toIso8601String(),
      'note': note,
    };
  }

  factory ExpenseItem.fromMap(Map<String, dynamic> map) {
    return ExpenseItem(
      id: map['id'],
      categoryId: map['categoryId'],
      amount: map['amount'],
      date: DateTime.parse(map['date']),
      note: map['note'],
    );
  }
}

enum TripSplitMode {
  split,
  personal,
  excluded;

  String get label => switch (this) {
        TripSplitMode.split => 'Split',
        TripSplitMode.personal => 'Personal (100%)',
        TripSplitMode.excluded => 'Excluded',
      };

  static TripSplitMode fromName(String? raw) {
    return TripSplitMode.values.firstWhere(
      (mode) => mode.name == raw,
      orElse: () => TripSplitMode.split,
    );
  }
}

class Trip {
  static const String selfParticipant = 'Me';

  final int? id;
  final String name;
  final int peopleCount;
  final List<String> participants;
  final DateTime startDate;
  final DateTime? endDate;
  final bool isSettled;
  final int? settledExpenseId;
  final DateTime createdAt;

  Trip({
    this.id,
    required this.name,
    required int peopleCount,
    List<String>? participants,
    required this.startDate,
    this.endDate,
    this.isSettled = false,
    this.settledExpenseId,
    DateTime? createdAt,
  }) : peopleCount = peopleCount.clamp(1, 999),
       participants = normalizeParticipants(
         participants,
         peopleCount.clamp(1, 999),
       ),
       createdAt = createdAt ?? DateTime.now();

  String get selfName =>
      participants.isNotEmpty ? participants.first : selfParticipant;

  static List<String> normalizeParticipants(List<String>? raw, int count) {
    final target = count.clamp(1, 999);
    final cleaned = <String>[];
    final seen = <String>{};

    if (raw != null) {
      for (final entry in raw) {
        final trimmed = entry.trim();
        if (trimmed.isEmpty) continue;
        final key = trimmed.toLowerCase();
        if (seen.add(key)) {
          cleaned.add(trimmed);
        }
        if (cleaned.length == target) break;
      }
    }

    if (cleaned.isEmpty) {
      cleaned.add(selfParticipant);
      seen.add(selfParticipant.toLowerCase());
    }

    var nextIndex = 2;
    while (cleaned.length < target) {
      final candidate = 'Person $nextIndex';
      nextIndex++;
      if (seen.add(candidate.toLowerCase())) {
        cleaned.add(candidate);
      }
    }

    return List.unmodifiable(cleaned);
  }

  Trip copyWith({
    int? id,
    String? name,
    int? peopleCount,
    List<String>? participants,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEndDate = false,
    bool? isSettled,
    int? settledExpenseId,
    bool clearSettledExpenseId = false,
    DateTime? createdAt,
  }) {
    final nextCount =
        (peopleCount ?? participants?.length ?? this.peopleCount).clamp(1, 999);
    final nextParticipants = normalizeParticipants(
      participants ?? this.participants,
      nextCount,
    );
    return Trip(
      id: id ?? this.id,
      name: name ?? this.name,
      peopleCount: nextCount,
      participants: nextParticipants,
      startDate: startDate ?? this.startDate,
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      isSettled: isSettled ?? this.isSettled,
      settledExpenseId: clearSettledExpenseId
          ? null
          : (settledExpenseId ?? this.settledExpenseId),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'peopleCount': peopleCount,
      'participants': jsonEncode(participants),
      'startDate': startDate.toIso8601String(),
      'endDate': endDate?.toIso8601String(),
      'isSettled': isSettled ? 1 : 0,
      'settledExpenseId': settledExpenseId,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory Trip.fromMap(Map<String, dynamic> map) {
    final people = (map['peopleCount'] as int? ?? 1).clamp(1, 999);
    List<String>? parsedParticipants;
    final rawParticipants = map['participants'];
    if (rawParticipants is String && rawParticipants.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawParticipants);
        if (decoded is List) {
          parsedParticipants = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    } else if (rawParticipants is List) {
      parsedParticipants = rawParticipants.map((e) => e.toString()).toList();
    }

    return Trip(
      id: map['id'] as int?,
      name: map['name'] as String,
      peopleCount: people,
      participants: parsedParticipants,
      startDate: DateTime.parse(map['startDate'] as String),
      endDate: map['endDate'] != null
          ? DateTime.parse(map['endDate'] as String)
          : null,
      isSettled: (map['isSettled'] as int? ?? 0) == 1,
      settledExpenseId: map['settledExpenseId'] as int?,
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'] as String)
          : DateTime.now(),
    );
  }
}

class TripExpense {
  final int? id;
  final int tripId;
  final int categoryId;
  final double amount;
  final DateTime date;
  final String note;
  final TripSplitMode splitMode;
  final String paidBy;
  final bool isSettled;

  ExpenseCategory? category;

  TripExpense({
    this.id,
    required this.tripId,
    required this.categoryId,
    required this.amount,
    required this.date,
    required this.note,
    this.splitMode = TripSplitMode.split,
    String paidBy = Trip.selfParticipant,
    this.isSettled = false,
    this.category,
  }) : paidBy = paidBy.trim().isNotEmpty ? paidBy.trim() : Trip.selfParticipant;

  TripExpense copyWith({
    int? id,
    int? tripId,
    int? categoryId,
    double? amount,
    DateTime? date,
    String? note,
    TripSplitMode? splitMode,
    String? paidBy,
    bool? isSettled,
    ExpenseCategory? category,
  }) {
    return TripExpense(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      categoryId: categoryId ?? this.categoryId,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      note: note ?? this.note,
      splitMode: splitMode ?? this.splitMode,
      paidBy: paidBy ?? this.paidBy,
      isSettled: isSettled ?? this.isSettled,
      category: category ?? this.category,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'tripId': tripId,
      'categoryId': categoryId,
      'amount': amount,
      'date': date.toIso8601String(),
      'note': note,
      'splitMode': splitMode.name,
      'paidBy': paidBy,
      'isSettled': isSettled ? 1 : 0,
    };
  }

  factory TripExpense.fromMap(Map<String, dynamic> map) {
    final rawPaidBy = (map['paidBy'] as String?)?.trim();
    final rawSettled = map['isSettled'];
    final settled = rawSettled is bool
        ? rawSettled
        : ((rawSettled as num? ?? 0).toInt() == 1);

    return TripExpense(
      id: map['id'] as int?,
      tripId: map['tripId'] as int,
      categoryId: map['categoryId'] as int,
      amount: (map['amount'] as num).toDouble(),
      date: DateTime.parse(map['date'] as String),
      note: (map['note'] as String?) ?? '',
      splitMode: TripSplitMode.fromName(map['splitMode'] as String?),
      paidBy: (rawPaidBy != null && rawPaidBy.isNotEmpty)
          ? rawPaidBy
          : Trip.selfParticipant,
      isSettled: settled,
    );
  }
}

class TripParticipantSummary {
  final String name;
  final bool isSelf;
  final double paidSharedSettled;
  final double paidSharedPending;
  final double paidPersonal;
  final double pendingShareOwed;
  final double netPendingBalance;

  const TripParticipantSummary({
    required this.name,
    required this.isSelf,
    required this.paidSharedSettled,
    required this.paidSharedPending,
    required this.paidPersonal,
    required this.pendingShareOwed,
    required this.netPendingBalance,
  });

  double get totalPaidShared => paidSharedSettled + paidSharedPending;
  double get totalPaidAll => totalPaidShared + paidPersonal;
}

class TripSettlementTransfer {
  final String from;
  final String to;
  final double amount;

  const TripSettlementTransfer({
    required this.from,
    required this.to,
    required this.amount,
  });
}

class TripBreakdown {
  final double totalSpent;
  final double sharedTotal;
  final double pendingSharedTotal;
  final double settledSharedTotal;
  final double personalTotal;
  final double excludedTotal;
  final double yourShare;
  final Map<int, double> categoryTotals;
  final int transactionCount;
  final int pendingSplitCount;
  final int settledSplitCount;
  final List<TripParticipantSummary> participantSummaries;
  final List<TripSettlementTransfer> pendingTransfers;

  const TripBreakdown({
    required this.totalSpent,
    required this.sharedTotal,
    required this.pendingSharedTotal,
    required this.settledSharedTotal,
    required this.personalTotal,
    required this.excludedTotal,
    required this.yourShare,
    required this.categoryTotals,
    required this.transactionCount,
    required this.pendingSplitCount,
    required this.settledSplitCount,
    required this.participantSummaries,
    required this.pendingTransfers,
  });

  factory TripBreakdown.compute(Trip trip, List<TripExpense> items) {
    final activeMembers = trip.participants;
    final people = activeMembers.length;
    final selfName = trip.selfName;

    final orderedMembers = List<String>.from(activeMembers);
    final canonicalMemberByKey = <String, String>{
      for (final m in activeMembers) m.trim().toLowerCase(): m,
    };
    final activeKeys = Set<String>.from(canonicalMemberByKey.keys);

    String resolveMember(String rawName) {
      final cleaned = rawName.trim().isNotEmpty ? rawName.trim() : selfName;
      final key = cleaned.toLowerCase();
      final existing = canonicalMemberByKey[key];
      if (existing != null) return existing;
      canonicalMemberByKey[key] = cleaned;
      orderedMembers.add(cleaned);
      return cleaned;
    }

    double shared = 0;
    double pendingShared = 0;
    double settledShared = 0;
    double personal = 0;
    double excluded = 0;
    int pendingCount = 0;
    int settledCount = 0;
    final byCategory = <int, double>{};
    final paidSettledBy = <String, double>{};
    final paidPendingBy = <String, double>{};
    final paidPersonalBy = <String, double>{};

    for (final item in items) {
      byCategory[item.categoryId] =
          (byCategory[item.categoryId] ?? 0) + item.amount;
      switch (item.splitMode) {
        case TripSplitMode.split:
          shared += item.amount;
          final payer = resolveMember(item.paidBy);
          if (item.isSettled) {
            settledShared += item.amount;
            settledCount++;
            paidSettledBy[payer] = (paidSettledBy[payer] ?? 0) + item.amount;
          } else {
            pendingShared += item.amount;
            pendingCount++;
            paidPendingBy[payer] = (paidPendingBy[payer] ?? 0) + item.amount;
          }
        case TripSplitMode.personal:
          personal += item.amount;
          paidPersonalBy[selfName] =
              (paidPersonalBy[selfName] ?? 0) + item.amount;
        case TripSplitMode.excluded:
          excluded += item.amount;
      }
    }

    final pendingPerPerson = people > 0 ? pendingShared / people : 0.0;
    final summaries = <TripParticipantSummary>[];
    final creditors = <MapEntry<String, double>>[];
    final debtors = <MapEntry<String, double>>[];

    for (final member in orderedMembers) {
      final isActive = activeKeys.contains(member.toLowerCase());
      final paidSettled = paidSettledBy[member] ?? 0.0;
      final paidPend = paidPendingBy[member] ?? 0.0;
      final paidPers = paidPersonalBy[member] ?? 0.0;
      final shareOwed = isActive ? pendingPerPerson : 0.0;
      final net = paidPend - shareOwed;

      summaries.add(
        TripParticipantSummary(
          name: member,
          isSelf: member == selfName,
          paidSharedSettled: paidSettled,
          paidSharedPending: paidPend,
          paidPersonal: paidPers,
          pendingShareOwed: shareOwed,
          netPendingBalance: net,
        ),
      );

      if (net > 0.005) {
        creditors.add(MapEntry(member, net));
      } else if (net < -0.005) {
        debtors.add(MapEntry(member, -net));
      }
    }

    creditors.sort((a, b) => b.value.compareTo(a.value));
    debtors.sort((a, b) => b.value.compareTo(a.value));

    final transfers = <TripSettlementTransfer>[];
    var ci = 0;
    var di = 0;
    var credRemaining = creditors.isNotEmpty ? creditors[0].value : 0.0;
    var debtRemaining = debtors.isNotEmpty ? debtors[0].value : 0.0;

    while (ci < creditors.length && di < debtors.length) {
      final rawTransfer =
          credRemaining < debtRemaining ? credRemaining : debtRemaining;
      final rounded = (rawTransfer * 100).round() / 100;
      if (rounded >= 0.01) {
        transfers.add(
          TripSettlementTransfer(
            from: debtors[di].key,
            to: creditors[ci].key,
            amount: rounded,
          ),
        );
      }
      credRemaining -= rawTransfer;
      debtRemaining -= rawTransfer;
      if (credRemaining <= 0.005) {
        ci++;
        if (ci < creditors.length) credRemaining = creditors[ci].value;
      }
      if (debtRemaining <= 0.005) {
        di++;
        if (di < debtors.length) debtRemaining = debtors[di].value;
      }
    }

    final share = (shared / people) + personal;
    return TripBreakdown(
      totalSpent: shared + personal + excluded,
      sharedTotal: shared,
      pendingSharedTotal: pendingShared,
      settledSharedTotal: settledShared,
      personalTotal: personal,
      excludedTotal: excluded,
      yourShare: share,
      categoryTotals: byCategory,
      transactionCount: items.length,
      pendingSplitCount: pendingCount,
      settledSplitCount: settledCount,
      participantSummaries: List.unmodifiable(summaries),
      pendingTransfers: List.unmodifiable(transfers),
    );
  }
}
