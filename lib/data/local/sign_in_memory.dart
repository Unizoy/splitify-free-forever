import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What this phone remembers about past sign-ins (S-502): which emails signed in with Google here, and which
/// already saw the "linked to your Google account" notice. Emails are kept as SHA-256 hashes only, survive a
/// sign-out (they are what the sign-in screen needs), and the account's own entry goes when it is deleted.
/// Nothing is asked of the server: whether an email has an account is never looked up (no enumeration).
class SignInMemory {
  SignInMemory(this.prefs);

  /// Preference keys; `LocalWipe` keeps them on sign-out.
  static const googleKey = 'sign_in_google_emails';
  static const noticeKey = 'sign_in_google_notice_shown';
  static const Set<String> keys = {googleKey, noticeKey};

  final SharedPreferences prefs;

  static String _id(String email) =>
      sha256.convert(utf8.encode(email.trim().toLowerCase())).toString();

  List<String> _list(String key) => prefs.getStringList(key) ?? const [];

  bool _has(String key, String email) => email.trim().isNotEmpty && _list(key).contains(_id(email));

  Future<void> _add(String key, String? email) async {
    if (email == null || email.trim().isEmpty) return;
    final id = _id(email);
    final list = _list(key);
    if (!list.contains(id)) await prefs.setStringList(key, [...list, id]);
  }

  /// True when [email] signed in with Google on this phone (or its account is linked to Google).
  bool usedGoogle(String email) => _has(googleKey, email);

  Future<void> rememberGoogle(String? email) => _add(googleKey, email);

  /// True when the "linked to your Google account" notice was shown for [email].
  bool noticeShown(String email) => _has(noticeKey, email);

  Future<void> markNoticeShown(String? email) => _add(noticeKey, email);

  /// Forgets [email] (its account was deleted).
  Future<void> forget(String? email) async {
    if (email == null) return;
    final id = _id(email);
    for (final key in keys) {
      final list = _list(key);
      if (list.contains(id)) await prefs.setStringList(key, [...list]..remove(id));
    }
  }
}
