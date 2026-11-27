import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'package:expenes_tracker/database/db_helper.dart';
import 'package:expenes_tracker/main.dart';
import 'package:expenes_tracker/models.dart';
import 'package:expenes_tracker/theme.dart';

class FakeDatabaseHelper extends DatabaseHelper {
  FakeDatabaseHelper() : super.forTest();

  int _nextCategoryId = 3;
  int _nextExpenseId = 1;

  final List<ExpenseCategory> categories = [
    ExpenseCategory(
      id: 1,
      name: 'Food',
      colorValue: 0xFF00C458,
      iconCodePoint: Icons.restaurant.codePoint,
    ),
    ExpenseCategory(
      id: 2,
      name: 'Transport',
      colorValue: 0xFF8E24AA,
      iconCodePoint: Icons.directions_transit.codePoint,
    ),
  ];

  final List<ExpenseItem> expenses = [];

  @override
  Future<Database> get database => throw UnimplementedError('Not needed in fake');

  @override
  Future<ExpenseCategory> createCategory(ExpenseCategory category) async {
    final created = ExpenseCategory(
      id: _nextCategoryId++,
      name: category.name,
      colorValue: category.colorValue,
      iconCodePoint: category.iconCodePoint,
      iconFontFamily: category.iconFontFamily,
    );
    categories.add(created);
    return created;
  }

  @override
  Future<List<ExpenseCategory>> readAllCategories() async {
    return List<ExpenseCategory>.from(categories);
  }

  @override
  Future<int> updateCategory(ExpenseCategory category) async {
    final index = categories.indexWhere((c) => c.id == category.id);
    if (index == -1) return 0;
    categories[index] = category;
    return 1;
  }

  @override
  Future<int> deleteCategory(int id) async {
    final before = categories.length;
    categories.removeWhere((c) => c.id == id);
    return before - categories.length;
  }

  @override
  Future<ExpenseItem> createExpense(ExpenseItem expense) async {
    final created = ExpenseItem(
      id: _nextExpenseId++,
      categoryId: expense.categoryId,
      amount: expense.amount,
      date: expense.date,
      note: expense.note,
    );
    expenses.add(created);
    return created;
  }

  @override
  Future<List<ExpenseItem>> readAllExpenses() async {
    final sorted = List<ExpenseItem>.from(expenses)
      ..sort((a, b) => b.date.compareTo(a.date));
    return sorted;
  }

  @override
  Future<int> updateExpense(ExpenseItem expense) async {
    final index = expenses.indexWhere((e) => e.id == expense.id);
    if (index == -1) return 0;
    expenses[index] = expense;
    return 1;
  }

  @override
  Future<int> deleteExpense(int id) async {
    final before = expenses.length;
    expenses.removeWhere((e) => e.id == id);
    return before - expenses.length;
  }

  @override
  Future<void> close() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeDatabaseHelper fakeDb;

  setUp(() {
    AppTheme.useGoogleFonts = false;
    fakeDb = FakeDatabaseHelper();
    DatabaseHelper.testInstance = fakeDb;
    SharedPreferences.setMockInitialValues({});

    const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      return '.';
    });

    const quickActionsChannel = MethodChannel('plugins.flutter.io/quick_actions');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(quickActionsChannel, (call) async {
      return null;
    });
  });

  tearDown(() {
    AppTheme.useGoogleFonts = true;
    DatabaseHelper.testInstance = null;
  });

  test('ExpenseCategory and ExpenseItem map round-trip', () {
    final cat = ExpenseCategory(
      id: 10,
      name: 'Books',
      colorValue: 0xFF1E88E5,
      iconCodePoint: Icons.menu_book.codePoint,
    );
    final decodedCat = ExpenseCategory.fromMap(cat.toMap());
    expect(decodedCat.id, 10);
    expect(decodedCat.name, 'Books');
    expect(decodedCat.colorValue, 0xFF1E88E5);

    final now = DateTime(2026, 5, 17);
    final exp = ExpenseItem(
      id: 5,
      categoryId: 10,
      amount: 499.0,
      date: now,
      note: 'Flutter book',
    );
    final decodedExp = ExpenseItem.fromMap(exp.toMap());
    expect(decodedExp.id, 5);
    expect(decodedExp.categoryId, 10);
    expect(decodedExp.amount, 499.0);
    expect(decodedExp.date, now);
    expect(decodedExp.note, 'Flutter book');
  });

  testWidgets('Category creation, expense CRUD, deletion failsafe, and dashboard sync',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Dashboard starts empty
    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('No expenses yet'), findsOneWidget);

    Finder navTab(String label) => find.descendant(
          of: find.byType(BottomNavigationBar),
          matching: find.text(label),
        );

    // 1. Navigate to Categories tab and add a new category
    await tester.tap(navTab('Categories'));
    await tester.pumpAndSettle();

    expect(find.text('Food'), findsOneWidget);
    await tester.tap(find.text('Add Category'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Coffee');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add Category'));
    await tester.pumpAndSettle();

    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text('0 Transactions'), findsNWidgets(3));

    // 2. Navigate to Expenses tab and add an expense using the new category
    await tester.tap(navTab('Expenses'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // Verify new category 'Coffee' is available in dropdown without restart
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    expect(find.text('Coffee'), findsWidgets);
    await tester.tap(find.text('Coffee').last);
    await tester.pumpAndSettle();

    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), '250');
    await tester.enterText(textFields.at(1), 'Morning brew');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save Expense'));
    await tester.pumpAndSettle();

    expect(find.text('Morning brew'), findsOneWidget);
    expect(find.text('₹ 250'), findsWidgets);

    // 3. Edit the expense and verify updated amount and note
    await tester.tap(find.byIcon(Icons.edit).last);
    await tester.pumpAndSettle();

    final editFields = find.byType(TextField);
    await tester.enterText(editFields.at(0), '300');
    await tester.enterText(editFields.at(1), 'Iced latte');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Iced latte'), findsOneWidget);
    expect(find.text('₹ 300'), findsWidgets);

    // 4. Verify Dashboard reflects the expense
    await tester.tap(navTab('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Iced latte'), findsOneWidget);

    // 5. Try deleting 'Coffee' category while used in an expense -> blocked by failsafe
    await tester.tap(navTab('Categories'));
    await tester.pumpAndSettle();
    expect(find.text('1 Transactions'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();
    expect(
      find.text('Cannot delete category because it is used in existing expenses.'),
      findsOneWidget,
    );
    expect(find.text('Coffee'), findsOneWidget);

    // 6. Delete the expense on Expenses tab
    await tester.tap(navTab('Expenses'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    expect(find.text('No expenses found'), findsOneWidget);
    expect(find.text('₹ 0'), findsOneWidget);

    // 7. Now deleting 'Coffee' category succeeds
    await tester.tap(navTab('Categories'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();

    expect(find.text('Coffee'), findsNothing);
  });
}
