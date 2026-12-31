/// Map dive-mode strings emitted by the libdivecomputer plugin
/// ("freedive"/"gauge"/"open_circuit"/"ccr"/"scr") to the app's [DiveMode]
/// codes.
String mapLibdcDiveModeCode(String? mode) {
  switch (mode) {
    case 'open_circuit':
      return 'oc';
    case 'ccr':
      return 'ccr';
    case 'scr':
      return 'scr';
    case 'gauge':
      return 'gauge';
    case 'freedive':
      return 'freedive';
    default:
      return 'oc';
  }
}
