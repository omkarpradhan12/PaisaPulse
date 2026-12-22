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
  final bool isCreditCard;
  final int billingDay;

  ExpenseCategory({
    this.id,
    required this.name,
    required this.colorValue,
    required this.iconCodePoint,
    this.iconFontFamily,
    this.monthlyBudget,
    this.isCreditCard = false,
    int billingDay = 1,
  }) : billingDay = billingDay.clamp(1, 28);

  Color get color => Color(colorValue);
  IconData get icon => _iconByCodePoint[iconCodePoint] ?? Icons.category;

  /// Computes the target billing cycle month (`yyyy-MM`) for a transaction date.
  /// With default `billingDay = 1`, all current-month transactions pool into next month.
  static String billingMonthKeyFor(DateTime txDate, {int billingDay = 1}) {
    final safeDay = billingDay.clamp(1, 28);
    final dueMonth = txDate.day >= safeDay
        ? DateTime(txDate.year, txDate.month + 1, 1)
        : DateTime(txDate.year, txDate.month, 1);
    return '${dueMonth.year}-${dueMonth.month.toString().padLeft(2, '0')}';
  }

  ExpenseCategory copyWith({
    int? id,
    String? name,
    int? colorValue,
    int? iconCodePoint,
    String? iconFontFamily,
    double? monthlyBudget,
    bool clearMonthlyBudget = false,
    bool? isCreditCard,
    int? billingDay,
  }) {
    return ExpenseCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
      iconCodePoint: iconCodePoint ?? this.iconCodePoint,
      iconFontFamily: iconFontFamily ?? this.iconFontFamily,
      monthlyBudget:
          clearMonthlyBudget ? null : (monthlyBudget ?? this.monthlyBudget),
      isCreditCard: isCreditCard ?? this.isCreditCard,
      billingDay: billingDay ?? this.billingDay,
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
      'isCreditCard': isCreditCard ? 1 : 0,
      'billingDay': billingDay,
    };
  }

  factory ExpenseCategory.fromMap(Map<String, dynamic> map) {
    final rawCc = map['isCreditCard'];
    final isCc = rawCc is bool ? rawCc : ((rawCc as num? ?? 0).toInt() == 1);
    return ExpenseCategory(
      id: map['id'],
      name: map['name'],
      colorValue: map['colorValue'],
      iconCodePoint: map['iconCodePoint'],
      iconFontFamily: map['iconFontFamily'],
      monthlyBudget: (map['monthlyBudget'] as num?)?.toDouble(),
      isCreditCard: isCc,
      billingDay: (map['billingDay'] as num?)?.toInt() ?? 1,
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

class MonthlyIncome {
  final String monthKey;
  final double amount;
  final DateTime updatedAt;

  const MonthlyIncome({
    required this.monthKey,
    required this.amount,
    required this.updatedAt,
  });

  MonthlyIncome copyWith({
    String? monthKey,
    double? amount,
    DateTime? updatedAt,
  }) {
    return MonthlyIncome(
      monthKey: monthKey ?? this.monthKey,
      amount: amount ?? this.amount,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'monthKey': monthKey,
      'amount': amount,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory MonthlyIncome.fromMap(Map<String, dynamic> map) {
    return MonthlyIncome(
      monthKey: map['monthKey'] as String,
      amount: (map['amount'] as num).toDouble(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'] as String)
          : DateTime.now(),
    );
  }
}

class CreditCardExpense {
  final int? id;
  final int categoryId;
  final double amount;
  final DateTime date;
  final String note;
  final String billingMonthKey;
  final bool isPaid;
  final int? paidExpenseId;
  final DateTime? paidAt;

  CreditCardExpense({
    this.id,
    required this.categoryId,
    required this.amount,
    required this.date,
    required this.note,
    required this.billingMonthKey,
    this.isPaid = false,
    this.paidExpenseId,
    this.paidAt,
  });

  CreditCardExpense copyWith({
    int? id,
    int? categoryId,
    double? amount,
    DateTime? date,
    String? note,
    String? billingMonthKey,
    bool? isPaid,
    int? paidExpenseId,
    bool clearPaidInfo = false,
    DateTime? paidAt,
  }) {
    return CreditCardExpense(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      note: note ?? this.note,
      billingMonthKey: billingMonthKey ?? this.billingMonthKey,
      isPaid: isPaid ?? this.isPaid,
      paidExpenseId:
          clearPaidInfo ? null : (paidExpenseId ?? this.paidExpenseId),
      paidAt: clearPaidInfo ? null : (paidAt ?? this.paidAt),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'categoryId': categoryId,
      'amount': amount,
      'date': date.toIso8601String(),
      'note': note,
      'billingMonthKey': billingMonthKey,
      'isPaid': isPaid ? 1 : 0,
      'paidExpenseId': paidExpenseId,
      'paidAt': paidAt?.toIso8601String(),
    };
  }

  factory CreditCardExpense.fromMap(Map<String, dynamic> map) {
    final rawPaid = map['isPaid'];
    final paid = rawPaid is bool
        ? rawPaid
        : ((rawPaid as num? ?? 0).toInt() == 1);
    return CreditCardExpense(
      id: map['id'] as int?,
      categoryId: map['categoryId'] as int,
      amount: (map['amount'] as num).toDouble(),
      date: DateTime.parse(map['date'] as String),
      note: (map['note'] as String?) ?? '',
      billingMonthKey: map['billingMonthKey'] as String,
      isPaid: paid,
      paidExpenseId: map['paidExpenseId'] as int?,
      paidAt: map['paidAt'] != null
          ? DateTime.parse(map['paidAt'] as String)
          : null,
    );
  }
}

class CreditCardBillSummary {
  final ExpenseCategory category;
  final String billingMonthKey;
  final List<CreditCardExpense> items;
  final double totalAmount;
  final bool isDueNow;

  const CreditCardBillSummary({
    required this.category,
    required this.billingMonthKey,
    required this.items,
    required this.totalAmount,
    required this.isDueNow,
  });

  static List<CreditCardBillSummary> buildUnpaidSummaries(
    List<ExpenseCategory> categories,
    List<CreditCardExpense> allItems, {
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final currentMonthKey =
        '${ref.year}-${ref.month.toString().padLeft(2, '0')}';
    final catById = {
      for (final c in categories)
        if (c.id != null) c.id!: c,
    };

    final grouped = <String, List<CreditCardExpense>>{};
    for (final item in allItems) {
      if (item.isPaid) continue;
      if (!catById.containsKey(item.categoryId)) continue;
      final key = '${item.categoryId}|${item.billingMonthKey}';
      grouped.putIfAbsent(key, () => []).add(item);
    }

    final result = <CreditCardBillSummary>[];
    for (final entry in grouped.entries) {
      final list = List<CreditCardExpense>.from(entry.value)
        ..sort((a, b) => b.date.compareTo(a.date));
      final first = list.first;
      final cat = catById[first.categoryId]!;
      final total = list.fold<double>(0, (sum, e) => sum + e.amount);
      final isDue = first.billingMonthKey.compareTo(currentMonthKey) <= 0;
      result.add(
        CreditCardBillSummary(
          category: cat,
          billingMonthKey: first.billingMonthKey,
          items: List.unmodifiable(list),
          totalAmount: total,
          isDueNow: isDue,
        ),
      );
    }

    result.sort((a, b) {
      if (a.isDueNow != b.isDueNow) return a.isDueNow ? -1 : 1;
      final monthCmp = a.billingMonthKey.compareTo(b.billingMonthKey);
      return monthCmp != 0 ? monthCmp : a.category.name.compareTo(b.category.name);
    });
    return result;
  }
}

class Trip {
  static const String selfParticipant = 'Me';

  final int? id;
  final String name;
  final int peopleCount;
  final List<String> participants;
  final Map<String, int> participantShares;
  final Map<String, String> participantUpiIds;
  final DateTime startDate;
  final DateTime? endDate;
  final bool isSettled;
  final int? settledExpenseId;
  final DateTime createdAt;

  Trip._internal({
    this.id,
    required this.name,
    required this.peopleCount,
    required this.participants,
    required this.participantShares,
    required this.participantUpiIds,
    required this.startDate,
    this.endDate,
    required this.isSettled,
    this.settledExpenseId,
    required this.createdAt,
  });

  factory Trip({
    int? id,
    required String name,
    int? peopleCount,
    List<String>? participants,
    Map<String, int>? participantShares,
    Map<String, String>? participantUpiIds,
    required DateTime startDate,
    DateTime? endDate,
    bool isSettled = false,
    int? settledExpenseId,
    DateTime? createdAt,
  }) {
    final normalizedState = _resolveParticipantsAndShares(
      rawParticipants: participants,
      rawShares: participantShares,
      targetPeopleCount: peopleCount,
    );
    final normalizedUpi = _normalizeUpiMap(
      normalizedState.participants,
      participantUpiIds,
    );
    return Trip._internal(
      id: id,
      name: name,
      peopleCount: normalizedState.totalShares,
      participants: normalizedState.participants,
      participantShares: normalizedState.shares,
      participantUpiIds: normalizedUpi,
      startDate: startDate,
      endDate: endDate,
      isSettled: isSettled,
      settledExpenseId: settledExpenseId,
      createdAt: createdAt ?? DateTime.now(),
    );
  }

  String get selfName =>
      participants.isNotEmpty ? participants.first : selfParticipant;

  int get totalShares => peopleCount;

  int get selfShares => sharesFor(selfName);

  String? upiIdFor(String member) {
    final direct = participantUpiIds[member];
    if (direct != null && direct.trim().isNotEmpty) return direct.trim();
    final key = member.trim().toLowerCase();
    for (final entry in participantUpiIds.entries) {
      if (entry.key.trim().toLowerCase() == key &&
          entry.value.trim().isNotEmpty) {
        return entry.value.trim();
      }
    }
    return null;
  }

  static Map<String, String> _normalizeUpiMap(
    List<String> participants,
    Map<String, String>? raw,
  ) {
    if (raw == null || raw.isEmpty) return const {};
    final canonicalByKey = {
      for (final p in participants) p.trim().toLowerCase(): p,
    };
    final result = <String, String>{};
    raw.forEach((key, value) {
      final upi = value.trim();
      if (upi.isEmpty) return;
      final canonical = canonicalByKey[key.trim().toLowerCase()] ?? key.trim();
      if (canonical.isNotEmpty) {
        result[canonical] = upi;
      }
    });
    return Map<String, String>.unmodifiable(result);
  }

  int sharesFor(String member) {
    final direct = participantShares[member];
    if (direct != null) return direct;
    final key = member.trim().toLowerCase();
    for (final entry in participantShares.entries) {
      if (entry.key.trim().toLowerCase() == key) {
        return entry.value;
      }
    }
    return 1;
  }

  static ({
    List<String> participants,
    Map<String, int> shares,
    int totalShares,
  }) _resolveParticipantsAndShares({
    List<String>? rawParticipants,
    Map<String, int>? rawShares,
    int? targetPeopleCount,
  }) {
    final explicitShares = <String, int>{};
    if (rawShares != null) {
      for (final entry in rawShares.entries) {
        final key = entry.key.trim().toLowerCase();
        if (key.isEmpty) continue;
        explicitShares[key] = entry.value.clamp(1, 99);
      }
    }

    final initialCleaned = normalizeParticipants(
      rawParticipants,
      rawParticipants?.length ?? (targetPeopleCount ?? 1),
    );
    final initialTotalShares = initialCleaned.fold<int>(
      0,
      (sum, member) => sum + (explicitShares[member.toLowerCase()] ?? 1),
    );

    final targetCount =
        (targetPeopleCount ?? initialTotalShares).clamp(1, 999);
    var participants = List<String>.from(initialCleaned);
    final shares = <String, int>{
      for (final m in participants) m: explicitShares[m.toLowerCase()] ?? 1,
    };

    var currentTotal = shares.values.fold<int>(0, (a, b) => a + b);
    final seen = {for (final m in participants) m.toLowerCase()};

    // Grow with 1x placeholder members when headcount increases.
    var nextIndex = 2;
    while (currentTotal < targetCount) {
      final candidate = 'Person $nextIndex';
      nextIndex++;
      if (seen.add(candidate.toLowerCase())) {
        participants.add(candidate);
        shares[candidate] = 1;
        currentTotal++;
      }
    }

    // Shrink by reducing >1 weights first, then trimming trailing members.
    while (currentTotal > targetCount && participants.isNotEmpty) {
      var reduced = false;
      for (var i = participants.length - 1; i >= 0; i--) {
        final m = participants[i];
        final w = shares[m] ?? 1;
        if (w > 1) {
          shares[m] = w - 1;
          currentTotal--;
          reduced = true;
          break;
        }
      }
      if (!reduced) {
        if (participants.length == 1) break;
        final removed = participants.removeLast();
        shares.remove(removed);
        currentTotal--;
      }
    }

    return (
      participants: List<String>.unmodifiable(participants),
      shares: Map<String, int>.unmodifiable(shares),
      totalShares: shares.values.fold<int>(0, (a, b) => a + b).clamp(1, 999),
    );
  }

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
    Map<String, int>? participantShares,
    Map<String, String>? participantUpiIds,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEndDate = false,
    bool? isSettled,
    int? settledExpenseId,
    bool clearSettledExpenseId = false,
    DateTime? createdAt,
  }) {
    final nextParticipants = participants ?? this.participants;
    final nextShares = participantShares ?? this.participantShares;
    final explicitSum = nextParticipants.fold<int>(
      0,
      (sum, member) {
        final direct = nextShares[member];
        if (direct != null) return sum + direct.clamp(1, 99);
        final key = member.trim().toLowerCase();
        for (final e in nextShares.entries) {
          if (e.key.trim().toLowerCase() == key) {
            return sum + e.value.clamp(1, 99);
          }
        }
        return sum + 1;
      },
    );

    return Trip(
      id: id ?? this.id,
      name: name ?? this.name,
      peopleCount: peopleCount ?? explicitSum,
      participants: nextParticipants,
      participantShares: nextShares,
      participantUpiIds: participantUpiIds ?? this.participantUpiIds,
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
      'participantShares': jsonEncode(participantShares),
      'participantUpiIds': jsonEncode(participantUpiIds),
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

    Map<String, int>? parsedShares;
    final rawShares = map['participantShares'];
    dynamic decodedShares = rawShares;
    if (rawShares is String && rawShares.trim().isNotEmpty) {
      try {
        decodedShares = jsonDecode(rawShares);
      } catch (_) {
        decodedShares = null;
      }
    }
    if (decodedShares is Map) {
      parsedShares = <String, int>{};
      decodedShares.forEach((key, value) {
        final k = key.toString().trim();
        final v = (value as num?)?.toInt();
        if (k.isNotEmpty && v != null && v >= 1) {
          parsedShares![k] = v;
        }
      });
    }

    Map<String, String>? parsedUpis;
    final rawUpis = map['participantUpiIds'];
    dynamic decodedUpis = rawUpis;
    if (rawUpis is String && rawUpis.trim().isNotEmpty) {
      try {
        decodedUpis = jsonDecode(rawUpis);
      } catch (_) {
        decodedUpis = null;
      }
    }
    if (decodedUpis is Map) {
      parsedUpis = <String, String>{};
      decodedUpis.forEach((key, value) {
        final k = key.toString().trim();
        final v = value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) {
          parsedUpis![k] = v;
        }
      });
    }

    return Trip(
      id: map['id'] as int?,
      name: map['name'] as String,
      peopleCount: people,
      participants: parsedParticipants,
      participantShares: parsedShares,
      participantUpiIds: parsedUpis,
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
  final String? receiptImagePath;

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
    String? receiptImagePath,
    this.category,
  }) : paidBy = paidBy.trim().isNotEmpty ? paidBy.trim() : Trip.selfParticipant,
       receiptImagePath =
           (receiptImagePath != null && receiptImagePath.trim().isNotEmpty)
               ? receiptImagePath.trim()
               : null;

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
    String? receiptImagePath,
    bool clearReceiptImage = false,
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
      receiptImagePath: clearReceiptImage
          ? null
          : (receiptImagePath ?? this.receiptImagePath),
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
      'receiptImagePath': receiptImagePath,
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
      receiptImagePath: map['receiptImagePath'] as String?,
    );
  }
}

class TripParticipantSummary {
  final String name;
  final bool isSelf;
  final int shareCount;
  final double paidSharedSettled;
  final double paidSharedPending;
  final double paidPersonal;
  final double pendingShareOwed;
  final double netPendingBalance;

  const TripParticipantSummary({
    required this.name,
    required this.isSelf,
    required this.shareCount,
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

class TripSettlementPayment {
  final int? id;
  final int tripId;
  final String fromMember;
  final String toMember;
  final double amount;
  final DateTime date;
  final String note;

  TripSettlementPayment({
    this.id,
    required this.tripId,
    required String fromMember,
    required String toMember,
    required this.amount,
    required this.date,
    this.note = '',
  }) : fromMember = fromMember.trim(),
       toMember = toMember.trim();

  TripSettlementPayment copyWith({
    int? id,
    int? tripId,
    String? fromMember,
    String? toMember,
    double? amount,
    DateTime? date,
    String? note,
  }) {
    return TripSettlementPayment(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      fromMember: fromMember ?? this.fromMember,
      toMember: toMember ?? this.toMember,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'tripId': tripId,
      'fromMember': fromMember,
      'toMember': toMember,
      'amount': amount,
      'date': date.toIso8601String(),
      'note': note,
    };
  }

  factory TripSettlementPayment.fromMap(Map<String, dynamic> map) {
    return TripSettlementPayment(
      id: map['id'] as int?,
      tripId: map['tripId'] as int,
      fromMember: (map['fromMember'] as String?) ?? '',
      toMember: (map['toMember'] as String?) ?? '',
      amount: (map['amount'] as num).toDouble(),
      date: DateTime.parse(map['date'] as String),
      note: (map['note'] as String?) ?? '',
    );
  }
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
  final List<TripSettlementPayment> recordedSettlements;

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
    this.recordedSettlements = const [],
  });

  factory TripBreakdown.compute(
    Trip trip,
    List<TripExpense> items, {
    List<TripSettlementPayment> settlements = const [],
  }) {
    final activeMembers = trip.participants;
    final totalShares = trip.totalShares;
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

    final settlementDeltaBy = <String, double>{};
    for (final s in settlements) {
      final from = resolveMember(s.fromMember);
      final to = resolveMember(s.toMember);
      settlementDeltaBy[from] = (settlementDeltaBy[from] ?? 0.0) + s.amount;
      settlementDeltaBy[to] = (settlementDeltaBy[to] ?? 0.0) - s.amount;
    }

    final pendingPerShare = totalShares > 0 ? pendingShared / totalShares : 0.0;
    final summaries = <TripParticipantSummary>[];
    final nonZeroBalances = <MapEntry<String, double>>[];

    for (final member in orderedMembers) {
      final isActive = activeKeys.contains(member.toLowerCase());
      final weight = isActive ? trip.sharesFor(member) : 0;
      final paidSettled = paidSettledBy[member] ?? 0.0;
      final paidPend = paidPendingBy[member] ?? 0.0;
      final paidPers = paidPersonalBy[member] ?? 0.0;
      final shareOwed = pendingPerShare * weight;
      final net =
          paidPend - shareOwed + (settlementDeltaBy[member] ?? 0.0);

      summaries.add(
        TripParticipantSummary(
          name: member,
          isSelf: member == selfName,
          shareCount: weight,
          paidSharedSettled: paidSettled,
          paidSharedPending: paidPend,
          paidPersonal: paidPers,
          pendingShareOwed: shareOwed,
          netPendingBalance: net,
        ),
      );

      if (net.abs() > 0.005) {
        nonZeroBalances.add(MapEntry(member, net));
      }
    }

    final transfers = _simplifyTransfers(nonZeroBalances);
    final share = ((shared / totalShares) * trip.selfShares) + personal;
    final sortedSettlements = List<TripSettlementPayment>.from(settlements)
      ..sort((a, b) => b.date.compareTo(a.date));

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
      recordedSettlements: List.unmodifiable(sortedSettlements),
    );
  }

  /// Simplifies trip balances in Splitwise style using exact pair/subgroup
  /// zero-sum cancellation before greedy largest-to-largest matching.
  static List<TripSettlementTransfer> _simplifyTransfers(
    List<MapEntry<String, double>> netBalances,
  ) {
    final entries = <MapEntry<String, int>>[
      for (final b in netBalances)
        if ((b.value * 100).round() != 0)
          MapEntry(b.key, (b.value * 100).round()),
    ];
    if (entries.length < 2) return const [];

    // Rebalance any integer rounding residual so total paise sum is exactly 0.
    var sumCents = entries.fold<int>(0, (sum, e) => sum + e.value);
    if (sumCents != 0) {
      entries.sort((a, b) => b.value.abs().compareTo(a.value.abs()));
      var idx = 0;
      while (sumCents != 0 && entries.isNotEmpty) {
        final step = sumCents > 0 ? -1 : 1;
        entries[idx] = MapEntry(entries[idx].key, entries[idx].value + step);
        sumCents += step;
        idx = (idx + 1) % entries.length;
      }
    }

    entries.removeWhere((e) => e.value == 0);
    return _simplifyIntegerSubgroup(entries);
  }

  static List<TripSettlementTransfer> _simplifyIntegerSubgroup(
    List<MapEntry<String, int>> group,
  ) {
    if (group.length < 2) return const [];

    final transfers = <TripSettlementTransfer>[];
    final remaining = List<MapEntry<String, int>>.from(group);

    // Stage 1: Cancel exact opposite pairs immediately (A owes +X, B gets -X).
    var matchedPair = true;
    while (matchedPair && remaining.length >= 2) {
      matchedPair = false;
      for (var i = 0; i < remaining.length; i++) {
        for (var j = i + 1; j < remaining.length; j++) {
          if (remaining[i].value + remaining[j].value == 0) {
            final creditor =
                remaining[i].value > 0 ? remaining[i] : remaining[j];
            final debtor =
                remaining[i].value < 0 ? remaining[i] : remaining[j];
            transfers.add(
              TripSettlementTransfer(
                from: debtor.key,
                to: creditor.key,
                amount: creditor.value / 100.0,
              ),
            );
            remaining.removeAt(j);
            remaining.removeAt(i);
            matchedPair = true;
            break;
          }
        }
        if (matchedPair) break;
      }
    }

    if (remaining.length < 2) return transfers;

    // Stage 2: Exact zero-sum subset splitting for typical group sizes.
    if (remaining.length >= 4 && remaining.length <= 14) {
      for (var size = 3; size <= remaining.length ~/ 2; size++) {
        final subsetIndices = _findZeroSumSubset(remaining, size);
        if (subsetIndices != null) {
          final indexSet = subsetIndices.toSet();
          final subA = <MapEntry<String, int>>[];
          final subB = <MapEntry<String, int>>[];
          for (var i = 0; i < remaining.length; i++) {
            if (indexSet.contains(i)) {
              subA.add(remaining[i]);
            } else {
              subB.add(remaining[i]);
            }
          }
          transfers.addAll(_simplifyIntegerSubgroup(subA));
          transfers.addAll(_simplifyIntegerSubgroup(subB));
          return transfers;
        }
      }
    }

    // Stage 3: Greedy largest-creditor / largest-debtor matching.
    final creditors = remaining.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final debtors = remaining
        .where((e) => e.value < 0)
        .map((e) => MapEntry(e.key, -e.value))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    var ci = 0;
    var di = 0;
    var credRem = creditors.isNotEmpty ? creditors[0].value : 0;
    var debtRem = debtors.isNotEmpty ? debtors[0].value : 0;

    while (ci < creditors.length && di < debtors.length) {
      final transferCents = credRem < debtRem ? credRem : debtRem;
      if (transferCents > 0) {
        transfers.add(
          TripSettlementTransfer(
            from: debtors[di].key,
            to: creditors[ci].key,
            amount: transferCents / 100.0,
          ),
        );
      }
      credRem -= transferCents;
      debtRem -= transferCents;
      if (credRem <= 0) {
        ci++;
        if (ci < creditors.length) credRem = creditors[ci].value;
      }
      if (debtRem <= 0) {
        di++;
        if (di < debtors.length) debtRem = debtors[di].value;
      }
    }

    return transfers;
  }

  static List<int>? _findZeroSumSubset(
    List<MapEntry<String, int>> items,
    int targetSize,
  ) {
    final chosen = <int>[];

    bool dfs(int start, int runningSum) {
      if (chosen.length == targetSize) {
        return runningSum == 0;
      }
      final needed = targetSize - chosen.length;
      for (var i = start; i <= items.length - needed; i++) {
        chosen.add(i);
        if (dfs(i + 1, runningSum + items[i].value)) {
          return true;
        }
        chosen.removeLast();
      }
      return false;
    }

    return dfs(0, 0) ? List<int>.from(chosen) : null;
  }
}
