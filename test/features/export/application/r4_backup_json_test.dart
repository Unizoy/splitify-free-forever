// R4 robustness: "Download my data" (backup JSON, docs/backup-format.md). There is no backup import, so the
// round trip is export → the bytes written into the .zip → UTF-8 decode → jsonDecode:
//
// TC-R4-B-01  every row is there (deleted ones too), every text field comes back exactly (emoji, ZWJ, RTL,
//             quotes, backslashes, control characters, 5,000-character notes), amounts are ints next to their
//             currency, saved rates stay their decimal text, "pending" is set for rows not on the server
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:splitify/data/local/app_database.dart';
import 'package:splitify/data/repositories/export_reads.dart';
import 'package:splitify/data/sync/sync_types.dart';
import 'package:splitify/features/export/application/backup_export.dart';

const _pieces = [
  'Goa', ' ', '"', "'", r'\', '/', '\n', '\t', '\u0000', '\u001f', '{', '}', '[', ']', ',', ':', //
  '🎉',
  '👨\u200d👩\u200d👧\u200d👦',
  '🇮🇳',
  'مرحبا',
  'שלום',
  'मोहित',
  'é',
  'e\u0301',
  '\u202e',
  '\ufeff', //
  '₹', '\u2028', '\u2029', 'null', 'true', '1e309',
];

String _text(Random r, int n) =>
    [for (var i = 0; i < n; i++) _pieces[r.nextInt(_pieces.length)]].join();

String _state(Random r) => [SyncState.synced, SyncState.pending, SyncState.failed][r.nextInt(3)];

