import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/data/repositories/toilet_repository.dart';

/// 네트워크(오프라인·시간 초과) 오류일 때 [MapState.error] 앞에 붙는 접두어.
const String kNetworkErrorPrefix = 'network:';

/// 화장실 목록 요청 시간 제한.
const Duration kToiletRequestTimeout = Duration(seconds: 15);

/// 오프라인·DNS 실패·시간 초과 등 네트워크 문제인지 추정한다.
@visibleForTesting
bool isNetworkError(Object e) {
  if (e is TimeoutException) return true;
  final msg = e.toString().toLowerCase();
  return msg.contains('socketexception') ||
      msg.contains('failed host lookup') ||
      msg.contains('network is unreachable') ||
      msg.contains('connection refused') ||
      msg.contains('connection closed') ||
      msg.contains('clientexception') ||
      msg.contains('handshakeexception');
}

// ────────────────────── FilterState ────────────────────────────────

class FilterState {
  final bool isAlwaysOpen;
  final bool hasBaby;
  final bool hasDisabled;
  final bool hasCctv;
  final bool hasAlarm;
  final String? toiletType; // null = 전체, '공중화장실', '개방화장실'
  final bool isOperatingNow;

  const FilterState({
    this.isAlwaysOpen = false,
    this.hasBaby = false,
    this.hasDisabled = false,
    this.hasCctv = false,
    this.hasAlarm = false,
    this.toiletType,
    this.isOperatingNow = false,
  });

  bool get hasAnyFilter =>
      isAlwaysOpen ||
      hasBaby ||
      hasDisabled ||
      hasCctv ||
      hasAlarm ||
      toiletType != null ||
      isOperatingNow;

  FilterState copyWith({
    bool? isAlwaysOpen,
    bool? hasBaby,
    bool? hasDisabled,
    bool? hasCctv,
    bool? hasAlarm,
    String? toiletType,
    bool? isOperatingNow,
    bool clearToiletType = false,
  }) {
    return FilterState(
      isAlwaysOpen: isAlwaysOpen ?? this.isAlwaysOpen,
      hasBaby: hasBaby ?? this.hasBaby,
      hasDisabled: hasDisabled ?? this.hasDisabled,
      hasCctv: hasCctv ?? this.hasCctv,
      hasAlarm: hasAlarm ?? this.hasAlarm,
      toiletType: clearToiletType ? null : (toiletType ?? this.toiletType),
      isOperatingNow: isOperatingNow ?? this.isOperatingNow,
    );
  }
}

// ────────────────────── MapState ───────────────────────────────────

class MapState {
  final List<ToiletModel> toiletList;
  final List<ToiletModel> filteredToiletList;
  final bool isLoading;
  final String? error;
  final ToiletModel? selectedToilet;
  final FilterState filterState;
  final ({double latitude, double longitude})? loadedCenter;

  /// "운영중" 필터에서 다른 조건은 모두 맞지만 시간만 미확인이라 빠진 곳.
  final List<ToiletModel> unknownHoursList;

  /// 운영중인 곳이 없어 [unknownHoursList] 를 대신 보여 주는 중인지.
  final bool showingUnknownHours;

  const MapState({
    this.toiletList = const [],
    this.filteredToiletList = const [],
    this.isLoading = false,
    this.error,
    this.selectedToilet,
    this.filterState = const FilterState(),
    this.loadedCenter,
    this.unknownHoursList = const [],
    this.showingUnknownHours = false,
  });

  /// "시간 미확인 N곳도 보기"로 제안할 수. 0이면 제안하지 않는다.
  int get unknownHoursOffer =>
      !showingUnknownHours && filteredToiletList.isEmpty
      ? unknownHoursList.length
      : 0;

  MapState copyWith({
    List<ToiletModel>? toiletList,
    List<ToiletModel>? filteredToiletList,
    bool? isLoading,
    String? error,
    ToiletModel? selectedToilet,
    FilterState? filterState,
    ({double latitude, double longitude})? loadedCenter,
    List<ToiletModel>? unknownHoursList,
    bool? showingUnknownHours,
    bool clearError = false,
    bool clearSelectedToilet = false,
  }) {
    return MapState(
      toiletList: toiletList ?? this.toiletList,
      filteredToiletList: filteredToiletList ?? this.filteredToiletList,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      selectedToilet: clearSelectedToilet
          ? null
          : (selectedToilet ?? this.selectedToilet),
      filterState: filterState ?? this.filterState,
      loadedCenter: loadedCenter ?? this.loadedCenter,
      unknownHoursList: unknownHoursList ?? this.unknownHoursList,
      showingUnknownHours: showingUnknownHours ?? this.showingUnknownHours,
    );
  }
}

