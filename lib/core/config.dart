/// Cloudinary settings (image storage).
///
/// 1. Create a free account at https://cloudinary.com and copy your **Cloud name**.
/// 2. Settings -> Upload -> Upload presets -> Add upload preset:
///    Signing mode = **Unsigned**, Folder = dormease, then copy the preset name.
/// 3. Paste both values below.
class AppConfig {
  /// The public web address of the DormEase website (Firebase Hosting).
  /// Room QR codes are built from it, so a phone can open them from anywhere.
  /// No "/" at the end. Can be overridden with --dart-define=PORTAL_BASE_URL=...
  static const String portalBaseUrl = String.fromEnvironment(
    'PORTAL_BASE_URL',
    defaultValue: 'https://dormease-1e968.web.app',
  );

  /// In emulator or hybrid-Functions-emulator mode, room QR codes stay on the
  /// active web origin rather than sending local QA users to the hosted URL.
  static String portalBaseUrlForMode({
    required bool useEmulators,
    bool useFunctionsEmulator = false,
    required String webOrigin,
  }) =>
      (useEmulators || useFunctionsEmulator) && webOrigin.isNotEmpty
          ? webOrigin
          : portalBaseUrl;

  static const cloudName = 'dhhyy5czz';
  static const uploadPreset = 'dormease_unsigned';
}

/// Business details printed on every Official Receipt. Edit these to match your booklet.
class ReceiptInfo {
  static const String business = 'C. NARCISO BUILDING';
  static const String address = 'San Vicente, Urdaneta City, Pangasinan';
  static const String proprietor = 'CONCHITA C. NARCISO - Prop.';
  static const String tin = 'Non VAT Reg. TIN: 297-740-608-000';
  static const List<String> printerLines = [
    'ORAZA PRINTING PRESS, Urdaneta City',
    'BIR Auth. No. OCN 4AU0000701327 9-01-10',
    '25 Bkts. (50x2) SN: 0001-1250',
  ];
}
