import 'dart:typed_data';

class Photo {
  final String id;
  final String title;
  final String category;
  final DateTime date;
  final List<String> tags;
  final int? tile;
  final Uint8List? bytes;
  final bool favorite;
  final String? remoteUrl,caption,sourceId;
  bool get remote => remoteUrl != null;

  const Photo({required this.id, required this.title, required this.category,
    required this.date, required this.tags, this.tile, this.bytes, this.remoteUrl,this.caption,this.sourceId,this.favorite = false});
  bool get demo => tile != null;
  Photo copyWith({String? title, String? category, List<String>? tags, bool? favorite}) =>
    Photo(id:id,title:title??this.title,category:category??this.category,date:date,
      tags:tags??this.tags,tile:tile,bytes:bytes,remoteUrl:remoteUrl,caption:caption,sourceId:sourceId,favorite:favorite??this.favorite);
}

const categories = ['Seyahat','Günlük yaşam','Hayvanlar','Arkadaşlar','Doğa','Sinema','Stil','Diğer'];

List<Photo> demoPhotos() {
  final y = DateTime.now().year;
  return [
    Photo(id:'p0',title:'Deniz kenarında bir yaz günü',category:'Seyahat',date:DateTime(y,7,16),tags:['deniz','yaz','sahil','tekne','mavi','tatil','sea','summer','beach'],tile:0),
    Photo(id:'p1',title:'Kahve ve kitap',category:'Günlük yaşam',date:DateTime(y,12,13),tags:['kahve','kitap','kafe','coffee','book'],tile:1,favorite:true),
    Photo(id:'p2',title:'Güneşte uyuyan kedi',category:'Hayvanlar',date:DateTime(y,11,8),tags:['kedi','turuncu','hayvan','cat','pet'],tile:2,favorite:true),
    Photo(id:'p3',title:'Arkadaşlarla gün batımı',category:'Arkadaşlar',date:DateTime(y,8,22),tags:['arkadaş','arkadaşlar','gün batımı','yaz','deniz','sahil','sunset','friends','summer','beach'],tile:3),
    Photo(id:'p4',title:'Ormanda yürüyüş',category:'Doğa',date:DateTime(y,9,3),tags:['orman','dağ','göl','yeşil','doğa','forest','mountain','lake'],tile:4),
    Photo(id:'p5',title:'Sinema gecesi',category:'Sinema',date:DateTime(y,12,18),tags:['sinema','film','kırmızı','koltuk','cinema','movie'],tile:5),
    Photo(id:'p6',title:'Beyaz laleler',category:'Günlük yaşam',date:DateTime(y,4,21),tags:['beyaz','lale','çiçek','flowers','tulip'],tile:6,favorite:true),
    Photo(id:'p7',title:'İstanbul sokakları',category:'Seyahat',date:DateTime(y,6,8),tags:['istanbul','galata','şehir','seyahat','travel','city'],tile:7),
    Photo(id:'p8',title:'Bordo kombin',category:'Stil',date:DateTime(y,12,12),tags:['bordo','kazak','etek','bot','kıyafet','outfit','fashion'],tile:8),
  ];
}

String normalize(String text) => text.toLowerCase().replaceAll('ı','i').replaceAll('İ','i').replaceAll('ş','s').replaceAll('ğ','g').replaceAll('ü','u').replaceAll('ö','o').replaceAll('ç','c').replaceAll('\u0307','');

/// An explicit local baseline, not a model. Useful for UI testing and future AI comparison.
List<Photo> searchPhotos(Iterable<Photo> photos, String query) {
  const ignore = {'bir','ve','ile','olan','oldugum','fotograf','fotograflar','fotograflari','fotograflarim','resim','resimler','bul','goster','cektigim','cekilen','gecen','kenarinda','icinde','the','a','with','photos','photo','of','my'};
  final words = normalize(query).split(RegExp(r'[^a-z0-9]+')).where((w)=>w.isNotEmpty&&!ignore.contains(w)).toSet();
  if(query.trim().isEmpty)return photos.toList();
  if(words.isEmpty)return [];
  final scored = <(Photo,int)>[];
  for(final p in photos) {
    final text = normalize('${p.title} ${p.category} ${p.tags.join(' ')} ${p.date.year}');
    final score=words.where((w)=>text.contains(w)).length;
    if(score>0)scored.add((p,score));
  }
  scored.sort((a,b){final score=b.$2.compareTo(a.$2);return score!=0?score:b.$1.date.compareTo(a.$1.date);});
  return scored.map((x)=>x.$1).toList();
}
