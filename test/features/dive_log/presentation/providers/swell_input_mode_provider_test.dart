import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/dive_log/presentation/providers/swell_input_mode_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';

/// The swell input a dive with no swell opens with (issue #5197).
void main() {
  test('starts at Range when nothing is stored', () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = SwellInputModeNotifier(
      await SharedPreferences.getInstance(),
    );
    expect(notifier.state, SwellInputMode.range);
  });

  test('remembers the last mode saved with', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await SwellInputModeNotifier(prefs).remember(SwellInputMode.precise);
    expect(SwellInputModeNotifier(prefs).state, SwellInputMode.precise);
  });

  test('an unknown stored value falls back to Range', () async {
    SharedPreferences.setMockInitialValues({
      'dive_edit_swell_input_mode': 'guess',
    });
    final notifier = SwellInputModeNotifier(
      await SharedPreferences.getInstance(),
    );
    expect(notifier.state, SwellInputMode.range);
  });
}
