import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:splitify/core/platform/payment_sms.dart';
import 'package:splitify/features/groups/presentation/group_visuals.dart' show confirmAction;
import 'package:splitify/features/payment_sms/application/payment_sms_providers.dart';
import 'package:splitify/l10n/app_localizations.dart';
import 'package:splitify/ui/components/components.dart';
import 'package:splitify/ui/theme/theme.dart';

/// "Payment SMS" in Notification settings: the opt-in switch. Turning it on explains what is read and kept,
/// then Android asks for the SMS permission. Declined or blocked → it stays off and says how to allow it;
/// adding expenses by hand is unaffected. Hidden in builds without the SMS receiver and off Android.
class PaymentSmsSettingsSection extends ConsumerStatefulWidget {
  const PaymentSmsSettingsSection({super.key});

  @override
  ConsumerState<PaymentSmsSettingsSection> createState() => _PaymentSmsSettingsSectionState();
}

class _PaymentSmsSettingsSectionState extends ConsumerState<PaymentSmsSettingsSection> {
  late final AppLifecycleListener _lifecycle;
  bool _busy = false;

  /// The last try to turn it on found the permission blocked.
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    // Coming back from Android's settings: the permission may have changed.
    _lifecycle = AppLifecycleListener(onResume: () => ref.invalidate(paymentSmsStatusProvider));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _toggle({required bool on}) async {
    final l = AppLocalizations.of(context);
    final actions = ref.read(paymentSmsActionsProvider);
    if (!on) {
      setState(() => _busy = true);
      await actions.turnOff();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _blocked = false;
      });
      _say(l.smsOff);
      return;
    }
    final go = await confirmAction(
      context,
      title: l.smsOptInTitle,
      body: l.smsOptInBody,
      confirm: l.smsOptInContinue,
      icon: AppIcons.receipt,
    );
    if (!go || !mounted) return;
    await _allow();
  }

  Future<void> _allow() async {
    final l = AppLocalizations.of(context);
    setState(() => _busy = true);
    final result = await ref.read(paymentSmsActionsProvider).turnOn();
    ref.invalidate(paymentSmsStatusProvider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _blocked = result == SmsTurnOn.blocked;
    });
    switch (result) {
      case SmsTurnOn.on:
        _say(l.smsOn);
      case SmsTurnOn.denied:
        _say(l.smsDenied);
      case SmsTurnOn.blocked:
      case SmsTurnOn.unavailable:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final status = ref.watch(paymentSmsStatusProvider).value;
    if (status == null || !status.available) return const SizedBox.shrink();
    final blocked = status.permission == SmsPermission.blocked && (_blocked || status.paused);
    final needsPermission = status.paused || _blocked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.s6),
        SettingsSection(
          key: const Key('notif-section-sms'),
          title: l.smsSectionTitle,
          footer: l.smsFooter,
          children: [
            ToggleRow(
              key: const Key('notif-sms-toggle'),
              icon: AppIcons.receipt,
              title: l.smsToggleTitle,
              subtitle: l.smsToggleHint,
              value: status.enabled,
              showDivider: false,
              onChanged: _busy ? null : (on) => unawaited(_toggle(on: on)),
            ),
          ],
        ),
        if (needsPermission && status.permission != SmsPermission.granted) ...[
          const SizedBox(height: AppSpacing.s4),
          _PermissionBanner(
            blocked: blocked,
            paused: status.paused,
            onAllow: _busy ? null : () => unawaited(_allow()),
            onOpenSettings: () => unawaited(ref.read(paymentSmsActionsProvider).openAppSettings()),
          ),
        ],
      ],
    );
  }
}

/// Why SMS can't be read and the one way forward: ask again, or Android's App info page.
class _PermissionBanner extends StatelessWidget {
  const _PermissionBanner({
    required this.blocked,
    required this.paused,
    required this.onAllow,
    required this.onOpenSettings,
  });

  final bool blocked;
  final bool paused;
  final VoidCallback? onAllow;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = context.colors;
    final text = [if (paused) l.smsPausedBody, if (blocked) l.smsBlocked].join('\n\n');
    return Container(
      key: const Key('notif-sms-banner'),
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
                child: Text(text, style: context.text.body.copyWith(color: c.onPrimaryContainer)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          if (blocked)
            PillButton(
              key: const Key('notif-sms-open-settings'),
              label: l.notifOpenSettings,
              icon: AppIcons.settings,
              size: PillSize.medium,
              expand: false,
              onPressed: onOpenSettings,
            )
          else
            PillButton(
              key: const Key('notif-sms-allow'),
              label: l.smsAllow,
              icon: AppIcons.receipt,
              size: PillSize.medium,
              expand: false,
              onPressed: onAllow,
            ),
        ],
      ),
    );
  }
}
