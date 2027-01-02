import 'package:flutter_test/flutter_test.dart';
import 'package:memora/memory.dart';

void main() {
  test('memory coordinates keep their order through JSON round trips', () {
    final original = sampleMemories().first;
    final restored = Memory.fromJson(original.toJson());

    expect(restored.point.latitude, original.lat);
    expect(restored.point.longitude, original.lng);
  });
}
