import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models.dart';
import 'package:flutter/material.dart';

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._init();
  @visibleForTesting
  static DatabaseHelper? testInstance;
  static bool get isTestMode => testInstance != null;
  static DatabaseHelper get instance => testInstance ?? _instance;
  static Database? _database;

  DatabaseHelper._init();

  @visibleForTesting
  DatabaseHelper.forTest();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('expenses.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(path, version: 1, onCreate: _createDB);
  }

  Future _createDB(Database db, int version) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';
    const intType = 'INTEGER NOT NULL';
    const doubleType = 'REAL NOT NULL';

    await db.execute('''
CREATE TABLE categories (
  id $idType,
  name $textType,
  colorValue $intType,
  iconCodePoint $intType,
  iconFontFamily TEXT
)
''');

    await db.execute('''
CREATE TABLE expenses (
  id $idType,
  categoryId $intType,
  amount $doubleType,
  date $textType,
  note $textType,
  FOREIGN KEY (categoryId) REFERENCES categories (id) ON DELETE CASCADE
)
''');

    // Insert default categories matching the images
    final defaultCategories = [
      ExpenseCategory(name: 'Food', colorValue: 0xFF00C458, iconCodePoint: Icons.restaurant.codePoint), // Green
      ExpenseCategory(name: 'Drink', colorValue: 0xFF1E88E5, iconCodePoint: Icons.local_drink.codePoint), // Blue
      ExpenseCategory(name: 'Other', colorValue: 0xFFE53935, iconCodePoint: Icons.tv.codePoint), // Red
      ExpenseCategory(name: 'Groceries', colorValue: 0xFFFFB300, iconCodePoint: Icons.shopping_cart.codePoint), // Yellow
      ExpenseCategory(name: 'Transport', colorValue: 0xFF8E24AA, iconCodePoint: Icons.directions_transit.codePoint), // Purple
    ];

    for (var cat in defaultCategories) {
      await db.insert('categories', cat.toMap());
    }
  }

  // Categories CRUD
  Future<ExpenseCategory> createCategory(ExpenseCategory category) async {
    final db = await instance.database;
    final id = await db.insert('categories', category.toMap());
    return ExpenseCategory(
      id: id,
      name: category.name,
      colorValue: category.colorValue,
      iconCodePoint: category.iconCodePoint,
      iconFontFamily: category.iconFontFamily,
    );
  }

  Future<List<ExpenseCategory>> readAllCategories() async {
    final db = await instance.database;
    final result = await db.query('categories');
    return result.map((json) => ExpenseCategory.fromMap(json)).toList();
  }

  Future<int> deleteCategory(int id) async {
    final db = await instance.database;
    return await db.delete('categories', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> updateCategory(ExpenseCategory category) async {
    final db = await instance.database;
    return await db.update('categories', category.toMap(), where: 'id = ?', whereArgs: [category.id]);
  }

  // Expenses CRUD
  Future<ExpenseItem> createExpense(ExpenseItem expense) async {
    final db = await instance.database;
    final id = await db.insert('expenses', expense.toMap());
    return ExpenseItem(
      id: id,
      categoryId: expense.categoryId,
      amount: expense.amount,
      date: expense.date,
      note: expense.note,
    );
  }

  Future<List<ExpenseItem>> readAllExpenses() async {
    final db = await instance.database;
    final result = await db.query('expenses', orderBy: 'date DESC');
    return result.map((json) => ExpenseItem.fromMap(json)).toList();
  }

  Future<int> deleteExpense(int id) async {
    final db = await instance.database;
    return await db.delete('expenses', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> updateExpense(ExpenseItem expense) async {
    final db = await instance.database;
    return await db.update('expenses', expense.toMap(), where: 'id = ?', whereArgs: [expense.id]);
  }

  Future<void> close() async {
    final db = await instance.database;
    db.close();
  }
}
