import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:splitify/core/money/money_formatter.dart';
import 'package:splitify/core/platform/payment_sms.dart';
import 'package:splitify/data/data_providers.dart' show clockProvider;
import 'package:splitify/features/activity/presentation/activity_feed.dart' show activityDay;
import 'package:splitify/features/expenses/presentation/expense_copy.dart' show unbroken;
import 'package:splitify/features/expenses/presentation/expense_routes.dart';
import 'package:splitify/features/payment_sms/application/payment_sms_providers.dart';
import 'package:splitify/l10n/app_localizations.dart';
import 'package:splitify/ui/components/components.dart';
import 'package:splitify/ui/theme/theme.dart';

/// "Paid ₹250.50 to Test Shop. Add this expense?" (or without the payee when the SMS names none).
String suggestionText(AppLocalizations l, PaymentSuggestion s) {
  final amount = MoneyFormatter.list.format(s.amount, s.currency);
  final payee = s.payee;
  return payee == null ? l.smsSuggestionPaid(amount) : l.smsSuggestionPaidTo(amount, payee);
}

/// "Payments to add" at the top of Notifications: payments read from bank / UPI debit SMS on this phone,
/// waiting until the person adds them (opens the prefilled editor) or says "Not an expense". Also says when
/// suggestions are paused because Android took the SMS permission away. Nothing shows when there is neither.
class PaymentSuggestionsSection extends ConsumerStatefulWidget {
  const PaymentSuggestionsSection({super.key});

  @override
  ConsumerState<PaymentSuggestionsSection> createState() => _PaymentSuggestionsSectionState();
}

class _PaymentSuggestionsSectionState extends ConsumerState<PaymentSuggestionsSection> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // SMS may have arrived, or the permission changed in Android's settings, while Splitify was away.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref
          ..invalidate(paymentSmsStatusProvider)
          ..invalidate(paymentSuggestionsProvider);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _dismiss(PaymentSuggestion s) async {
    final messenger = ScaffoldMessenger.of(context);
    final l = AppLocalizations.of(context);
    await ref.read(paymentSmsActionsProvider).dismiss(s.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l.smsSuggestionDismissed)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final paused = ref.watch(paymentSmsStatusProvider).value?.paused ?? false;
    final items = ref.watch(paymentSuggestionsProvider).value ?? const <PaymentSuggestion>[];
    if (items.isEmpty && !paused) return const SizedBox.shrink();
    return Padding(
      key: const Key('sms-suggestions'),
      padding: const EdgeInsets.only(bottom: AppSpacing.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (paused) const SmsPausedCard(),
          if (paused && items.isNotEmpty) const SizedBox(height: AppSpacing.s4),
          if (items.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.s2, bottom: AppSpacing.s1),
              child: Semantics(
                header: true,
                child: Text(
                  l.smsSuggestionsTitle.toUpperCase(),
                  style: context.text.labelCaps.copyWith(color: context.colors.textSecondary),
                ),
              ),
            ),
            for (var i = 0; i < items.length; i++)
              PaymentSuggestionRow(
                suggestion: items[i],
                showDivider: i < items.length - 1,
                onTap: () => unawaited(context.push(ExpenseRoutes.fromSuggestion(items[i].id))),
                onDismiss: () => unawaited(_dismiss(items[i])),
              ),
          ],
        ],
      ),
    );
  }
}

/// One suggestion: receipt badge, "Paid ₹250.50 to Test Shop. Add this expense?", "From a payment SMS · Today,
/// 10:15 am", and an × for "Not an expense".
class PaymentSuggestionRow extends ConsumerWidget {
  const PaymentSuggestionRow({
    required this.suggestion,
    required this.onTap,
    required this.onDismiss,
    this.showDivider = true,
    super.key,
  });

  final PaymentSuggestion suggestion;
  final VoidCallback onTap;
  final VoidCallback onDismiss;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = context.colors;
    final s = suggestion;
    final today = ref.watch(clockProvider).now();
    final time = unbroken(
      DateFormat.jm(Localizations.localeOf(context).toLanguageTag()).format(s.receivedAt),
    );
    final caption = l.smsSuggestionCaption('${activityDay(context, s.receivedAt, today)}, $time');
    final text = suggestionText(l, s);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: '$text, $caption',
                excludeSemantics: true,
                onTap: onTap,
                child: Pressable(
                  key: ValueKey('sms-suggestion-${s.id}'),
                  onTap: onTap,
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
                          child: Icon(AppIcons.receipt, size: 22, color: c.onPrimaryContainer),
                        ),
                        const SizedBox(width: AppSpacing.s3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                text,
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
                key: ValueKey('sms-dismiss-${s.id}'),
                tooltip: l.smsSuggestionDismiss,
                icon: const Icon(AppIcons.close),
                onPressed: onDismiss,
              ),
            ),
          ],
        ),
        if (showDivider) Divider(height: 1, thickness: 1, color: c.divider),
      ],
    );
  }
}

/// "Payment SMS suggestions are paused": on, but Android no longer lets Splitify receive SMS.
class SmsPausedCard extends StatelessWidget {
  const SmsPausedCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = context.colors;
    return Container(
      key: const Key('sms-paused'),
      padding: const EdgeInsets.all(AppSpacing.s4),
      decoration: BoxDecoration(color: c.primaryContainer, borderRadius: AppRadii.all24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.info, size: 22, color: c.onPrimaryContainer),
              const SizedBox(width: AppSpacing.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.smsPausedTitle,
                      style: context.text.title.copyWith(color: c.onPrimaryContainer),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l.smsPausedBody,
                      style: context.text.body.copyWith(color: c.onPrimaryContainer),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          PillButton(
            key: const Key('sms-paused-fix'),
            label: l.smsFix,
            icon: AppIcons.settings,
            size: PillSize.medium,
            expand: false,
            onPressed: () => unawaited(context.push('/account/notifications')),
          ),
        ],
      ),
    );
  }
}
