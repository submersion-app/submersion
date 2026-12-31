import 'package:submersion/core/services/accounts/account_display_name.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_location.dart';

/// A linked credentialed endpoint (secret-free). Accounts are instances,
/// not singletons: two S3 endpoints are two accounts. Secrets live in the
/// keychain under [credentialsKey], never in this object or the database.
class ConnectedAccount {
  final String id;
  final AccountKind kind;
  final String label;
  final String? accountIdentifier;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Where an S3 or WebDAV row points, without secrets; null for OAuth kinds
  /// and rows no device has saved or signed in to since v293.
  final AccountLocation? location;

  /// The short name the diver gave the account (issue #3522), synced to
  /// every device; null until they choose one.
  final String? nickname;

  /// The provider's own id for the account this row signed in to (a
  /// Dropbox `account_id`), synced to every device; null until one is
  /// recorded. What tells two accounts apart: [accountIdentifier] is an
  /// email, which several accounts can share.
  final String? providerAccountId;

  const ConnectedAccount({
    required this.id,
    required this.kind,
    required this.label,
    this.accountIdentifier,
    required this.createdAt,
    required this.updatedAt,
    this.location,
    this.nickname,
    this.providerAccountId,
  });

  /// Keychain key for this account's credentials blob.
  String get credentialsKey => 'account_${id}_credentials';

  /// The name the account is shown under: the [nickname], else [label]
  /// with a well-known service's host replaced by its name.
  String get displayName =>
      accountDisplayName(label: label, nickname: nickname);

  ConnectedAccount copyWith({
    String? label,
    String? accountIdentifier,
    DateTime? updatedAt,
    AccountLocation? location,
    String? nickname,
    bool clearNickname = false,
    String? providerAccountId,
  }) {
    return ConnectedAccount(
      id: id,
      kind: kind,
      label: label ?? this.label,
      accountIdentifier: accountIdentifier ?? this.accountIdentifier,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      location: location ?? this.location,
      nickname: clearNickname ? null : (nickname ?? this.nickname),
      providerAccountId: providerAccountId ?? this.providerAccountId,
    );
  }
}
