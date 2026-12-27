import 'package:flutter_test/flutter_test.dart';
import 'package:memora/photo.dart';

void main() {
  test('demo gallery has all nine cells', () {
    final photos=demoPhotos();
    expect(photos.length,9);
    expect(photos.map((p)=>p.tile).toSet().length,9);
  });
  test('Turkish keyword search ranks matching photos', () {
    final photos=demoPhotos();
    expect(searchPhotos(photos,'kedi').first.id,'p2');
    expect(searchPhotos(photos,'arkadaşlarla gün batımı').first.id,'p3');
    expect(searchPhotos(photos,'uzay gemisi'),isEmpty);
  });
  test('favorite update preserves ID and tags', () {
    final p=demoPhotos().first;
    final next=p.copyWith(favorite:true);
    expect(next.id,p.id);
    expect(next.tags,p.tags);
    expect(next.favorite,isTrue);
  });
}
