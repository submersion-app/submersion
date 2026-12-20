import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/change_log/change_log_policy.dart';

void main() {
  const pair = {'dive_detail_sections', 'dive_detail_order_customised'};

  test('the dive detail list and flag revert together', () {
    expect(
      changeLogColumnsRevertedWith('diver_settings', 'dive_detail_sections'),
      pair,
    );
    expect(
      changeLogColumnsRevertedWith(
        'diver_settings',
        'dive_detail_order_customised',
      ),
      pair,
    );
  });

  test('any other column reverts alone', () {
    expect(
      changeLogColumnsRevertedWith('diver_settings', 'dive_detail_layout'),
      {'dive_detail_layout'},
    );
    expect(changeLogColumnsRevertedWith('dives', 'notes'), {'notes'});
    // The pairing is the diver settings table's alone.
    expect(changeLogColumnsRevertedWith('sites', 'dive_detail_sections'), {
      'dive_detail_sections',
    });
  });
}