void main() {
  test('TC-R4-B-01 every row and every text survive the JSON round trip exactly', () {
    final r = Random(4701);
    for (var k = 0; k < 60; k++) {
      final groups = <BackupGroupRows>[];
      for (var g = 0; g < 1 + r.nextInt(3); g++) {
        final gid = 'g$k-$g';
        final members = [
          for (var m = 0; m < 2 + r.nextInt(4); m++)
            LocalMember(
              id: '$gid-m$m',
              groupId: gid,
              userId: m == 0 ? 'u-me' : null,
              displayName: _text(r, 1 + r.nextInt(8)),
              position: m,
              role: m == 0 ? 'owner' : 'member',
              status: 'active',
              deletedAt: r.nextInt(5) == 0 ? '2026-11-20T10:00:00Z' : null,
              seq: m,
              syncState: _state(r),
            ),
        ];
        final ids = [for (final m in members) m.id];
        final expenses = [
          for (var e = 0; e < r.nextInt(6); e++)
            () {
              final total = 1 + r.nextInt(1 << 31) * (r.nextBool() ? 1 : 400);
              final fx = r.nextBool();
              return LocalExpense(
                id: '$gid-e$e',
                groupId: gid,
                kind: 'expense',
                description: _text(r, 1 + r.nextInt(10)),
                notes: r.nextInt(4) == 0 ? _text(r, 5000) : (r.nextBool() ? _text(r, 5) : null),
                category: 'other.general',
                date: '2026-11-${(1 + r.nextInt(28)).toString().padLeft(2, '0')}',
                currency: ['INR', 'JPY', 'KWD'][r.nextInt(3)],
                total: total,
                payers: jsonEncode({ids.first: total}),
                shares: jsonEncode({ids.last: total}),
                splitKind: 'exact',
                fxCurrency: fx ? 'USD' : null,
                fxRate: fx ? '0.0119761234' : null,
                fxRateDate: fx ? '2026-11-20' : null,
                fxSource: fx ? 'frankfurter' : null,
                fxTotal: fx ? total ~/ 84 + 1 : null,
                source: 'app',
                deletedAt: r.nextInt(4) == 0 ? '2026-11-21T10:00:00Z' : null,
                seq: e,
                syncState: _state(r),
              );
            }(),
        ];
        final payments = [
          for (var p = 0; p < r.nextInt(4); p++)
            LocalPayment(
              id: '$gid-p$p',
              groupId: gid,
              fromMember: ids.first,
              toMember: ids.last,
              amount: 1 + r.nextInt(1 << 30),
              currency: 'INR',
              date: '2026-11-22',
              method: 'upi',
              note: r.nextBool() ? _text(r, 6) : null,
              deletedAt: r.nextInt(4) == 0 ? '2026-11-23T10:00:00Z' : null,
              seq: p,
              syncState: _state(r),
            ),
        ];
        final comments = [
          for (var c = 0; c < r.nextInt(4); c++)
            LocalComment(
              id: '$gid-c$c',
              groupId: gid,
              targetType: 'expense',
              targetId: expenses.isEmpty ? 'x' : expenses.first.id,
              body: _text(r, 1 + r.nextInt(40)),
              deletedAt: r.nextInt(4) == 0 ? '2026-11-23T10:00:00Z' : null,
              seq: c,
              syncState: _state(r),
            ),
        ];
        groups.add(
          BackupGroupRows(
            group: LocalGroup(
              id: gid,
              name: _text(r, 1 + r.nextInt(8)),
              type: 'trip',
              mainCurrency: 'INR',
              coverKind: 'generated',
              simplifyDebts: r.nextBool(),
              whiteboard: r.nextBool() ? _text(r, 300) : null,
              deletedAt: r.nextInt(6) == 0 ? '2026-11-24T10:00:00Z' : null,
              seq: 1,
              syncState: _state(r),
            ),
            members: members,
            expenses: expenses,
            payments: payments,
            comments: comments,
          ),
        );
      }

      final json = backupJson(
        groups: groups,
        exportedAt: DateTime.utc(2026, 11, 28),
        userId: 'u-me',
      );
      // What the .zip holds: indented JSON as UTF-8 bytes.
      final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(json));
      final back = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      expect(back['format'], backupFormat);
      final out = back['groups']! as List<Object?>;
      expect(out, hasLength(groups.length), reason: 'case $k');
      for (final (i, x) in groups.indexed) {
        final g = out[i]! as Map<String, Object?>;
        final group = g['group']! as Map<String, Object?>;
        final reason = 'case $k group $i';
        expect(group['name'], x.group.name, reason: reason);
        expect(group['whiteboard'], x.group.whiteboard, reason: reason);
        expect(group['deleted_at'], x.group.deletedAt, reason: reason);
        expect(group['pending'], x.group.syncState != SyncState.synced, reason: reason);
        expect(g['me_member_id'], x.members.first.deletedAt == null ? x.members.first.id : null);

        final members = g['members']! as List<Object?>;
        expect(members, hasLength(x.members.length), reason: reason);
        for (final (j, m) in x.members.indexed) {
          final o = members[j]! as Map<String, Object?>;
          expect(o['name'], m.displayName, reason: '$reason member $j');
          expect(o['deleted_at'], m.deletedAt);
          expect(o['pending'], m.syncState != SyncState.synced);
        }

        final expenses = g['expenses']! as List<Object?>;
        expect(expenses, hasLength(x.expenses.length), reason: reason);
        for (final (j, e) in x.expenses.indexed) {
          final o = expenses[j]! as Map<String, Object?>;
          expect(o['description'], e.description, reason: '$reason expense $j');
          expect(o['notes'], e.notes, reason: '$reason expense $j');
          expect(o['total'], isA<int>());
          expect(o['total'], e.total);
          expect(o['currency'], e.currency);
          expect(o['paid_by'], jsonDecode(e.payers));
          expect(o['owed'], jsonDecode(e.shares));
          expect(o['deleted_at'], e.deletedAt);
          expect(o['pending'], e.syncState != SyncState.synced);
          if (e.fxRate != null) {
            final fx = o['fx']! as Map<String, Object?>;
            expect(fx['rate'], '0.0119761234', reason: 'the saved rate text, never a number');
            expect(fx['total'], e.fxTotal);
            expect(fx['currency'], 'USD');
          } else {
            expect(o['fx'], isNull);
          }
        }

        final payments = g['payments']! as List<Object?>;
        expect(payments, hasLength(x.payments.length), reason: reason);
        for (final (j, p) in x.payments.indexed) {
          final o = payments[j]! as Map<String, Object?>;
          expect(o['amount'], p.amount);
          expect(o['note'], p.note, reason: '$reason payment $j');
          expect(o['deleted_at'], p.deletedAt);
        }

        final comments = g['comments']! as List<Object?>;
        expect(comments, hasLength(x.comments.length), reason: reason);
        for (final (j, c) in x.comments.indexed) {
          final o = comments[j]! as Map<String, Object?>;
          expect(o['body'], c.body, reason: '$reason comment $j');
          expect(o['deleted_at'], c.deletedAt);
          expect(o['pending'], c.syncState != SyncState.synced);
        }
      }
    }
  });
}
