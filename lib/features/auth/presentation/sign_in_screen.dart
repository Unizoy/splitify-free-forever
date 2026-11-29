import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:splitify/features/auth/application/auth_providers.dart';
import 'package:splitify/features/auth/application/pending_join.dart';
import 'package:splitify/features/auth/application/sign_in_controller.dart';
import 'package:splitify/features/auth/presentation/auth_page.dart';
import 'package:splitify/l10n/app_localizations.dart';
import 'package:splitify/ui/components/components.dart';
import 'package:splitify/ui/theme/theme.dart';

/// Sign-in (`/sign-in`, 532 + 602): Google pill, "or", email underline field
/// and "Send code"; "Developer sign-in" in debug builds only.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();

  /// The Google sheet is open: the spinner goes on the Google button, not on "Send code".
  bool _googleBusy = false;

  @override
  void initState() {
    super.initState();
    _email.text = ref.read(signInControllerProvider).email;
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final ok = await ref.read(signInControllerProvider.notifier).sendCode(_email.text);
    if (!ok || !mounted) return;
    await context.push(
      Uri(path: '/sign-in/code', queryParameters: {'email': _email.text.trim()}).toString(),
    );
  }

  Future<void> _google() async {
    if (!ref.read(googleConfiguredProvider)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).googleSoon)));
      return;
    }
    setState(() => _googleBusy = true);
    try {
      await ref.read(signInControllerProvider.notifier).google();
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = context.colors;
    final state = ref.watch(signInControllerProvider);
    final google = ref.watch(googleConfiguredProvider);
    final failure = state.failure;
    final googleFailure = state.googleFailure;
    // S-502: this email signed in with Google on this phone before (no server lookup).
    final usedGoogle = google && ref.read(signInMemoryProvider).usedGoogle(_email.text);
    return AuthPage(
      title: l.signInTitle,
      // Opened from an invite (S-283): say the group opens right after.
      subtitle: switch (ref.read(pendingJoinProvider)) {
        final p when p.forFriend => l.qaSignInToAddFriend,
        final p when p.waiting => l.signInToJoin,
        _ => l.signInSubtitle,
      },
      // Welcome pushes sign-in (S-284): back runs the shared-axis pop; a deep link has nothing below.
      onBack: () => context.canPop() ? context.pop() : context.go('/welcome'),
      children: [
        PillButton(
          key: const Key('sign-in-google'),
          label: l.continueWithGoogle,
          leading: const GoogleMark(),
          variant: PillVariant.outline,
          loading: _googleBusy,
          onPressed: state.busy ? null : _google,
        ),
        if (googleFailure != null) AuthMessage(googleFailureText(l, googleFailure)),
        if (!google) ...[
          const SizedBox(height: AppSpacing.s2),
          Center(
            child: StatusPill(label: l.googleNotSetUp, icon: AppIcons.info),
          ),
        ],
        const SizedBox(height: AppSpacing.s6),
        Row(
          children: [
            Expanded(child: DashedDivider(color: c.border)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s3),
              child: Text(
                l.orDivider.toUpperCase(),
                style: context.text.labelCaps.copyWith(color: c.textSecondary),
              ),
            ),
            Expanded(child: DashedDivider(color: c.border)),
          ],
        ),
        const SizedBox(height: AppSpacing.s4),
        UnderlineField(
          key: const Key('sign-in-email'),
          label: l.emailLabel,
          hint: l.emailHint,
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.send,
          onChanged: (_) {
            ref.read(signInControllerProvider.notifier).clearFailure();
            setState(() {});
          },
          onSubmitted: (_) => _send(),
          errorText: failure == null ? null : authFailureText(l, failure),
        ),
        if (usedGoogle) ...[
          AuthMessage(l.signInUsedGoogleHint, error: false),
          const SizedBox(height: AppSpacing.s3),
          PillButton(
            key: const Key('sign-in-google-hint'),
            label: l.continueWithGoogle,
            leading: const GoogleMark(),
            variant: PillVariant.outline,
            size: PillSize.medium,
            loading: _googleBusy,
            onPressed: state.busy ? null : _google,
          ),
        ],
        const SizedBox(height: AppSpacing.s6),
        PillButton(
          key: const Key('sign-in-send'),
          label: l.sendCode,
          loading: state.busy && !_googleBusy,
          onPressed: _googleBusy ? null : _send,
        ),
        if (ref.watch(devLoginProvider)) ...[
          const SizedBox(height: AppSpacing.s4),
          PillButton(
            key: const Key('sign-in-dev'),
            label: l.devSignIn,
            icon: AppIcons.device,
            variant: PillVariant.ghost,
            onPressed: () => context.push('/debug/login'),
          ),
        ],
      ],
    );
  }
}
