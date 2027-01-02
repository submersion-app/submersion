import 'package:submersion/features/problem_report/data/debug_log/masked_text.dart';

/// Masks the serial numbers that the logbook does not have: of a buddy's
/// computer, or of one that was deleted or refused.
///
/// Comes after the names of the logbook, so that a computer in it keeps its
/// label. [message] is the first line of the entry as it was logged.
void applySerialRules(MaskedText text, String message) {
  String label(Match _) => '[serial]';
  text.replaceAll(_named, label, hints: const ['erial', 'record holds ']);
  if (_matched.hasMatch(message)) {
    text.replaceAll(_numberBeforeModel, label);
  } else if (_advertised.hasMatch(message)) {
    text.replaceAll(_number, label);
  }
}

/// What follows the word. A serial number has a digit or is all in capitals,
/// unlike in "serial port" and "no serial reported". Only zeros mean that the
/// computer told none.
final _named = RegExp(
  r'(?<="serial:)[^"\n]+(?=")'
  r'|(?<=\b[Ss]erial(?: number)?(?:[ =:]|: )|the record holds |is unit ID )'
  r'(?!0+(?![\w-]))(?=[\w-]*\d|[A-Z-]{4,}(?![\w-]))[\w-]+(?:[./:][\w-]+)*',
);

/// Lines with the name a computer advertises. It can have the serial number
/// in it, as "FQ001124" and "EON Core 1234567" do.
final _matched = RegExp('^Matched (?:peripheral|device) ');
final _advertised = RegExp(
  '^(?:Model-code matched |Discovered |Downloaded from '
  '|Peripheral resolved: |nativeDownloadRun: |ioctl BLE_GET_NAME )'
  '|; downloading from the only ',
);

/// The number of the model stays: it tells which computer this is.
final _number = RegExp(r'(?<!\d|model=)\d{5,}');
final _numberBeforeModel = RegExp(r'(?<!\d)\d{5,}(?=[^\n]{0,300}? -> )');
