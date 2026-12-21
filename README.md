# PaisaPulse

A personal rupee (`₹`) expense tracker built with Flutter and local SQLite storage (`sqflite`), featuring interactive spending analytics (spin-to-rotate donut charts & daily/cumulative trend view), monthly income & spend forecasting, deferred credit card billing cycles with bill-due reminders, in-place category transaction drill-down, trip tracking with Splitwise-style balance simplification, bill receipt photos & UPI settlement QR codes, customizable categories, light/dark themes, Android home-screen glance widget & quick shortcuts, automated monthly Excel (`.xlsx`) archiving, and full JSON data backup & restore.

## Screenshots

### Dashboard (Themes, Income Tracking & Chart Modes)
| Dashboard (Dark · Savings Dip) | Dashboard (Light · Income Buffer) | Category Bar Chart |
| :---: | :---: | :---: |
| <img src="ss/dashboard_dark.png" width="260" alt="Dashboard Dark Mode with Monthly Income Savings Dip" /> | <img src="ss/dashboard_light.png" width="260" alt="Dashboard Light Mode with Monthly Income Progress" /> | <img src="ss/dashboard_bar.png" width="260" alt="Category Bar Chart" /> |

| Cumulative Trend & Income Line | Export Date Range | Loaded `.xlsx` Report Editor |
| :---: | :---: | :---: |
| <img src="ss/dashboard_trend.png" width="260" alt="Daily and Cumulative Spend Trend Chart" /> | <img src="ss/export_dialog.png" width="260" alt="Export Expenses Dialog" /> | <img src="ss/report_editor.png" width="260" alt="Loaded Report Editor" /> |

### Trips, Balances & Split Calculator
| Trips List & Shortcuts | Trip Details, Payer & Settled | Balances & Pending Settlements |
| :---: | :---: | :---: |
| <img src="ss/trips_list.png" width="260" alt="Trips List Screen" /> | <img src="ss/trip_detail.png" width="260" alt="Trip Details with Paid By and Settled Tags" /> | <img src="ss/trip_balances.png" width="260" alt="Trip Balances and Pending Settlements" /> |

| Add / Edit Trip Expense | Trip Analytics Breakdown |
| :---: | :---: |
| <img src="ss/trip_add_expense.png" width="260" alt="Trip Expense Dialog with Paid By and Settled Toggle" /> | <img src="ss/trip_breakdown.png" width="260" alt="Trip Breakdown Chart" /> |

### Expenses, Quick Entry & Full Backup
| Expenses List & Filters | Add Expense Dialog | Full Data Backup & Restore |
| :---: | :---: | :---: |
| <img src="ss/expenses_list.png" width="260" alt="Expenses List" /> | <img src="ss/add_expense.png" width="260" alt="Add Expense Dialog" /> | <img src="ss/backup_sheet.png" width="260" alt="Full Data Backup and Restore Sheet" /> |

### Categories, Budgets & Dynamic Color Picker
| Categories & Monthly Budgets | Add Category & Expanded Icons | HSV Color Picker |
| :---: | :---: | :---: |
| <img src="ss/categories.png" width="260" alt="Categories Screen" /> | <img src="ss/add_category.png" width="260" alt="Add Category Sheet" /> | <img src="ss/color_picker.png" width="260" alt="HSV Color Picker" /> |

## Features

