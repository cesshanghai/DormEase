import 'package:flutter_test/flutter_test.dart';

import 'package:dormease/core/services/cloudinary_service.dart';

void main() {
  group('Cloudinary image URL contract', () {
    test('accepts a stored Cloudinary HTTPS asset URL', () {
      expect(
        CloudinaryService.isAllowedImageUrl(
          'https://res.cloudinary.com/dormease/image/upload/proof.jpg',
        ),
        isTrue,
      );
    });

    test('rejects URLs the existing rules or callable would reject', () {
      expect(
        CloudinaryService.isAllowedImageUrl('http://res.cloudinary.com/a.jpg'),
        isFalse,
      );
      expect(
        CloudinaryService.isAllowedImageUrl('https://example.test/a.jpg'),
        isFalse,
      );
      expect(
        CloudinaryService.isAllowedImageUrl('https://res.cloudinary.com/'),
        isFalse,
      );
      expect(
        CloudinaryService.isAllowedImageUrl(
          'https://user@res.cloudinary.com/a.jpg',
        ),
        isFalse,
      );
      expect(
        CloudinaryService.isAllowedImageUrl(
          'https://res.cloudinary.com:443/a.jpg',
        ),
        isFalse,
      );
      expect(
        CloudinaryService.isAllowedImageUrl(
          'https://res.cloudinary.com/${List.filled(2050, "a").join()}',
        ),
        isFalse,
      );
    });
  });
}
