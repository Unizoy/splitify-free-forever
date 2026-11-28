// R4 robustness: invite / friend codes and the receipt text parser with hostile input.
//
// TC-R4-I-01  invite and friend codes: every form people paste or scan (link, dashed, lower case, spaces,
//             O/I/L look-alikes, the share message) reads back the same code; anything else is null, fast
// TC-R4-I-02  receipt parser: random noisy rows never throw, amounts are whole minor units in range,
//             5,000 rows and a 100,000-character row are read in time; Indian grouping and totals vs
//             subtotals still work
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:splitify/domain/rules/invite_code.dart';
import 'package:splitify/domain/rules/profile_rules.dart';
import 'package:splitify/domain/rules/receipt_text_parser.dart';
import 'package:splitify/features/friend_code/domain/friend_code.dart';

const _crockford = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
final _valid = RegExp(r'^[0-9A-HJKMNP-TV-Z]{8}$');

String _code(Random r) =>
    [for (var i = 0; i < 8; i++) _crockford[r.nextInt(_crockford.length)]].join();

/// The code with digits written as their look-alikes and random case.
String _lookAlike(Random r, String code) => [
  for (final ch in code.split(''))
    switch (ch) {
      '0' => r.nextBool() ? 'O' : 'o',
      '1' => ['I', 'i', 'L', 'l'][r.nextInt(4)],
      _ => r.nextBool() ? ch.toLowerCase() : ch,
    },
].join();

