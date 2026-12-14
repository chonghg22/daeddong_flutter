class MyToilet {
  const MyToilet({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.name,
    required this.memo,
  });

  factory MyToilet.fromJson(Map<String, dynamic> json) => MyToilet(
    id: json['id'] as String,
    latitude: (json['lat'] as num).toDouble(),
    longitude: (json['lng'] as num).toDouble(),
    name: json['name'] as String,
    memo: json['memo'] as String,
  );

  final String id;
  final double latitude;
  final double longitude;
  final String name;
  final String memo;

  bool get hasMemo => memo.isNotEmpty;

  bool sameContents(MyToilet other) =>
      name == other.name &&
      memo == other.memo &&
      latitude == other.latitude &&
      longitude == other.longitude;

  Map<String, Object> toJson() => {
    'id': id,
    'lat': latitude,
    'lng': longitude,
    'name': name,
    'memo': memo,
  };
}

List<MyToilet> searchMyToilets(List<MyToilet> places, String query) {
  final name = query.trim().toLowerCase();
  return places
      .where((place) => place.name.toLowerCase().contains(name))
      .toList();
}
