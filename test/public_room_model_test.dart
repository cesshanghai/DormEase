import 'package:dormease/core/public_room.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> room({
    required bool initialized,
    required bool reliable,
    required List<Map<String, dynamic>> spaces,
  }) =>
      {
        'roomId': 'room-3',
        'roomNumber': '3',
        'capacity': spaces.length,
        'monthlyRate': 1500,
        'status': 'available',
        'inventoryInitialized': initialized,
        'availabilityReliable': reliable,
        'bedspaces': spaces,
      };

  test('only verified available upper/lower spaces can be selected', () {
    final model = PublicRoom.fromMap(room(
      initialized: true,
      reliable: true,
      spaces: const [
        {'bunkNumber': 1, 'position': 'upper', 'status': 'available'},
        {'bunkNumber': 1, 'position': 'lower', 'status': 'occupied'},
        {'bunkNumber': 2, 'position': 'upper', 'status': 'unavailable'},
      ],
    ));

    expect(model.canSelectPreference, isTrue);
    expect(model.availableCount, 1);
    expect(model.hasAvailablePosition('upper'), isTrue);
    expect(model.hasAvailablePosition('lower'), isFalse);
  });

  test('unknown or inconsistent inventory is not offered as available', () {
    final model = PublicRoom.fromMap(room(
      initialized: false,
      reliable: false,
      spaces: const [],
    ));

    expect(model.canSelectPreference, isFalse);
    expect(model.availableCount, 0);
    expect(model.hasAvailablePosition('upper'), isFalse);
  });

  test('invalid public bedspace status fails closed', () {
    expect(
      () => PublicRoom.fromMap(room(
        initialized: true,
        reliable: true,
        spaces: const [
          {'bunkNumber': 1, 'position': 'upper', 'status': 'mystery'},
        ],
      )),
      throwsA(isA<FormatException>()),
    );
  });

  test('public room safely carries presentation data and active occupancy', () {
    final model = PublicRoom.fromMap({
      ...room(
        initialized: true,
        reliable: true,
        spaces: const [
          {'bunkNumber': 1, 'position': 'upper', 'status': 'occupied'},
          {'bunkNumber': 1, 'position': 'lower', 'status': 'available'},
        ],
      ),
      'description': 'Bright shared room.',
      'amenities': ['Wi-Fi', 'Study desk'],
      'coverImageUrl': 'https://res.cloudinary.com/demo/image/upload/cover.jpg',
      'galleryImageUrls': [
        'https://res.cloudinary.com/demo/image/upload/cover.jpg'
      ],
      'activeTenantCount': 1,
    });

    expect(model.description, 'Bright shared room.');
    expect(model.amenities, ['Wi-Fi', 'Study desk']);
    expect(model.coverImageUrl, contains('cover.jpg'));
    expect(model.galleryImageUrls, hasLength(1));
    expect(model.activeTenantCount, 1);
    expect(model.availablePositionCount('lower'), 1);
    expect(model.availablePositionCount('upper'), 0);
  });
}
