class Memory {
  final String id, title, city, category, content, mood;
  final DateTime date;
  final double lat, lng;
  final int rating;
  const Memory({required this.id, required this.title, required this.city,
    required this.category, required this.content, required this.mood,
    required this.date, required this.lat, required this.lng, required this.rating});
  ({double latitude, double longitude}) get point =>
      (latitude: lat, longitude: lng);
  Map<String, dynamic> toJson() => {'id':id,'title':title,'city':city,
    'category':category,'content':content,'mood':mood,'date':date.toIso8601String(),
    'lat':lat,'lng':lng,'rating':rating};
  factory Memory.fromJson(Map<String,dynamic> j) => Memory(
    id:j['id'] as String,title:j['title'] as String,city:j['city'] as String,
    category:j['category'] as String,content:j['content'] as String,mood:j['mood'] as String,
    date:DateTime.parse(j['date'] as String),lat:(j['lat'] as num).toDouble(),
    lng:(j['lng'] as num).toDouble(),rating:j['rating'] as int);
  bool matches(String q) => '$title $city $category $content $mood'.toLowerCase().contains(q.toLowerCase().trim());
}

List<Memory> sampleMemories() {
  final y = DateTime.now().year;
  return [
    Memory(id:'demo1', title:'Coffee and books', city:'Ankara', category:'Everyday', content:'A slow morning with a good book and warm coffee.', mood:'Calm', date:DateTime(y,12,10),lat:39.91,lng:32.85,rating:5),
    Memory(id:'demo2', title:'Old town walk', city:'İstanbul',category:'Culture',content:'Found a little street full of bookstores and spent the afternoon exploring.',mood:'Happy',date:DateTime(y,10,21),lat:41.0082,lng:28.9784,rating:5),
    Memory(id:'demo3',title:'Sunset by the sea',city:'İzmir',category:'Travel',content:'Watched the sun go down with friends by the water.',mood:'Nostalgic',date:DateTime(y,7,22),lat:38.4237,lng:27.1428,rating:4),
    Memory(id:'demo4',title:'Mountain morning',city:'Nevşehir',category:'Travel',content:'Woke up early to see the hills glowing in the morning light.',mood:'Excited',date:DateTime(y,7,8),lat:38.6431,lng:34.8289,rating:5),
    Memory(id:'demo5',title:'A quiet garden',city:'Ankara',category:'Nature',content:'Walked through the garden after a busy week. Spring was just beginning.',mood:'Calm',date:DateTime(y,3,18),lat:39.9334,lng:32.8597,rating:4),
  ];
}
