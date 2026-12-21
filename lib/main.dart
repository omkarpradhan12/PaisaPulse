import 'package:flutter/material.dart';
import 'theme.dart';
import 'database/db_helper.dart';
import 'services/export_service.dart';
import 'services/widget_sync_service.dart';
import 'screens/main_layout.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final ValueNotifier<ThemeMode> themeNotifier = ValueNotifier(ThemeMode.dark);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Database
  await DatabaseHelper.instance.database;

  // Check and export data from previous month
  await ExportService.checkAndExportPreviousMonth();

  // Refresh home-screen glance widget snapshot on launch
  await WidgetSyncService.sync();

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (_, ThemeMode currentMode, _) {
        return MaterialApp(
          title: 'PaisaPulse',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: currentMode,
          navigatorKey: navigatorKey,
          initialRoute: '/',
          routes: {
            '/': (context) => const MainLayout(),
          },
        );
      },
    );
  }
}
