import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

/// Guards the USB download cables that make Android offer to open the app
/// (issue #5689). File assertions: the operating system reads the filter,
/// so no Dart test can see a cable plugged in.
///
/// The filter must list exactly the cables the libdivecomputer plugin opens
/// over USB serial: one it cannot open would launch the app for nothing, and
/// one it can open but the filter misses would never offer the app.

const _androidNs = 'http://schemas.android.com/apk/res/android';
const _attached = 'android.hardware.usb.action.USB_DEVICE_ATTACHED';

final _pluginAndroid = p.join(
  'packages',
  'libdivecomputer_plugin',
  'android',
  'src',
  'main',
);
final _driverDir = p.join(
  _pluginAndroid,
  'java',
  'com',
  'hoho',
  'android',
  'usbserial',
  'driver',
);

/// The bridge-chip drivers whose stock identifiers the filter lists. Not the
/// CDC-ACM driver (it matches by interface class, so any modem or board), nor
/// the GSM modem or Chrome debug drivers.
const _stockDrivers = [
  'FtdiSerialDriver',
  'Cp21xxSerialDriver',
  'ProlificSerialDriver',
  'Ch34xSerialDriver',
];

String _read(String path) => File(path).readAsStringSync();

Set<String> _filterIds() {
  final doc = XmlDocument.parse(
    _read(
      p.join(
        'android',
        'app',
        'src',
        'main',
        'res',
        'xml',
        'dive_cable_filter.xml',
      ),
    ),
  );
  return {
    for (final d in doc.findAllElements('usb-device'))
      _key(
        int.parse(d.getAttribute('vendor-id')!),
        int.parse(d.getAttribute('product-id')!),
      ),
  };
}

String _key(int vendorId, int productId) =>
    '${vendorId.toRadixString(16).padLeft(4, '0')}:'
    '${productId.toRadixString(16).padLeft(4, '0')}';

int _hex(String text) => int.parse(text.substring(2), radix: 16);

/// The stock identifiers each listed driver's getSupportedDevices names.
Set<String> _stockIds() {
  final constants = <String, int>{
    for (final m in RegExp(
      r'public static final int (\w+) = (0x[0-9a-fA-F]+);',
    ).allMatches(_read(p.join(_driverDir, 'UsbId.java'))))
      m.group(1)!: _hex(m.group(2)!),
  };
  final ids = <String>{};
  for (final driver in _stockDrivers) {
    final source = _read(p.join(_driverDir, '$driver.java'));
    final body = RegExp(
      r'getSupportedDevices\(\)\s*\{(.*?)return supportedDevices;',
      dotAll: true,
    ).firstMatch(source)!.group(1)!;
    for (final put in RegExp(
      r'supportedDevices\.put\(UsbId\.(\w+),\s*new int\[\]\s*\{(.*?)\}\);',
      dotAll: true,
    ).allMatches(body)) {
      final vendor = constants[put.group(1)!]!;
      for (final product in RegExp(r'UsbId\.(\w+)').allMatches(put.group(2)!)) {
        ids.add(_key(vendor, constants[product.group(1)!]!));
      }
    }
  }
  return ids;
}

/// The reprogrammed dive cables in DiveCableIds.kt.
Set<String> _diveCableIds() {
  final source = _read(
    p.join(
      _pluginAndroid,
      'kotlin',
      'com',
      'submersion',
      'libdivecomputer',
      'DiveCableIds.kt',
    ),
  );
  return {
    for (final m in RegExp(
      r'Cable\(\s*(0x[0-9a-fA-F]+),\s*(0x[0-9a-fA-F]+),',
    ).allMatches(source))
      _key(_hex(m.group(1)!), _hex(m.group(2)!)),
  };
}

void main() {
  test('the filter lists exactly the cables the plugin opens', () {
    final stock = _stockIds();
    final cables = _diveCableIds();
    // The parsers found something: an empty set would make this pass on a
    // reformatted source file.
    expect(stock, hasLength(greaterThanOrEqualTo(17)));
    expect(cables, hasLength(greaterThanOrEqualTo(6)));
    expect(_filterIds(), {...stock, ...cables});
  });

  test('the main activity opens for a plugged-in cable', () {
    final manifest = XmlDocument.parse(
      _read(p.join('android', 'app', 'src', 'main', 'AndroidManifest.xml')),
    );
    final activity = manifest
        .findAllElements('activity')
        .singleWhere(
          (a) =>
              a.getAttribute('name', namespaceUri: _androidNs) ==
              '.MainActivity',
        );
    final actions = activity
        .findAllElements('action')
        .map((a) => a.getAttribute('name', namespaceUri: _androidNs));
    expect(actions, contains(_attached));
    final meta = activity
        .findElements('meta-data')
        .where(
          (m) => m.getAttribute('name', namespaceUri: _androidNs) == _attached,
        );
    expect(
      meta.single.getAttribute('resource', namespaceUri: _androidNs),
      '@xml/dive_cable_filter',
    );
  });
}
