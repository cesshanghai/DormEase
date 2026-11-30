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

  /// Optional LAN-accessible base URL for room QR codes in local/hybrid web
  /// runs. Set this to the Admin web server's LAN origin (for example,
  /// `http://192.168.1.20:8085`) when printing/scanning QRs on another device.
  /// It is intentionally ignored for hosted/production QR codes.
  static const String roomQrBaseUrl = String.fromEnvironment(
    'ROOM_QR_BASE_URL',
  );

  /// In emulator or hybrid-Functions-emulator mode, room QR codes stay on the
  /// active web origin rather than sending local QA users to the hosted URL.
  static String portalBaseUrlForMode({
    required bool useEmulators,
    bool useFunctionsEmulator = false,
    required String webOrigin,
    String roomQrBaseUrlOverride = roomQrBaseUrl,
  }) {
    final localMode = useEmulators || useFunctionsEmulator;
    if (!localMode) return portalBaseUrl;

    final lanBase = roomQrBaseUrlOverride.trim().replaceFirst(
      RegExp(r'/+$'),
      '',
    );
    if (lanBase.isNotEmpty) return lanBase;
    return webOrigin.isNotEmpty ? webOrigin : portalBaseUrl;
  }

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
