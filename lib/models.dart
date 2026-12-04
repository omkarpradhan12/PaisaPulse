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
