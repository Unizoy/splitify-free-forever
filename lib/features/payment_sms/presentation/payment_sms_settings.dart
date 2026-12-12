import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:splitify/features/payment_sms/application/payment_sms_providers.dart';
import 'package:splitify/features/payment_sms/domain/payment_suggestion.dart';
import 'package:splitify/l10n/app_localizations.dart';
import 'package:splitify/ui/components/components.dart';
import 'package:splitify/ui/theme/theme.dart';

/// "Payment SMS" in notification settings: the opt-in switch with what it does, its state (off / on /
/// paused / not in this build) and, when Android blocks the permission, a way to App info. Switching on
/// first explains what is read and kept, then shows Android's SMS dialog; it never switches on without it.
class PaymentSmsSettingsSection extends ConsumerStatefulWidget {
  const PaymentSmsSettingsSection({super.key});

  @override
  ConsumerState<PaymentSmsSettingsSection> createState() => _PaymentSmsSettingsSectionState();
}

class _PaymentSmsSettingsSectionState extends ConsumerState<PaymentSmsSettingsSection> {
  bool _busy = false;

  Future<void> _toggle({required bool on}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final actions = ref.read(paymentSmsActionsProvider);
      if (!on) {
        await actions.disable();
        return;
      }
      final go = await _explain();
      if (!go || !mounted) return;
      final outcome = await actions.enable();
      if (!mounted) return;
      final l = AppLocalizations.of(context);
      switch (outcome) {
        case EnableOutcome.enabled:
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(successSnackBar(l.smsEnabled));
        case EnableOutcome.denied:
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(l.smsDenied)));
        case EnableOutcome.blocked:
          await showPaymentSmsBlockedSheet(context, ref);
        case EnableOutcome.unavailable:
          break;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The disclosure before Android's dialog; true for "Allow SMS access".
  Future<bool> _explain() async {
    final l = AppLocalizations.of(context);
    final ok = await showAppSheet<bool>(
      context,
      title: l.smsDisclosureTitle,
      builder: (sheet) {
        final c = sheet.colors;
        Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.s3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: c.textSecondary),
              const SizedBox(width: AppSpacing.s3),
              Expanded(child: Text(text, style: sheet.text.body)),
            ],
          ),
        );
        return Column(
          key: const Key('payment-sms-disclosure'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.smsDisclosureBody, style: sheet.text.body.copyWith(color: c.textSecondary)),
            const SizedBox(height: AppSpacing.s2),
            point(AppIcons.payment, l.smsDisclosurePoint1),
            point(AppIcons.shieldCheck, l.smsDisclosurePoint2),
            point(AppIcons.checkCircle, l.smsDisclosurePoint3),
            point(AppIcons.settings, l.smsDisclosurePoint4),
            const SizedBox(height: AppSpacing.s6),
            PillButton(
              key: const Key('payment-sms-allow'),
              label: l.smsDisclosureAllow,
              onPressed: () => Navigator.of(sheet).pop(true),
            ),
            const SizedBox(height: AppSpacing.s2),
            PillButton(
              key: const Key('payment-sms-later'),
              label: l.smsDisclosureLater,
              variant: PillVariant.ghost,
              onPressed: () => Navigator.of(sheet).pop(false),
            ),
          ],
        );
      },
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = context.colors;
    final status = ref.watch(paymentSmsStatusProvider).value;
    if (status == null) return const SizedBox.shrink();
    final subtitle = !status.available
        ? l.smsStatusUnavailable
        : status.running
        ? l.smsStatusOn
        : status.paused
        ? l.smsStatusPaused
        : l.smsStatusOff;
    final notes = <String>[
      if (!status.available) l.smsUnavailableBody,
      if (status.running && !status.notificationsAllowed) l.smsNotificationsOff,
      if (status.available && status.testSenders) l.smsTestSenders,
    ];
    // Xiaomi, POCO, Oppo, Vivo and similar phones skip an SMS for an app that is not running unless the person
    // allows it to start in the background; the switch is on App info.
    final autostart = status.running && status.autostartHint;
    return SettingsSection(
      key: const Key('payment-sms-section'),
      title: l.smsSectionTitle,
      footer: status.available ? l.smsFooter : null,
      children: [
        ToggleRow(
          key: const Key('payment-sms-toggle'),
          icon: AppIcons.payment,
          title: l.smsToggleTitle,
          subtitle: subtitle,
          value: status.enabled,
          showDivider: notes.isNotEmpty || status.paused || autostart,
          onChanged: !status.available || _busy ? null : (on) => unawaited(_toggle(on: on)),
        ),
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(AppIcons.info, size: 18, color: c.textSecondary),
                const SizedBox(width: AppSpacing.s2),
                Expanded(
                  child: Text(note, style: context.text.bodySmall.copyWith(color: c.textSecondary)),
                ),
              ],
            ),
          ),
        if (autostart)
          Padding(
            key: const Key('payment-sms-autostart'),
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(AppIcons.info, size: 18, color: c.textSecondary),
                    const SizedBox(width: AppSpacing.s2),
                    Expanded(
                      child: Text(
                        l.smsAutostartNote,
                        style: context.text.bodySmall.copyWith(color: c.textSecondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s3),
                PillButton(
                  key: const Key('payment-sms-autostart-open'),
                  label: l.smsAutostartOpen,
                  icon: AppIcons.settings,
                  size: PillSize.medium,
                  expand: false,
                  onPressed: () => unawaited(ref.read(paymentSmsActionsProvider).openAppSettings()),
                ),
              ],
            ),
          ),
        if (status.paused)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s3),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: PillButton(
                key: const Key('payment-sms-repair'),
                label: status.permission == SmsPermission.blocked
                    ? l.smsOpenSettings
                    : l.smsDisclosureAllow,
                icon: AppIcons.settings,
                size: PillSize.medium,
                expand: false,
                onPressed: () => unawaited(_repair(status)),
              ),
            ),
          ),
      ],
    );
  }

  /// Switched on but the permission is off: ask again, or App info when Android will not ask.
  Future<void> _repair(PaymentSmsStatus status) async {
    if (status.permission == SmsPermission.blocked) {
      await showPaymentSmsBlockedSheet(context, ref);
      return;
    }
    final outcome = await ref.read(paymentSmsActionsProvider).enable();
    if (outcome == EnableOutcome.blocked && mounted) await showPaymentSmsBlockedSheet(context, ref);
  }
}

/// Android will not show the SMS dialog again (or calls it a restricted setting): how to allow it in App info.
Future<void> showPaymentSmsBlockedSheet(BuildContext context, WidgetRef ref) {
  final l = AppLocalizations.of(context);
  return showAppSheet<void>(
    context,
    title: l.smsBlockedTitle,
    builder: (sheet) => Column(
      key: const Key('payment-sms-blocked'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l.smsBlockedBody, style: sheet.text.body),
        const SizedBox(height: AppSpacing.s6),
        PillButton(
          key: const Key('payment-sms-open-settings'),
          label: l.smsOpenSettings,
          icon: AppIcons.settings,
          onPressed: () {
            Navigator.of(sheet).pop();
            unawaited(ref.read(paymentSmsActionsProvider).openAppSettings());
          },
        ),
      ],
    ),
  );
}
