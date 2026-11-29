import 'package:flutter/material.dart';

class ExpenseCategory {
  static const List<IconData> availableIcons = [
    Icons.restaurant,
    Icons.local_drink,
    Icons.tv,
    Icons.shopping_cart,
    Icons.directions_transit,
    Icons.directions_car,
    Icons.flight,
    Icons.home,
    Icons.local_offer,
    Icons.favorite,
    Icons.fitness_center,
    Icons.card_giftcard,
    Icons.menu_book,
    Icons.pets,
    Icons.savings,
    Icons.trending_up,
    Icons.account_balance_wallet,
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
