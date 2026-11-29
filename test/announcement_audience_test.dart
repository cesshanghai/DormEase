import 'package:flutter_test/flutter_test.dart';
import 'package:dormease/core/models.dart';

void main() {
  test('supported announcement audiences are preserved', () {
    expect(announcementAudienceFromValue('public'), 'public');
    expect(announcementAudienceFromValue('tenants'), 'tenants');
    expect(announcementAudienceFromValue('guests'), 'guests');
  });

  test('missing and invalid announcement audiences fail closed', () {
    expect(announcementAudienceFromValue(null), 'unspecified');
    expect(announcementAudienceFromValue('staff'), 'unspecified');
    expect(announcementAudienceFromValue(''), 'unspecified');
    expect(announcementAudienceFromValue(42), 'unspecified');
  });
}
