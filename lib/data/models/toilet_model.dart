/// 요청은 성공했지만 서버에 그 화장실이 없다. 통신 실패와 구분한다.
class ToiletNotFoundException implements Exception {
  final int seq;

  const ToiletNotFoundException(this.seq);

  @override
  String toString() => 'ToiletNotFoundException(seq: $seq)';
}

class ToiletModel {
  final int? seq;
  final String? name;
  final double? latitude;
  final double? longitude;
  final String? address;
  final String? si;
  final String? gungu;
  final String? openTime;
  final String? closeTime;
  final String? toiletType;
  final int? countMan;
  final int? countWomen;
  final String? babyYn;
  final String? unusualYn;
  final String? cctvYn;
  final String? alarmYn;
  final String? pwdYn;
  final String? openYn;
  final String? etc;

  const ToiletModel({
    this.seq,
    this.name,
    this.latitude,
    this.longitude,
    this.address,
    this.si,
    this.gungu,
    this.openTime,
    this.closeTime,
    this.toiletType,
    this.countMan,
    this.countWomen,
    this.babyYn,
    this.unusualYn,
    this.cctvYn,
    this.alarmYn,
    this.pwdYn,
    this.openYn,
    this.etc,
  });

  factory ToiletModel.fromJson(Map<String, dynamic> json) {
    return ToiletModel(
      seq: int.tryParse((json['seq'] ?? json['SEQ'])?.toString() ?? ''),
      name: (json['name'] ?? json['NAME'])?.toString(),
      latitude: double.tryParse((json['latitude'] ?? json['LATITUDE'])?.toString() ?? ''),
      longitude: double.tryParse((json['longitude'] ?? json['LONGITUDE'])?.toString() ?? ''),
      address: (json['address'] ?? json['ADDRESS'])?.toString(),
      si: (json['si'] ?? json['SI'])?.toString(),
      gungu: (json['gungu'] ?? json['GUNGU'])?.toString(),
      openTime: (json['openTime'] ?? json['open_time'] ?? json['OPEN_TIME'])?.toString(),
      closeTime: (json['closeTime'] ?? json['close_time'] ?? json['CLOSE_TIME'])?.toString(),
      toiletType: (json['toiletType'] ?? json['toilet_type'] ?? json['TOILET_TYPE'])?.toString(),
      countMan: int.tryParse((json['countMan'] ?? json['count_man'] ?? json['COUNT_MAN'])?.toString() ?? ''),
      countWomen: int.tryParse((json['countWomen'] ?? json['count_women'] ?? json['COUNT_WOMEN'])?.toString() ?? ''),
      babyYn: (json['babyYn'] ?? json['baby_yn'] ?? json['BABY_YN'])?.toString(),
      unusualYn: (json['unusualYn'] ?? json['unusual_yn'] ?? json['UNUSUAL_YN'])?.toString(),
      cctvYn: (json['cctvYn'] ?? json['cctv_yn'] ?? json['CCTV_YN'])?.toString(),
      alarmYn: (json['alarmYn'] ?? json['alarm_yn'] ?? json['ALARM_YN'])?.toString(),
      pwdYn: (json['pwdYn'] ?? json['pwd_yn'] ?? json['PWD_YN'])?.toString(),
      openYn: (json['openYn'] ?? json['open_yn'] ?? json['OPEN_YN'])?.toString(),
      etc: (json['etc'] ?? json['ETC'])?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'seq': seq,
        'name': name,
        'latitude': latitude,
        'longitude': longitude,
        'address': address,
        'si': si,
        'gungu': gungu,
        'openTime': openTime,
        'closeTime': closeTime,
        'toiletType': toiletType,
        'countMan': countMan,
        'countWomen': countWomen,
        'babyYn': babyYn,
        'unusualYn': unusualYn,
        'cctvYn': cctvYn,
        'alarmYn': alarmYn,
        'pwdYn': pwdYn,
        'openYn': openYn,
        'etc': etc,
      };
}