void main() {
  // TC-R4-I-01
  group('invite and friend codes', () {
    test('every pasted or scanned form reads back the same code', () {
      final r = Random(4601);
      for (var k = 0; k < 5000; k++) {
        final code = _code(r);
        final forms = [
          code,
          InviteCode.display(code),
          InviteCode.link(code),
          ' ${code.toLowerCase()} ',
          '${code.substring(0, 4)} - ${code.substring(4)}',
          _lookAlike(r, code),
          'splitify://join?code=${InviteCode.display(code)}',
        ];
        for (final f in forms) {
          expect(InviteCode.parse(f), code, reason: '"$f"');
          // isValid is for typed codes (the join field), not links.
          if (!f.contains('://')) expect(InviteCode.isValid(f), isTrue, reason: '"$f"');
        }
        expect(FriendCode.read(FriendCode.link(code)), FriendCodeRead(code));
        expect(FriendCode.read(InviteCode.link(code)), GroupInviteRead(code));
        final message =
            'Add me on Splitify Free Forever: code ${InviteCode.display(code)} '
            '(${FriendCode.link(code)}) 🎉';
        expect(FriendCode.read(message), FriendCodeRead(code), reason: message);
        expect(
          InviteCode.find('Join "Goa trip" on Splitify: code ${InviteCode.display(code)}'),
          code,
        );
        // Wrong lengths are not codes.
        expect(InviteCode.parse(code.substring(1)), isNull);
        expect(InviteCode.parse('${code}A'), isNull);
      }
    });

    test('random text never throws and gives null or a well-formed code; huge input is fast', () {
      final r = Random(4602);
      const alphabet = [
        'A', 'b', '0', 'O', '1', 'I', 'U', '-', ' ', '?', '&', '=', 'code=', 'join', 'friend', //
        'splitify://', '%', '🎉', 'ß', 'ש', '\n', '#',
      ];
      for (var k = 0; k < 20000; k++) {
        final text = [for (var i = 0; i < r.nextInt(30); i++) alphabet[r.nextInt(alphabet.length)]]
            .join();
        try {
          final a = InviteCode.parse(text);
          final b = InviteCode.find(text);
          final c = FriendCode.read(text);
          InviteCode.display(text);
          for (final v in [a, b]) {
            if (v != null) expect(_valid.hasMatch(v), isTrue, reason: '"$text" → $v');
          }
          final cc = switch (c) {
            FriendCodeRead(:final code) => code,
            GroupInviteRead(:final code) => code,
            null => null,
          };
          if (cc != null) expect(_valid.hasMatch(cc), isTrue, reason: '"$text" → $cc');
        } on Object catch (e) {
          fail('"$text" threw $e');
        }
      }
      final watch = Stopwatch()..start();
      final huge = 'x' * 1000000;
      expect(InviteCode.parse(huge), isNull);
      expect(FriendCode.read(huge), isNull);
      expect(InviteCode.find('$huge ABCD-EFGH'), 'ABCDEFGH');
      expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    });

    test('links and QR codes with broken percent-escapes are "no code", not a crash', () {
      for (final raw in [
        'splitify://join?code=%BA',
        'splitify://join?code=%E0%A4',
        '?%bA',
        'splitify://friend?code=%FF',
      ]) {
        expect(() => InviteCode.parse(raw), returnsNormally, reason: raw);
        expect(() => FriendCode.read(raw), returnsNormally, reason: raw);
      }
      expect(ProfileRules.upiIdFromQr('upi://pay?pa=%BA&pn=x'), isNull);
      // A broken pair is skipped; the UPI ID next to it still reads.
      expect(ProfileRules.upiIdFromQr('upi://pay?pa=mohit@okaxis&pn=%E0%A4'), 'mohit@okaxis');
      expect(InviteCode.parse('splitify://join?x=%BA&code=ABCD-EFGH'), 'ABCDEFGH');
      expect(ProfileRules.upiIdFromQr('upi://pay?pa=mohit@okaxis&pn=M'), 'mohit@okaxis');
    });
  });

  // TC-R4-I-02
  group('receipt text parser', () {
    test('a GST bill: items above the footer, tax, the grand total (not the subtotal)', () {
      final scan = parseReceipt(const [
        'Cafe Mocha',
        'Paneer Tikka  1,250.00',
        'Sub Total  1,250.00',
        'CGST 2.5%  31.25',
        'SGST 2.5%  31.25',
        'Grand Total  ₹1,312.50',
      ]);
      expect(scan.total, 131250);
      expect(scan.tax, 6250);
      expect(scan.items, [(name: 'Paneer Tikka', amount: 125000)]);
      expect(parseReceipt(const ['Shop', 'Total Rs. 1,23,456.00']).total, 12345600);
      expect(parseReceipt(const ['Shop', 'Net Amount  4,500/-']).total, 450000);
    });

    test('random noisy rows never throw; every amount is whole minor units in range (0, 2, 3 decimals)', () {
      final r = Random(4603);
      const words = [
        'Total',
        'Grand Total',
        'Sub Total',
        'CGST',
        'SGST',
        'GST 18%',
        'Service Charge',
        'Tip',
        'Discount', //
        'Round Off',
        'Cash',
        'UPI',
        'Paneer',
        'Tea x 2',
        'Qty',
        'GSTIN 29ABCDE1234F1Z5',
        'Bill No 123', //
        'Ph: 9876543210',
        '12/11/2026',
        '10:45 PM',
        '₹',
        'Rs.',
        'INR',
        '/-',
        '@',
        '=',
        '-',
        '−',
        '%', //
        '🎉', 'ש', 'मोहित', 'Thank you', '', ' ', '|', '*',
      ];
      String amount() => switch (r.nextInt(7)) {
        0 => '${r.nextInt(1000)}',
        1 => '${r.nextInt(100000)}.${r.nextInt(100).toString().padLeft(2, '0')}',
        2 =>
          '1,${r.nextInt(100).toString().padLeft(2, '0')},${r.nextInt(1000).toString().padLeft(3, '0')}.00',
        3 => '${r.nextInt(10)}${'9' * r.nextInt(14)}',
        4 => '${r.nextInt(1000)},${r.nextInt(100).toString().padLeft(2, '0')}',
        5 => '-${r.nextInt(100)}.${r.nextInt(10)}${r.nextInt(10)}',
        _ => '${r.nextInt(100)}.${r.nextInt(1000)}',
      };
      for (var k = 0; k < 3000; k++) {
        final rows = [
          for (var i = 0; i < r.nextInt(25); i++)
            [
              for (var j = 0; j < 1 + r.nextInt(5); j++)
                if (r.nextBool()) words[r.nextInt(words.length)] else amount(),
            ].join(r.nextBool() ? ' ' : '  '),
        ];
        final exponent = [0, 2, 3][k % 3];
        final limit = 1000000000 * [1, 100, 1000][k % 3];
        final ReceiptScan scan;
        try {
          scan = parseReceipt(rows, exponent: exponent, today: DateTime(2026, 11, 28));
        } on Object catch (e) {
          fail('case $k threw $e for $rows');
        }
        final reason = 'case $k: $rows';
        if (scan.total != null) expect(scan.total, inInclusiveRange(1, limit), reason: reason);
        for (final i in scan.items) {
          expect(i.amount, inInclusiveRange(1, limit), reason: reason);
          expect(i.name.trim(), isNotEmpty, reason: reason);
        }
        for (final v in [scan.tax, scan.service, scan.tip, scan.discount]) {
          expect(v, greaterThanOrEqualTo(0), reason: reason);
        }
        if (scan.date != null) {
          expect(scan.date!.isAfter(DateTime(2026, 11, 28)), isFalse, reason: reason);
        }
      }
    });

    test('5,000 rows and one 100,000-character row are read within the time budget', () {
      final watch = Stopwatch()..start();
      final rows = [
        'Big Store',
        for (var i = 0; i < 5000; i++) 'Item $i  ${i % 97}.50',
        'Grand Total  123.45',
      ];
      expect(parseReceipt(rows).total, 12345);
      final long = [for (var i = 0; i < 12000; i++) 'ab 1.5'].join(' ');
      expect(() => parseReceipt(['Shop', long, 'Total 10.00']), returnsNormally);
      expect(parseReceipt(['Shop', '9' * 100000]).total, isNull);
      expect(watch.elapsed, lessThan(const Duration(seconds: 15)));
    });
  });
}
