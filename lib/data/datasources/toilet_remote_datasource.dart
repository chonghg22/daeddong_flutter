import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:daeddong/data/models/toilet_model.dart';

class ToiletRemoteDataSource {
  final SupabaseClient? _client;

  ToiletRemoteDataSource([this._client]);

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<List<ToiletModel>> getToiletList({
    required double latitude,
    required double longitude,
    required double distance,
  }) async {
    if (latitude == 0 || longitude == 0 || distance <= 0) {
      throw Exception('유효하지 않은 위치 또는 거리 값입니다.');
    }

    debugPrint('[Supabase] get_nearby_toilets lat=$latitude, lng=$longitude, distance=$distance');

    final result = await _supabase.rpc('get_nearby_toilets', params: {
      'lat': latitude,
      'lng': longitude,
      'distance_meters': distance,
    });

    debugPrint('[Supabase] get_nearby_toilets length=${(result as List).length}');
    return result.map((e) => ToiletModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<ToiletModel> getToiletDetail({required int seq}) async {
    debugPrint('[Supabase] getToiletDetail seq=$seq');

    // maybeSingle() 은 깨진 응답도 0행처럼 null 로 돌려준다. 목록으로 받으면 깨진 응답은
    // 목록이 아니라서 오류가 되고, 정상 응답이 비었을 때만 없어진 화장실이 된다.
    final rows = await _supabase.from('toilet').select().eq('seq', seq).limit(1);
    if (rows.isEmpty) throw ToiletNotFoundException(seq);

    return ToiletModel.fromJson(rows.first);
  }

  Future<void> submitReport({
    required int toiletSeq,
    required String toiletName,
    required String reportType,
    String? content,
  }) async {
    debugPrint('[Supabase] submitReport toiletSeq=$toiletSeq, reportType=$reportType');
    try {
      await _supabase.from('report').insert({
        'toilet_seq': toiletSeq,
        'toilet_name': toiletName,
        'report_type': reportType,
        'content': content,
      });
      debugPrint('[Supabase] submitReport 성공');
    } catch (e) {
      debugPrint('[Supabase] submitReport 오류: $e');
      rethrow;
    }
  }
}
