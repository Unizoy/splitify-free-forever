// R4 robustness: names and descriptions people really type (ZWJ families, flags, Arabic, Hebrew, Hindi,
// stacked accents, 500 characters without a space) in the rows the app shows most, on a 320 dp phone at
// 200 % text: nothing overflows or throws (TC-R4-W-01).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitify/features/expenses/presentation/editor/paid_split_sheet.dart';
import 'package:splitify/features/expenses/presentation/expense_list.dart';
import 'package:splitify/features/friends/application/friends_view.dart';
import 'package:splitify/features/friends/presentation/friend_widgets.dart';
import 'package:splitify/ui/components/components.dart';
import 'package:splitify/ui/theme/theme.dart';

import '../features/expenses/expense_fixtures.dart';

const _names = [
  '👨\u200d👩\u200d👧\u200d👦👨\u200d👩\u200d👧\u200d👦👨\u200d👩\u200d👧\u200d👦🇮🇳🇮🇳🇮🇳🏳\ufe0f\u200d🌈',
  'مرحبا بالعالم مرحبا بالعالم مرحبا بالعالم',
  'שלום 123 Goa טיול',
  'मोहित बिंदल क्षत्रिय',
  'Z̷̢͙a̵̡l̸g̷o̷ Zalgo',
  'Wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww',
];

/// 500 characters of mixed text without a single space.
final String _longDescription = List.filled(25, 'Dinner🎉مرحباשלום').join();

Future<void> _pumpAt320(WidgetTester tester, Widget child) async {
  const size = Size(320, 568);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(expenseApp(Scaffold(body: child), scale: 2, size: size));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('expense rows with long, emoji and RTL descriptions and payer names', (tester) async {
    final views = [
      for (final (i, name) in [..._names, _longDescription].indexed)
        sampleView(
          sampleExpense(
            id: 'e$i',
            description: name,
            total: 1000000000 + i,
            payers: {i.isEven ? 'm1' : 'm2': 1000000000 + i},
            shares: {'m1': 500000000, 'm2': 500000000 + i},
          ),
        ),
    ];
    await _pumpAt320(tester, ListView(children: [for (final v in views) ExpenseRow(view: v)]));
    expect(tester.takeException(), isNull);
    expect(find.byType(ExpenseRow), findsWidgets);
  });

  testWidgets('group cover cards in the two-column grid', (tester) async {
    await _pumpAt320(
      tester,
      GridView.count(
        crossAxisCount: 2,
        childAspectRatio: 0.44,
        padding: const EdgeInsets.all(AppSpacing.screen),
        crossAxisSpacing: AppSpacing.gutter,
        mainAxisSpacing: AppSpacing.gutter,
        children: [
          for (final (i, name) in [..._names, _longDescription].indexed)
            GroupCoverCard(
              seed: 'g$i',
              family: CoverFamily.values[i % CoverFamily.values.length],
              name: name,
              statusLabel: 'YOU ARE OWED',
              amountText: '₹1,00,00,000.50',
              tone: MoneyTone.owed,
              unsynced: i.isOdd,
            ),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('payer chips and friend rows with long names', (tester) async {
    await _pumpAt320(
      tester,
      // Everything built (a lazy list would skip what is below the fold).
      SingleChildScrollView(
        child: Column(
          children: [
            Wrap(
              spacing: AppSpacing.s2,
              runSpacing: AppSpacing.s2,
              children: [
                for (final (i, name) in _names.indexed)
                  PayerChip(
                    member: (id: 'p$i', name: name, isMe: false),
                    selected: i.isEven,
                    onTap: () {},
                  ),
              ],
            ),
            for (final (i, name) in [..._names, _longDescription].indexed)
              FriendRow(
                friend: Friend(
                  key: 'm:f$i',
                  name: name,
                  seed: 'f$i',
                  links: const [],
                  balances: const {},
                ),
                firstCurrency: 'INR',
              ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(FriendRow), findsWidgets);
  });
}
