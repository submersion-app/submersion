/// Hands files to a browser's user as downloads, large ones included (issue
/// #4169). Native builds have the share sheet, so their variant refuses.
library;

import 'package:submersion/core/platform/browser_downloads_io.dart'
    if (dart.library.js_interop) 'package:submersion/core/platform/browser_downloads_web.dart'
    as platform;
import 'package:submersion/core/platform/browser_downloads_model.dart';

export 'package:submersion/core/platform/browser_downloads_model.dart';

/// This platform's downloads.
BrowserDownloads createBrowserDownloads() => platform.createBrowserDownloads();
