import 'package:equatable/equatable.dart';

/// Whether a question was answered, and if not, why.
enum VoiceAnswerKind {
  answered,

  /// The logbook was read, and it has no dives (or no diver).
  noDives,

  /// App Lock is on, the phone is locked, or the database key is missing.
  locked,

  /// The app is showing the sample logbook.
  demoMode,

  /// The logbook could not be read. Never means that it is empty.
  unreadable,

  /// The logbook is in a chosen folder that iOS will not open from here.
  folderUnreachable,

  /// The app has to be opened once to upgrade the database.
  upgradePending,
}

/// What a voice assistant says back.
class VoiceAnswer extends Equatable {
  const VoiceAnswer(this.kind, this.text);

  final VoiceAnswerKind kind;

  /// A whole sentence in the diver's language, ready to be spoken.
  final String text;

  @override
  List<Object?> get props => [kind, text];
}
