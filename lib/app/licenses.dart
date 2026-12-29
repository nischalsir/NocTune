import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Adds the licences of bundled code and fonts that don't come from a pub
/// package, so they appear on the app's open-source licences page alongside
/// everything Flutter lists automatically.
void registerBundledLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (name, asset) in const [
      ('SpotiFLAC-Mobile', 'assets/licenses/SpotiFLAC-Mobile-MIT.txt'),
      ('Mornye', 'assets/licenses/Mornye-LGPL-3.0.txt'),
      ('Inter (typeface)', 'assets/licenses/Inter-OFL.txt'),
      ('FFmpeg', 'assets/licenses/FFmpeg-LGPL-2.1.txt'),
      (
        'AndroidX Media (media3)',
        'assets/licenses/AndroidX-Media-Apache-2.0.txt',
      ),
    ]) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString(asset));
    }
  });
}
