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

  ExpenseCategory({
    this.id,
    required this.name,
    required this.colorValue,
    required this.iconCodePoint,
    this.iconFontFamily,
  });

  Color get color => Color(colorValue);
  IconData get icon => _iconByCodePoint[iconCodePoint] ?? Icons.category;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'colorValue': colorValue,
      'iconCodePoint': iconCodePoint,
      'iconFontFamily': iconFontFamily,
    };
  }

  factory ExpenseCategory.fromMap(Map<String, dynamic> map) {
    return ExpenseCategory(
      id: map['id'],
      name: map['name'],
      colorValue: map['colorValue'],
      iconCodePoint: map['iconCodePoint'],
      iconFontFamily: map['iconFontFamily'],
    );
  }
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
