import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:splitify/data/repositories/profile_repository.dart';
import 'package:splitify/features/account/presentation/profile_form.dart';
import 'package:splitify/features/auth/application/auth_providers.dart';
import 'package:splitify/features/auth/application/pending_join.dart';
import 'package:splitify/features/auth/application/sign_in_controller.dart';
import 'package:splitify/features/auth/presentation/auth_page.dart';
import 'package:splitify/l10n/app_localizations.dart';
import 'package:splitify/ui/components/components.dart';
import 'package:splitify/ui/theme/theme.dart';

/// First sign-in (`/sign-in/profile`), as short as possible (D-033): the name (prefilled from the sign-in)
/// and Continue; the UPI ID stays behind "Add a UPI ID (optional)" until tapped.
class ProfileConfirmScreen extends ConsumerStatefulWidget {
  const ProfileConfirmScreen({super.key});

  @override
  ConsumerState<ProfileConfirmScreen> createState() => _ProfileConfirmScreenState();
}

class _ProfileConfirmScreenState extends ConsumerState<ProfileConfirmScreen> {
  ProfileDraft? _draft;
  bool _saving = false;

  @override
  void dispose() {
    _draft?.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final draft = _draft!;
    if (!draft.validate()) {
      setState(() {});
      return;
    }
    final profile = ref.read(profileProvider).value;
    // An invite opened before sign-in (S-283) opens now instead of Groups.
    String next() => ref.read(pendingJoinProvider).take() ?? '/groups';
    if (profile == null) {
      context.go(next());
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(profileProvider.notifier).save(draft.apply(profile));
      if (mounted) context.go(next());
    } on ProfileFailure {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).needsInternet)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final profile = ref.watch(profileProvider).value;
    final draft = (_draft ??= ProfileDraft(null))..fillOnce(profile);
    final name = draft.name.text.trim();
    return AuthPage(
      title: l.profileConfirmTitle,
      subtitle: l.profileConfirmSubtitle,
      leading: Avatar(
        name: name.isEmpty ? l.you : name,
        seed: profile?.id ?? 'me',
        size: AvatarSize.s96,
        ring: true,
      ),
      children: [
        // S-503: the email code opened the account that already signs in with Google (one-time).
        if (ref.watch(signInControllerProvider.select((s) => s.googleLinked))) ...[
          AuthMessage(l.googleLinkedNotice, error: false),
          const SizedBox(height: AppSpacing.s6),
        ],
        ProfileFields(
          draft: draft,
          showCurrency: false,
          collapseUpi: true,
          onSubmitted: () => unawaited(_continue()),
        ),
        const SizedBox(height: AppSpacing.s8),
        PillButton(
          key: const Key('profile-continue'),
          label: l.continueLabel,
          loading: _saving,
          onPressed: () => unawaited(_continue()),
        ),
      ],
    );
  }
}
