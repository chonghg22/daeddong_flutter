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

    final result = await _supabase
        .from('toilet')
        .select()
        .eq('seq', seq)
        .maybeSingle();
    if (result == null) throw ToiletNotFoundException(seq);

    return ToiletModel.fromJson(result);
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
