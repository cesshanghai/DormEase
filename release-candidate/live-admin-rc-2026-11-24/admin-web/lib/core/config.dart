/// Cloudinary settings (image storage).
///
/// 1. Create a free account at https://cloudinary.com and copy your **Cloud name**.
/// 2. Settings -> Upload -> Upload presets -> Add upload preset:
///    Signing mode = **Unsigned**, Folder = dormease, then copy the preset name.
/// 3. Paste both values below.
class AppConfig {
  /// The public web address of the DormEase website (Firebase Hosting).
  /// Room QR codes are built from it, so a phone can open them from anywhere.
  /// No "/" at the end. Leave it empty only for local testing on your own PC
  /// (a QR made with "localhost" cannot be opened by a phone).
  static const String portalBaseUrl = 'https://dormease-1e968.web.app';

  /// In emulator mode room QR codes must stay on the Admin web origin rather
  /// than silently sending QA users to the live portal.
  static String portalBaseUrlForMode({
    required bool useEmulators,
    required String webOrigin,
  }) =>
      useEmulators ? webOrigin : portalBaseUrl;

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
