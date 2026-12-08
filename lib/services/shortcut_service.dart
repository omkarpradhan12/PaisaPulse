import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

class ShortcutService {
  static const MethodChannel channel =
      MethodChannel('com.example.paisa_pulse/shortcuts');

  static Future<void> pinAddExpenseShortcut(BuildContext context) async {
    await _invokePin(
      context,
      method: 'pinAddExpenseShortcut',
      label: 'Add Expense',
    );
  }

  static Future<void> pinAddTripExpenseShortcut(
    BuildContext context, {
    int? tripId,
    String? tripName,
  }) async {
    final label =
        (tripName != null && tripName.trim().isNotEmpty) ? tripName.trim() : 'Trip Expense';
    await _invokePin(
      context,
      method: 'pinAddTripExpenseShortcut',
      arguments: {
        'tripId': ?tripId,
        if (tripName != null && tripName.trim().isNotEmpty)
          'tripName': tripName.trim(),
      },
      label: label,
    );
  }

  static Future<void> _invokePin(
    BuildContext context, {
    required String method,
    required String label,
    Map<String, dynamic>? arguments,
  }) async {
    try {
      final supported =
          await channel.invokeMethod<bool>(method, arguments) ?? false;
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            supported
                ? 'Confirm the launcher prompt to add "$label" to your home screen.'
                : 'Pinned home-screen shortcuts are not supported by this launcher. Long-press the app icon instead.',
          ),
          backgroundColor:
              supported ? AppTheme.primaryGreen : AppTheme.primaryRed,
        ),
      );
    } on MissingPluginException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Home-screen shortcut pinning is supported on Android.'),
          backgroundColor: AppTheme.primaryRed,
        ),
      );
    }
  }
}