- **Dashboard Overview & Monthly Income**
  - Customizable greeting name (defaults to `Spendthrift`, saved locally via `SharedPreferences`).
  - **Monthly Income, Savings Dip & Spend Forecast:** Automatically prompts on the 1st of a new month / report auto-export rollover to set that month's income, lets you add extra income or update the total mid-month anytime, and tracks `% spent`, remaining buffer, **over-income / savings dip**, daily spend pace, projected month-end spend, and safe daily spend remaining.
  - **Credit Card Billing Cycles & Reminders:** Flag categories as Credit Card (configurable billing cycle start day `1–28`, defaulting to the `1st`) so swipes pool into `credit_card_expenses` for the next billing cycle instead of inflating current live spend. Unpaid due bills surface on the Dashboard with a one-tap **Mark Paid** confirmation that inserts a single aggregated transaction into live expenses, while current swipes preview under **Next-Month Credit Card Pool**.
  - **In-Place Category Drill-Down:** Tap any category legend row on the Dashboard (or any card on the Categories tab) to inspect matching **Main**, **CC Pool**, and **Trip** transactions in a modal bottom sheet without losing your scroll position.
  - Summary cards for **Total Expenses** (`₹`), **Transactions** count, and **Average Expense**.
  - Interactive **Expenses Overview Charts** (`fl_chart`) with **spin-to-rotate Pie** (drag/flick with momentum + tap any slice to inspect), **Category Bar**, and **Daily / Cumulative Spend Trend** views (with continuous calendar days, Avg/Peak chips, rich tooltips, and a horizontal Income threshold line in Cumulative mode), plus clickable category breakdown legends with monthly budget progress bars and alert icons.
  - **Monthly Budget Suggestions:** When a new month refreshes the database, prompts with editable category budgets pre-filled from multi-month historical spend averages.
  - **Full Data Backup & Restore (v3):** Back up all categories (including credit card settings), main expenses, deferred credit card pools, trip transactions (with optional compressed receipt photos), monthly incomes, report history, preferences, and archived `.xlsx` reports to a single `.json` file (via Share Sheet or Android file picker) and restore with either **Merge** or **Replace All**.
  - **Recent Transactions** preview with quick navigation to the full expense list.
  - **Settings & Tools Gear Menu:** Compact single gear menu (`⚙️`) in the Dashboard app bar houses the animated **Dark / Light Mode** slider toggle, **Export Excel**, **Backup & Restore**, and **Edit Name**.
  - **Exported Reports Viewer & Editor** (responsive side panel on wide screens, inline below on mobile): tap any `.xlsx` report to populate the Dashboard summary cards, Pie Chart, legend, and transactions, add/edit/delete individual records directly inside the `.xlsx` report, share any `.xlsx` report via the native share sheet (`share_plus`), switch back to live data anytime, and rename or delete saved reports.

- **Expense Management**
  - Add, edit, and delete expenses with amount (`₹`), category, optional note, and date—plus an **Ongoing Bill Pool vs Paid Bill (Count Now)** toggle when adding under a Credit Card category.
  - Compact **Live | CC Pool** pill switcher at the top of the Expenses tab to view running unpaid credit card usage and inspect or delete individual pooled CC swipes.
  - Filter expenses by **date range** and **category**, and sort ascending/descending by date.
  - Centered floating action button on the Expenses tab for quick entry without obscuring totals.
  - One-tap **Pin Add Expense Shortcut** action (`Icons.add_to_home_screen`) in the Expenses app bar to pin an **Add Expense** icon directly to your Android home screen.

- **Trips, Balances & Split Calculator**
  - Dedicated **Trips** tab backed by separate SQLite tables (`trips` and `trip_expenses`), keeping trip spending isolated from main totals and monthly auto-export until posted.
  - Customize trip members (`Me` + editable friend names, per-member share weights `1×`/`2×`+, and optional **UPI IDs**), pick **Paid by** per expense, use 3-way split modes (**Split**, **Personal (100%)** assigned to `Me`, or **Excluded**), and toggle any split expense as **Settled / Pending** in 1 tap (so pre-paid bookings stay in your trip total without cluttering pending friend debts).
  - **Optional Bill / Receipt Photos:** Attach compressed receipt images from Camera or Gallery to any trip expense, preview thumbnails or zoom full-screen (`InteractiveViewer`), and automatically clean up image files on delete.
  - **Balances Dashboard & UPI Settlement QR:** Shows **Running Totals & Pending**, a **Who Paid How Much** breakdown per member, and Splitwise-style simplified **Pending Settlements** ("Who Owes Whom") computed only from unsettled split expenses, plus **Settle All**. Tap any settlement transfer to generate a high-contrast `upi://pay` **QR payment card** (with inline UPI ID entry if missing, Copy UPI ID, and Share PNG QR image).
  - **Post Share to Main Expenses:** Computes `(shared ÷ people) + personal` and posts your share into the main `expenses` table under the **Trip** category.
  - **Trip Shortcuts:** Pin a general **Trip Expense** shortcut from the Trips tab or a per-trip shortcut right from inside any trip (`Icons.add_to_home_screen`) to jump straight into adding a trip expense.

- **Category Management**
  - Create, edit, and delete custom categories with 55+ icons, optional monthly budgets (with progress bars and over-budget alert icons), **Credit Card (Pool to Next Bill)** billing cycle toggles (`1–28` cycle start day), and either preset swatches or a full HSV color picker (`flutter_colorpicker`).
  - Tap any category card to view its **Main**, **CC Pool**, and **Trip** transactions in-place.
  - Displays live transaction counts (and unpaid credit card totals) per category.
  - **Deletion Failsafe:** Prevents deleting any category currently referenced by existing main or deferred credit card expenses.

