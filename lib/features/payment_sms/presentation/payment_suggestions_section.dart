import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:splitify/core/money/money_formatter.dart';
import 'package:splitify/features/expenses/presentation/expense_copy.dart' show unbroken;
import 'package:splitify/features/payment_sms/application/payment_sms_providers.dart';
import 'package:splitify/features/payment_sms/domain/payment_suggestion.dart';
import 'package:splitify/l10n/app_localizations.dart';
import 'package:splitify/ui/components/components.dart';
import 'package:splitify/ui/theme/theme.dart';

/// The review of a suggestion: the add-expense editor, prefilled from it.
String suggestionReviewRoute(String id) =>
    Uri(path: '/expense/new', queryParameters: {'suggestion': id}).toString();

/// "Paid ₹250.50 to Test Shop. Add this expense?"
String suggestionSentence(AppLocalizations l, PaymentSuggestion s) {
  final amount = MoneyFormatter.list.format(s.amountMinor, s.currency);
  final payee = s.payee;
  return payee == null ? l.smsSuggestionNoPayee(amount) : l.smsSuggestionPayee(amount, payee);
}

/// "HDFCBK SMS" / "Test SMS from a phone number".
String suggestionSource(AppLocalizations l, PaymentSuggestion s) {
  final source = s.source;
  return source == null ? l.smsSourceTest : l.smsSourceBank(source);
}

/// Top of Notifications: payments found in SMS that wait to be added ("Paid ₹250.50 to Test Shop. Add this
/// expense?"), and a note when suggestions are switched on but Android's SMS permission is off. Shows nothing
/// in builds without SMS access or when there is nothing to say.
class PaymentSuggestionsSection extends ConsumerWidget {
  const PaymentSuggestionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = context.colors;
    final items = ref.watch(paymentSuggestionsProvider).value ?? const <PaymentSuggestion>[];
    final status = ref.watch(paymentSmsStatusProvider).value;
    final paused = status?.paused ?? false;
    if (items.isEmpty && !paused) return const SizedBox.shrink();
    return Column(
      key: const Key('payment-suggestions'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (paused)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s4),
            child: Row(
              key: const Key('payment-sms-paused'),
              children: [
                Icon(AppIcons.warning, size: 18, color: c.textSecondary),
                const SizedBox(width: AppSpacing.s2),
                Expanded(
                  child: Text(
                    l.smsPausedBanner,
                    style: context.text.bodySmall.copyWith(color: c.textSecondary),
                  ),
                ),
                TextButton(
                  key: const Key('payment-sms-fix'),
                  onPressed: () => unawaited(context.push('/account/notifications')),
                  child: Text(l.smsFix),
                ),
              ],
            ),
          ),
        if (items.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.s2, bottom: AppSpacing.s1),
            child: Semantics(
              header: true,
              child: Text(
                l.smsSuggestionsHeader.toUpperCase(),
                style: context.text.labelCaps.copyWith(color: c.textSecondary),
              ),
            ),
          ),
          for (var i = 0; i < items.length; i++)
            PaymentSuggestionRow(suggestion: items[i], showDivider: i < items.length - 1),
          const SizedBox(height: AppSpacing.s4),
        ],
      ],
    );
  }
}

/// One suggestion: the sentence, "HDFCBK SMS · 2:30 pm", and an x to dismiss it. A tap opens the prefilled
/// expense; nothing is saved until Save there.
class PaymentSuggestionRow extends ConsumerWidget {
  const PaymentSuggestionRow({required this.suggestion, this.showDivider = true, super.key});

  final PaymentSuggestion suggestion;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = context.colors;
    final s = suggestion;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final time = unbroken(DateFormat.jm(locale).format(s.occurredAt));
    final caption = '${suggestionSource(l, s)} · $time';
    final sentence = suggestionSentence(l, s);
    void open() => unawaited(context.push(suggestionReviewRoute(s.id)));
    Future<void> dismiss() async {
      final messenger = ScaffoldMessenger.of(context);
      await ref.read(paymentSmsActionsProvider).dismiss(s.id);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.smsDismissed)));
    }

    return Column(
      key: ValueKey('payment-suggestion-${s.id}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: '$sentence, $caption',
                excludeSemantics: true,
                onTap: open,
                child: Pressable(
                  key: ValueKey('payment-suggestion-open-${s.id}'),
                  onTap: open,
                  scale: AppMotion.rowPressScale,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: c.primaryContainer,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(AppIcons.payment, size: 22, color: c.onPrimaryContainer),
                        ),
                        const SizedBox(width: AppSpacing.s3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                sentence,
                                style: context.text.title.w(600).copyWith(color: c.textPrimary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                caption,
                                style: context.text.bodySmall.copyWith(color: c.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.s2),
              child: AppIconButton(
                key: ValueKey('payment-suggestion-dismiss-${s.id}'),
                tooltip: l.smsDismiss,
                icon: const Icon(AppIcons.close),
                onPressed: () => unawaited(dismiss()),
              ),
            ),
          ],
        ),
        if (showDivider) Divider(height: 1, thickness: 1, color: c.divider),
      ],
    );
  }
}