// ────────────────────── MapNotifier ────────────────────────────────

class MapNotifier extends StateNotifier<MapState> {
  final ToiletRepository _repository;

  final DateTime Function() _now;

  MapNotifier(this._repository, {DateTime Function() now = DateTime.now})
    : _now = now,
      super(const MapState());

  /// 마지막 요청 번호. 늦게 도착한 이전 요청 결과는 버린다.
  int _requestSeq = 0;

  Future<void> loadToilets(double lat, double lng, double distance) async {
    final seq = ++_requestSeq;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final list = await _repository
          .getToiletList(latitude: lat, longitude: lng, distance: distance)
          .timeout(kToiletRequestTimeout);
      if (!mounted || seq != _requestSeq) return;
      final (matched, unknown) = _applyFilterToList(list, state.filterState);
      // 지도를 옮겨도 운영중인 곳이 계속 없으면 미확인 보기를 이어 간다.
      // (겹친 핀을 확대해 보는 동안 핀이 사라지지 않게)
      final keepUnknown =
          state.showingUnknownHours && matched.isEmpty && unknown.isNotEmpty;
      state = state.copyWith(
        toiletList: list,
        filteredToiletList: keepUnknown ? unknown : matched,
        unknownHoursList: unknown,
        showingUnknownHours: keepUnknown,
        isLoading: false,
        loadedCenter: (latitude: lat, longitude: lng),
      );
      Analytics.instance.mapFirstLoad(success: true, toiletCount: list.length);
    } catch (e) {
      debugPrint('[MapProvider] loadToilets 오류: $e');
      if (!mounted || seq != _requestSeq) return;
      final message = isNetworkError(e)
          ? '$kNetworkErrorPrefix $e'
          : e.toString();
      state = state.copyWith(
        isLoading: false,
        error: message,
        loadedCenter: (latitude: lat, longitude: lng),
      );
      Analytics.instance.mapFirstLoad(
        success: false,
        networkError: isNetworkError(e),
      );
    }
  }

  void applyFilter(FilterState filterState) {
    final (matched, unknown) = _applyFilterToList(
      state.toiletList,
      filterState,
    );
    state = state.copyWith(
      filterState: filterState,
      filteredToiletList: matched,
      unknownHoursList: unknown,
      showingUnknownHours: false,
    );
  }

  /// 운영중인 곳이 없을 때 시간 미확인인 곳을 보여 준다.
  void showUnknownHours() {
    if (state.unknownHoursOffer == 0) return;
    state = state.copyWith(
      filteredToiletList: state.unknownHoursList,
      showingUnknownHours: true,
    );
  }

  /// 다시 운영중인 곳만 본다.
  void hideUnknownHours() {
    if (state.showingUnknownHours) applyFilter(state.filterState);
  }

  void selectToilet(ToiletModel toilet) {
    state = state.copyWith(selectedToilet: toilet);
  }

  void clearSelection() {
    state = state.copyWith(clearSelectedToilet: true);
  }

  // ──────────────── 필터 적용 로직 ────────────────────────────────

  /// (필터에 맞는 곳, 다른 조건은 맞지만 운영시간만 미확인인 곳)
  (List<ToiletModel>, List<ToiletModel>) _applyFilterToList(
    List<ToiletModel> list,
    FilterState filter,
  ) {
    if (!filter.hasAnyFilter) return (list, const []);
    final now = _now();
    final matched = <ToiletModel>[];
    final unknown = <ToiletModel>[];
    for (final t in list) {
      final hours = OpeningHours.of(t);
      if (filter.isAlwaysOpen && !hours.isAllDay) continue;
      if (filter.hasBaby && t.babyYn != 'Y') continue;
      if (filter.hasDisabled && t.unusualYn != 'Y') continue;
      if (filter.hasCctv && t.cctvYn != 'Y') continue;
      if (filter.hasAlarm && t.alarmYn != 'Y') continue;
      if (filter.toiletType != null && t.toiletType != filter.toiletType) {
        continue;
      }
      // 시간 미확인은 뺀다. 필터를 켠 사람은 지금 열린 곳만 찾는다.
      final status = hours.statusAt(now);
      if (!filter.isOperatingNow || status == OperatingStatus.open) {
        matched.add(t);
      } else if (status == OperatingStatus.unknown) {
        unknown.add(t);
      }
    }
    return (matched, unknown);
  }
}

// ──────────────────── Providers ────────────────────────────────────

final toiletRepositoryProvider = Provider((ref) => ToiletRepository());

final mapProvider = StateNotifierProvider<MapNotifier, MapState>(
  (ref) => MapNotifier(ref.watch(toiletRepositoryProvider)),
);