- **Excel Auto-Export, Glance Widget & Quick Actions**
  - On app launch and resume, checks for expenses from previous months, exports each past month to a 2-sheet `.xlsx` (`Expenses` + `Category Summary` with totals, transaction averages, and budgets) in the app documents directory, saves historical category snapshots to SQLite, and clears the archived rows.
  - **Android Glanceable Home-Screen Widget:** Syncs monthly spend, remaining income buffer / savings dip, projected month-end forecast, and due credit card bill reminders into an Android home-screen widget (`PaisaPulseWidgetProvider`) with a one-tap `+` quick-add launch button.
  - Manual **Export** dialog in the Dashboard app bar with a `"Previous Month"` quick preset, inclusive end-date filtering, and optional custom report naming.
  - App-icon long-press & pinned home-screen **Add Expense** and **Add Trip Expense** shortcuts (including per-trip pinned shortcuts) that launch directly into adding an expense.

## Project Structure

```text
lib/
├── main.dart                     # App entry point, ThemeMode notifier, startup auto-export & widget sync
├── models.dart                   # Category, ExpenseItem, CreditCardExpense, Trip & Breakdown models
├── theme.dart                    # Light and Dark ThemeData + context-aware color helpers
├── database/
│   └── db_helper.dart            # SQLite v6 schema, seeded categories, CC billing pool & CRUD operations
├── services/
│   ├── backup_service.dart       # Full JSON v3 backup & merge/replace restore (with .xlsx & receipt bundle)
│   ├── export_service.dart       # Automated previous-month & custom date-range Excel (.xlsx) export
│   ├── receipt_storage_service.dart # Compressed trip receipt photo storage & lifecycle cleanup
│   ├── shortcut_service.dart     # Shared Android home-screen shortcut pinning helpers
│   └── widget_sync_service.dart  # SharedPreferences snapshot sync & Android widget refresh bridge
├── screens/
│   ├── main_layout.dart          # Bottom navigation shell (4 tabs), centered FAB, Quick Actions, Add Expense sheet
│   ├── dashboard_screen.dart     # Summary cards, forecast, CC due bills, Pie/Bar/Trend charts, report editor & backup
│   ├── expenses_screen.dart      # Filterable & sortable expense list, edit/delete actions
│   ├── trips_screen.dart         # Isolated trips, receipts, UPI QR settlements, balances dashboard & breakdown
│   └── categories_screen.dart    # Category & CC cycle CRUD, color picker, in-place transactions & failsafe
└── widgets/
    ├── category_transactions_sheet.dart # In-place bottom sheet for Main, CC Pool & Trip category transactions
    ├── expense_editor_dialog.dart # Shared dialog for editing live expenses and .xlsx report records
    └── interactive_pie_chart.dart # Spin-to-rotate donut chart with inertia & tap slice inspection
android/app/src/main/.../PaisaPulseWidgetProvider.kt # Native Android home-screen glance widget provider
ss/                               # App screenshots used in README previews
```

## Getting Started

### Prerequisites

- Flutter SDK (stable channel, Dart SDK `^3.11.4`)
- Java 17 and Android SDK (for building Android APKs)

### Setup & Run

```bash
flutter pub get
flutter run
```

### Verification

Run static analysis and the widget/unit test suite:

```bash
flutter analyze
flutter test
```

### Build Release APK Locally

```bash
flutter build apk --release
```

The output APK will be generated at `build/app/outputs/flutter-apk/app-release.apk`.

## Automated GitHub Releases

Merging or pushing changes to the `main` branch triggers [`.github/workflows/release.yml`](.github/workflows/release.yml), which:

1. Runs `flutter pub get`, `flutter analyze`, and `flutter test`.
2. Automatically computes the next semantic version from existing `vX.Y.Z` Git tags (starting from the version in `pubspec.yaml` on the first release, then bumping the patch version by default—or `minor` / `major` if `[minor]` / `[major]` is included in the commit message or selected via manual `workflow_dispatch`) and sets the Android `build-number` from the Git commit count.
3. Builds `app-release.apk` with `--build-name` and `--build-number`.
4. Publishes a GitHub Release tagged `vX.Y.Z` with auto-generated release notes, `paisa-pulse-vX.Y.Z.apk`, and its `.sha256` checksum.

### Release Signing Setup

`android/app/build.gradle.kts` signs `release` builds with a persistent keystore when configured (and falls back to debug signing only when no keystore is provided):

- **Local builds:** Copy `android/key.properties.example` to `android/key.properties` and point `storeFile` to your `.jks` keystore (both `*.jks` and `android/key.properties` are gitignored).
- **GitHub Releases CI:** Add these 2 repository secrets in **Settings → Secrets and variables → Actions**:
  - `ANDROID_KEYSTORE` (base64-encoded `.jks` file)
  - `ANDROID_KEY_PROPERTIES` (contents of `android/key.properties`)
