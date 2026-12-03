import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:daeddong/core/constants/app_constants.dart';
import 'package:daeddong/core/services/review_prompt_service.dart';
import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/utils/safe_launch.dart';
import 'package:daeddong/core/widgets/admob_banner_widget.dart';
import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/favorites/providers/favorites_provider.dart';
import 'package:daeddong/features/map/presentation/marker_diff.dart';
import 'package:daeddong/features/map/providers/map_provider.dart';
import 'package:daeddong/features/map/presentation/public_map_load_gate.dart';
import 'package:daeddong/features/my_toilets/my_toilet.dart';
import 'package:daeddong/features/my_toilets/my_toilet_detail.dart';
import 'package:daeddong/features/my_toilets/my_toilet_editor.dart';
import 'package:daeddong/features/my_toilets/my_toilet_map.dart';
import 'package:daeddong/features/my_toilets/my_toilets_store.dart';

// 필터 칩 바 높이 (포지셔닝 계산에 사용)
const double _kFilterBarHeight = 52.0;

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  NaverMapController? _mapController;
  ProviderSubscription<List<ToiletModel>>? _filteredListSubscription;
  ProviderSubscription<String?>? _errorSubscription;

  bool _locationDenied = false;

  NLatLng _currentCameraPosition = const NLatLng(
    AppConstants.defaultLat,
    AppConstants.defaultLng,
  );
  double _currentZoom = 15;

  bool _mapReady = false;
  bool _isUpdatingMarkers = false;

  /// 지금 지도에 올라가 있는 마커(id → 화장실).
  final Map<String, ToiletModel> _markerToilets = {};

  /// 갱신 중에 들어온 최신 목록. 끝나면 이것으로 한 번 더 갱신한다.
  List<ToiletModel>? _pendingMarkers;

  Timer? _loadDebounce;
  final _publicLoads = PublicMapLoadGate();
  ProviderSubscription<AsyncValue<List<MyToilet>>>? _myToiletsSubscription;
  final _personalMarkers = <String, NMarker>{};
  List<MyToilet>? _pendingPersonalMarkers;
  bool _updatingPersonalMarkers = false;
  NOverlayImage? _personalPinImage;
  int _nextPersonalMarker = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_handleLocationPermission());
    });
    _filteredListSubscription = ref.listenManual(
      mapProvider.select((s) => s.filteredToiletList),
      (prev, filtered) {
        _updateMarkers(filtered);
        if (!mounted) return;
        if (filtered.isEmpty &&
            prev != null &&
            prev.isNotEmpty &&
            ref.read(mapProvider).filterState.hasAnyFilter) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('조건에 맞는 화장실이 없어요'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      },
    );
    _myToiletsSubscription = ref.listenManual(myToiletsProvider, (
      previous,
      next,
    ) {
      final places = next.valueOrNull;
      if (places != null) unawaited(_updateMyToiletMarkers(places));
    });
    _errorSubscription = ref.listenManual(mapProvider.select((s) => s.error), (
      _,
      error,
    ) {
      if (!mounted) return;
      if (error != null && error.startsWith(kNetworkErrorPrefix)) {
        _showNetworkErrorSnackBar();
      }
    });
  }

  @override
  void dispose() {
    _mapController = null;
    _pendingMarkers = null;
    _loadDebounce?.cancel();
    _filteredListSubscription?.close();
    _errorSubscription?.close();
    _myToiletsSubscription?.close();
    super.dispose();
  }

  // ───────────────────────── 위치 권한 처리 ──────────────────────────

  Future<void> _handleLocationPermission() async {
    final current = await Permission.location.status;
    if (!mounted) return;

    // 이미 허용된 경우 바로 위치 이동
    if (current.isGranted) {
      Analytics.instance.locationPermission('granted', step: 'already');
      await _moveToCurrentLocation();
      return;
    }

    // 영구 거부된 경우 설정 다이얼로그
    if (current.isPermanentlyDenied) {
      Analytics.instance.locationPermission(
        'permanently_denied',
        step: 'already',
      );
      if (mounted) {
        setState(() => _locationDenied = true);
        _showOpenSettingsDialog();
      }
      return;
    }

    // 아직 미결정(denied)인 경우 안내 팝업 → 시스템 팝업
    final confirmed = await _showLocationGuideDialog();
    if (!confirmed) {
      Analytics.instance.locationPermission('denied', step: 'guide_cancelled');
    }
    if (!confirmed || !mounted) return;

    final status = await Permission.location.request();
    Analytics.instance.locationPermission(
      status.isGranted
          ? 'granted'
          : status.isPermanentlyDenied
          ? 'permanently_denied'
          : 'denied',
      step: 'requested',
    );

    if (status.isGranted) {
      await _moveToCurrentLocation();
    } else if (status.isPermanentlyDenied) {
      if (mounted) {
        setState(() => _locationDenied = true);
        _showOpenSettingsDialog();
      }
    } else {
      if (mounted) setState(() => _locationDenied = true);
    }
  }

  Future<bool> _showLocationGuideDialog() async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('위치 권한 필요'),
        content: const Text('근처 화장실을 찾으려면 위치 권한이 필요해요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('확인'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _showOpenSettingsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('위치 권한 필요'),
        content: const Text('위치 권한이 영구적으로 거부되었어요.\n설정에서 권한을 허용해 주세요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              openAppSettings();
            },
            child: const Text('설정으로 이동'),
          ),
        ],
      ),
    );
  }

  Future<void> _moveToCurrentLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _showSnackBar('위치 서비스(GPS)가 꺼져 있어요. 기본 위치로 보여드려요.');
        return;
      }

      // '대략적 위치'만 허용한 경우도 whileInUse 로 온다.
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) setState(() => _locationDenied = true);
        return;
      }

      // 1) 마지막 위치로 먼저 이동(즉시). 2) 현재 위치는 시간 제한을 둔다.
      final last = await Geolocator.getLastKnownPosition().timeout(
        const Duration(seconds: 2),
        onTimeout: () => null,
      );
      if (last != null) await _moveCamera(last.latitude, last.longitude);

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      await _moveCamera(position.latitude, position.longitude);
    } on TimeoutException {
      // 실내 등 GPS 가 약함 → 마지막 위치/기본 위치 유지
      debugPrint('[MapScreen] 현재 위치 timeout');
    } catch (e) {
      // 위치 오류 시 기본 위치 유지
      debugPrint('[MapScreen] 현재 위치 오류: $e');
    }
  }

  Future<void> _moveCamera(double lat, double lng) async {
    if (!mounted || _publicLoads.ticket == null) return;
    final latLng = NLatLng(lat, lng);
    _currentCameraPosition = latLng;
    await _mapController?.updateCamera(
      NCameraUpdate.withParams(target: latLng, zoom: 15),
    );
  }

  // ─────────────────────── 화장실 데이터 로드 ────────────────────────

  double _getDistanceByZoom(double zoom) {
    if (zoom >= 15) return 500;
    if (zoom >= 13) return 1000;
    return 2000;
  }

  void _loadToilets(NLatLng position, double zoom) {
    if (_publicLoads.ticket == null) return;
    final distance = _getDistanceByZoom(zoom);
    ref
        .read(mapProvider.notifier)
        .loadToilets(position.latitude, position.longitude, distance);
  }

  // ──────────────────────── 카메라 이벤트 ───────────────────────────

  Future<void> _onCameraIdle() async {
    final ticket = _publicLoads.ticket;
    if (ticket == null) return;
    final controller = _mapController;
    if (controller == null) return;
    final cameraPosition = await controller.getCameraPosition();
    if (!mounted ||
        _mapController != controller ||
        !_publicLoads.allows(ticket)) {
      return;
    }

    _currentCameraPosition = cameraPosition.target;
    _currentZoom = cameraPosition.zoom;

    if (!_mapReady) {
      _mapReady = true;
      _loadToilets(_currentCameraPosition, _currentZoom);
      return;
    }

    // 500ms debounce: 지도 이동이 끝나면 자동 로드
    _loadDebounce?.cancel();
    _loadDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted && _publicLoads.allows(ticket)) {
        _loadToilets(_currentCameraPosition, _currentZoom);
      }
    });
  }

  // ────────────────────────── 마커 처리 ────────────────────────────

  Future<void> _withPrivateMapFlow(Future<void> Function() operation) async {
    if (!_publicLoads.pause()) return;
    _loadDebounce?.cancel();
    try {
      await operation();
    } finally {
      _publicLoads.resume();
      if (mounted && !_mapReady) unawaited(_onCameraIdle());
    }
  }

  Future<void> _createMyToilet([
    NLatLng? pressedPosition,
  ]) => _withPrivateMapFlow(() async {
    final controller = _mapController;
    if (controller == null) return;
    try {
      final camera = await controller.getCameraPosition();
      if (!mounted) return;
      final selected = await chooseMyToiletPosition(
        context,
        pressedPosition ?? camera.target,
        camera.zoom,
      );
      if (selected == null || !mounted) return;
      final saved = await editMyToilet(
        context,
        position: selected,
        zoom: camera.zoom,
      );
      if (saved == null || !mounted) return;

      _showSnackBar('내 화장실에 저장했어요');
      final bounds = await controller.getContentBounds(withPadding: true);
      if (mounted && !bounds.containsPoint(saved.position)) {
        // A distinct map view follows the private pin. The public camera never moves to it.
        await showSavedMyToiletOnMap(context, saved);
      }
    } catch (_) {
      _showSnackBar('지도를 열지 못했어요. 다시 시도해 주세요.');
    }
  });

  Future<void> _updateMyToiletMarkers(List<MyToilet> places) async {
    _pendingPersonalMarkers = places;
    final controller = _mapController;
    if (_updatingPersonalMarkers || controller == null) return;
    _updatingPersonalMarkers = true;
    try {
      while (mounted && _pendingPersonalMarkers != null) {
        final targets = {
          for (final place in _pendingPersonalMarkers!) place.id: place,
        };
        _pendingPersonalMarkers = null;
        for (final id in _personalMarkers.keys.toList()) {
          final installed = _personalMarkers[id]!;
          final target = targets[id];
          if (target != null && installed.position == target.position) continue;
          await controller.deleteOverlay(installed.info);
          _personalMarkers.remove(id);
        }
        for (final place in targets.values) {
          if (!mounted) return;
          if (_personalMarkers.containsKey(place.id)) continue;
          final image = _personalPinImage ??= await myToiletPinImage(context);
          if (!mounted) return;
          final marker = myToiletMarker(
            place,
            image,
            'personal-${_nextPersonalMarker++}',
          );
          final id = place.id;
          marker.setOnTapListener((_) {
            if (!mounted) return;
            final current = ref
                .read(myToiletsProvider)
                .valueOrNull
                ?.where((entry) => entry.id == id)
                .firstOrNull;
            if (current != null) {
              unawaited(
                _withPrivateMapFlow(
                  () => openMyToiletPreview(context, current),
                ),
              );
            }
          });
          await controller.addOverlay(marker);
          _personalMarkers[id] = marker;
        }
      }
    } catch (_) {
      if (mounted) _showSnackBar('개인 핀을 표시하지 못했어요.');
    } finally {
      _updatingPersonalMarkers = false;
    }
  }

  /// 화면 중심 기준 가까운 [kMaxMarkers] 개만, 바뀐 마커만 지도에 반영한다.
  /// (예전: 매번 clearOverlays + 전체 addOverlayAll → 도심 줌아웃에서 ANR)
  Future<void> _updateMarkers(List<ToiletModel> toilets) async {
    if (_mapController == null) return;
    _pendingMarkers = toilets;
    if (_isUpdatingMarkers) return;
    _isUpdatingMarkers = true;
    try {
      while (_mapController != null && _pendingMarkers != null) {
        final next = _pendingMarkers!;
        _pendingMarkers = null;
        try {
          await _applyMarkers(next);
        } catch (e, st) {
          debugPrint('[MapScreen] _updateMarkers 오류: $e\n$st');
        }
      }
    } finally {
      _isUpdatingMarkers = false;
    }
  }

  Future<void> _applyMarkers(List<ToiletModel> toilets) async {
    final controller = _mapController;
    if (controller == null || !mounted) return;

    final targets = selectMarkerTargets(
      toilets,
      centerLat: _currentCameraPosition.latitude,
      centerLng: _currentCameraPosition.longitude,
    );
    final diff = diffMarkers(_markerToilets, targets);

    if (diff.clearAll) {
      await controller.clearOverlays(type: NOverlayType.clusterableMarker);
      if (_mapController != controller) return;
      _markerToilets.clear();
    } else {
      for (final id in diff.toRemove) {
        await controller.deleteOverlay(
          NOverlayInfo(type: NOverlayType.clusterableMarker, id: id),
        );
        if (_mapController != controller) return;
        _markerToilets.remove(id);
      }
    }

    if (diff.toAdd.isNotEmpty) {
      final markers = <NClusterableMarker>{};
      for (final id in diff.toAdd) {
        final t = targets[id]!;
        final marker = NClusterableMarker(
          id: id,
          position: NLatLng(t.latitude!, t.longitude!),
        );
        // 탭 시점의 최신 데이터를 쓴다(같은 id 의 정보가 갱신될 수 있음).
        marker.setOnTapListener((_) {
          final current = _markerToilets[id];
          if (current != null && mounted) {
            Analytics.instance.markerTap();
            _showToiletBottomSheet(current);
          }
        });
        markers.add(marker);
      }
      await controller.addOverlayAll(markers);
      if (_mapController != controller) return;
    }
    // 유지되는 마커의 정보도 최신으로 교체.
    _markerToilets
      ..removeWhere((id, _) => !targets.containsKey(id))
      ..addAll(targets);
  }

  // ─────────────────────── 바텀시트 / 다이얼로그 ────────────────────

  void _showToiletBottomSheet(ToiletModel toilet) {
    ref.read(mapProvider.notifier).selectToilet(toilet);
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _ToiletBottomSheet(
        toilet: toilet,
        onDetailTap: toilet.seq == null
            ? null
            : () {
                Navigator.pop(ctx);
                context.push('/detail/${toilet.seq}');
              },
        onNavigateTap: () {
          Navigator.pop(ctx);
          _showNavigationDialog(toilet);
        },
      ),
    ).whenComplete(() => ref.read(mapProvider.notifier).clearSelection());
  }

  void _showNavigationDialog(ToiletModel toilet) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('길 안내'),
        content: const Text('사용할 지도 앱을 선택하세요.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(_launchNaverMap(toilet));
            },
            child: const Text('네이버맵'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(_launchKakaoMap(toilet));
            },
            child: const Text('카카오맵'),
          ),
        ],
      ),
    );
  }

  Future<void> _launchNaverMap(ToiletModel toilet) async {
    Analytics.instance.directions('naver');
    final name = Uri.encodeComponent(toilet.name ?? '화장실');
    final appUrl = Uri.parse(
      'nmap://route/public?dlat=${toilet.latitude}&dlng=${toilet.longitude}&dname=$name&appname=kr.co.daeddong',
    );
    final webUrl = Uri.parse(
      'https://map.naver.com/v5/directions/-/-/-/transit?c=${toilet.longitude},${toilet.latitude},15,0,0,0,dh',
    );
    final launched = await safeLaunchUrl(appUrl);
    if (launched) {
      _recordNavigationSuccess();
      return;
    }

    final launchedWeb = await safeLaunchUrl(
      webUrl,
      mode: LaunchMode.externalApplication,
    );
    if (launchedWeb) {
      _recordNavigationSuccess();
    } else {
      _showSnackBar('지도 앱을 열 수 없어요.');
    }
  }

  Future<void> _launchKakaoMap(ToiletModel toilet) async {
    Analytics.instance.directions('kakao');
    final appUrl = Uri.parse(
      'kakaomap://look?p=${toilet.latitude},${toilet.longitude}',
    );
    final webUrl = Uri.parse(
      'https://map.kakao.com/link/to/${Uri.encodeComponent(toilet.name ?? '화장실')},${toilet.latitude},${toilet.longitude}',
    );
    final launched = await safeLaunchUrl(appUrl);
    if (launched) {
      _recordNavigationSuccess();
      return;
    }

    final launchedWeb = await safeLaunchUrl(
      webUrl,
      mode: LaunchMode.externalApplication,
    );
    if (launchedWeb) {
      _recordNavigationSuccess();
    } else {
      _showSnackBar('지도 앱을 열 수 없어요.');
    }
  }

  void _recordNavigationSuccess() {
    unawaited(
      ref
          .read(reviewPromptServiceProvider)
          .recordSuccessfulCoreActionAndMaybeRequest(ReviewTrigger.navigation),
    );
  }

  // ─────────────────────── 필터 바텀시트 ────────────────────────────

  void _showFilterBottomSheet(FilterState currentFilter) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _FilterBottomSheet(
        initialFilter: currentFilter,
        onApply: (filter) => ref.read(mapProvider.notifier).applyFilter(filter),
      ),
    );
  }

  // ─────────────────────── 필터 칩 바 ──────────────────────────────

  Widget _buildFilterChipBar(FilterState filterState) {
    void toggle(FilterState updated) =>
        ref.read(mapProvider.notifier).applyFilter(updated);

    return Container(
      color: Colors.white,
      height: _kFilterBarHeight,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            _MapFilterChip(
              label: '필터',
              icon: Icons.tune,
              selected: filterState.hasAnyFilter,
              onTap: () => _showFilterBottomSheet(filterState),
            ),
            const SizedBox(width: 8),
            _MapFilterChip(
              label: '24시간',
              selected: filterState.isAlwaysOpen,
              onTap: () => toggle(
                filterState.copyWith(isAlwaysOpen: !filterState.isAlwaysOpen),
              ),
            ),
            const SizedBox(width: 8),
            _MapFilterChip(
              label: '운영중',
              selected: filterState.isOperatingNow,
              onTap: () => toggle(
                filterState.copyWith(
                  isOperatingNow: !filterState.isOperatingNow,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _MapFilterChip(
              label: '기저귀',
              selected: filterState.hasBaby,
              onTap: () =>
                  toggle(filterState.copyWith(hasBaby: !filterState.hasBaby)),
            ),
            const SizedBox(width: 8),
            _MapFilterChip(
              label: '장애인',
              selected: filterState.hasDisabled,
              onTap: () => toggle(
                filterState.copyWith(hasDisabled: !filterState.hasDisabled),
              ),
            ),
            const SizedBox(width: 8),
            _MapFilterChip(
              label: 'CCTV',
              selected: filterState.hasCctv,
              onTap: () =>
                  toggle(filterState.copyWith(hasCctv: !filterState.hasCctv)),
            ),
            const SizedBox(width: 8),
            _MapFilterChip(
              label: '비상벨',
              selected: filterState.hasAlarm,
              onTap: () =>
                  toggle(filterState.copyWith(hasAlarm: !filterState.hasAlarm)),
            ),
            const SizedBox(width: 8),
            _MapFilterChip(
              label: '공중화장실',
              selected: filterState.toiletType == '공중화장실',
              onTap: () => toggle(
                filterState.toiletType == '공중화장실'
                    ? filterState.copyWith(clearToiletType: true)
                    : filterState.copyWith(toiletType: '공중화장실'),
              ),
            ),
            const SizedBox(width: 8),
            _MapFilterChip(
              label: '개방화장실',
              selected: filterState.toiletType == '개방화장실',
              onTap: () => toggle(
                filterState.toiletType == '개방화장실'
                    ? filterState.copyWith(clearToiletType: true)
                    : filterState.copyWith(toiletType: '개방화장실'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ────────────────────────── 네트워크 에러 ─────────────────────────

  void _showNetworkErrorSnackBar() {
    _showSnackBar('네트워크 연결을 확인해 주세요.');
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  // ────────────────────────────── UI ───────────────────────────────

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final mapState = ref.watch(mapProvider);

    const double bannerHeight = 50.0;
    final topOffset = topPadding + (_locationDenied ? 44.0 : 0.0);

    return Scaffold(
      body: Stack(
        children: [
          // ── 네이버 지도 ──
          NaverMap(
            options: const NaverMapViewOptions(
              initialCameraPosition: NCameraPosition(
                target: NLatLng(
                  AppConstants.defaultLat,
                  AppConstants.defaultLng,
                ),
                zoom: 15,
              ),
              locationButtonEnable: true,
            ),
            // Avoid the assertion reproduced during Android cluster transitions.
            clusterOptions: defaultTargetPlatform == TargetPlatform.android
                ? const NaverMapClusteringOptions(
                    animationDuration: Duration.zero,
                  )
                : const NaverMapClusteringOptions(),
            onMapReady: (controller) {
              if (!mounted) return;
              _mapController = controller;
              setState(() {});
              final personal = ref.read(myToiletsProvider).valueOrNull;
              if (personal != null) unawaited(_updateMyToiletMarkers(personal));
              // 지도가 준비되기 전에 받은 목록이 있으면 반영.
              _updateMarkers(ref.read(mapProvider).filteredToiletList);
              // 첫 onCameraIdle 이 컨트롤러 준비 전에 와서 무시되면, 위치 권한을
              // 거부한 사용자는 지도를 움직이기 전까지 마커가 없다. 여기서 첫 로드를 보장한다.
              if (!_mapReady) unawaited(_onCameraIdle());
            },
            onMapLongTapped: (_, position) =>
                unawaited(_createMyToilet(position)),
            onCameraIdle: _onCameraIdle,
          ),

          // ── 위치 권한 거부 배너 ──
          if (_locationDenied)
            Positioned(
              top: topPadding,
              left: 0,
              right: 0,
              child: GestureDetector(
                onTap: openAppSettings,
                child: Container(
                  color: Colors.orange.shade700,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: const Text(
                    '위치 권한을 허용하면 내 주변 화장실을 찾을 수 있어요  ›',
                    style: TextStyle(color: Colors.white, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),

          // ── 필터 칩 바 ──
          Positioned(
            top: topOffset,
            left: 0,
            right: 0,
            child: _buildFilterChipBar(mapState.filterState),
          ),

          // ── 로딩 인디케이터 ──
          if (mapState.isLoading)
            Positioned(
              top: topOffset + _kFilterBarHeight + 8,
              left: 0,
              right: 0,
              child: const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),

          // ── API 에러 카드 ──
          if (mapState.error != null)
            Positioned(
              bottom: bannerHeight + 76,
              left: 16,
              right: 16,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(12),
                color: Colors.red.shade50,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: Colors.red),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '데이터를 불러오지 못했어요.',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            _loadToilets(_currentCameraPosition, _currentZoom),
                        child: const Text('재시도'),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (_mapController != null)
            Positioned(
              bottom: bannerHeight + 12,
              right: 16,
              child: FloatingActionButton.extended(
                onPressed: () => unawaited(_createMyToilet()),
                icon: const Icon(Icons.add),
                label: const Text('내 화장실'),
              ),
            ),

          // ── AdMob 배너 ──
          const Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: AdmobBannerWidget(),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────── 필터 칩 위젯 ────────────────────────────────

class _MapFilterChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const _MapFilterChip({
    required this.label,
    this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? color : Colors.white,
          border: Border.all(color: selected ? color : Colors.grey.shade300),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: selected ? Colors.white : Colors.grey.shade700,
              ),
              const SizedBox(width: 4),
            ] else if (selected) ...[
              const Icon(Icons.check, size: 14, color: Colors.white),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: selected ? Colors.white : Colors.grey.shade700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────── 필터 바텀시트 ───────────────────────────────

class _FilterBottomSheet extends StatefulWidget {
  final FilterState initialFilter;
  final void Function(FilterState) onApply;

  const _FilterBottomSheet({
    required this.initialFilter,
    required this.onApply,
  });

  @override
  State<_FilterBottomSheet> createState() => _FilterBottomSheetState();
}

class _FilterBottomSheetState extends State<_FilterBottomSheet> {
  late FilterState _filter;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 핸들
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 타이틀 + 초기화
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '필터',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => _filter = const FilterState()),
                  child: const Text('초기화'),
                ),
              ],
            ),
            const SizedBox(height: 4),

            // 토글 스위치 항목들
            _FilterSwitchRow(
              label: '24시간 운영',
              value: _filter.isAlwaysOpen,
              onChanged: (v) =>
                  setState(() => _filter = _filter.copyWith(isAlwaysOpen: v)),
            ),
            _FilterSwitchRow(
              label: '현재 운영중인 곳만',
              value: _filter.isOperatingNow,
              onChanged: (v) =>
                  setState(() => _filter = _filter.copyWith(isOperatingNow: v)),
            ),
            _FilterSwitchRow(
              label: '기저귀교환대 있음',
              value: _filter.hasBaby,
              onChanged: (v) =>
                  setState(() => _filter = _filter.copyWith(hasBaby: v)),
            ),
            _FilterSwitchRow(
              label: '장애인 화장실 있음',
              value: _filter.hasDisabled,
              onChanged: (v) =>
                  setState(() => _filter = _filter.copyWith(hasDisabled: v)),
            ),
            _FilterSwitchRow(
              label: 'CCTV 있음',
              value: _filter.hasCctv,
              onChanged: (v) =>
                  setState(() => _filter = _filter.copyWith(hasCctv: v)),
            ),
            _FilterSwitchRow(
              label: '비상벨 있음',
              value: _filter.hasAlarm,
              onChanged: (v) =>
                  setState(() => _filter = _filter.copyWith(hasAlarm: v)),
            ),

            const SizedBox(height: 12),

            // 화장실 종류
            const Text(
              '화장실 종류',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                _ToiletTypeChip(
                  label: '전체',
                  selected: _filter.toiletType == null,
                  onTap: () => setState(
                    () => _filter = _filter.copyWith(clearToiletType: true),
                  ),
                ),
                _ToiletTypeChip(
                  label: '공중화장실',
                  selected: _filter.toiletType == '공중화장실',
                  onTap: () => setState(
                    () => _filter = _filter.copyWith(toiletType: '공중화장실'),
                  ),
                ),
                _ToiletTypeChip(
                  label: '개방화장실',
                  selected: _filter.toiletType == '개방화장실',
                  onTap: () => setState(
                    () => _filter = _filter.copyWith(toiletType: '개방화장실'),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // 적용 버튼
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onApply(_filter);
                },
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('적용', style: TextStyle(fontSize: 15)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterSwitchRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _FilterSwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: const TextStyle(fontSize: 14)),
      value: value,
      onChanged: onChanged,
      dense: true,
    );
  }
}

class _ToiletTypeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ToiletTypeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color : Colors.white,
          border: Border.all(color: selected ? color : Colors.grey.shade300),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: selected ? Colors.white : Colors.grey.shade700,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────── 바텀시트 위젯 ──────────────────────────────

class _ToiletBottomSheet extends ConsumerWidget {
  final ToiletModel toilet;
  final VoidCallback? onDetailTap;
  final VoidCallback onNavigateTap;

  const _ToiletBottomSheet({
    required this.toilet,
    required this.onDetailTap,
    required this.onNavigateTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorite = ref.watch(
      favoritesProvider.select((list) => list.any((t) => t.seq == toilet.seq)),
    );

    Future<void> toggleFavorite() async {
      final notifier = ref.read(favoritesProvider.notifier);
      if (isFavorite) {
        await notifier.removeFavorite(toilet.seq!);
      } else {
        await notifier.addFavorite(toilet);
        unawaited(
          ref
              .read(reviewPromptServiceProvider)
              .recordSuccessfulCoreActionAndMaybeRequest(
                ReviewTrigger.favoriteAdded,
              ),
        );
      }
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 핸들
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 이름 + 즐겨찾기 아이콘
            Row(
              children: [
                Expanded(
                  child: Text(
                    toilet.name ?? '화장실',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: Icon(
                    isFavorite ? Icons.favorite : Icons.favorite_border,
                    color: isFavorite ? Colors.red : Colors.grey.shade400,
                  ),
                  onPressed: () => unawaited(toggleFavorite()),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // 주소
            if (toilet.address != null)
              _InfoRow(icon: Icons.location_on_outlined, text: toilet.address!),

            // 개방시간
            if (toilet.openTime != null)
              _InfoRow(
                icon: Icons.access_time,
                text: '${toilet.openTime} ~ ${toilet.closeTime ?? ''}',
              ),

            const SizedBox(height: 10),

            // 태그
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (toilet.babyYn == 'Y')
                  _Tag(label: '기저귀 교환대', color: Colors.blue.shade100),
                if (toilet.unusualYn == 'Y')
                  _Tag(label: '장애인 화장실', color: Colors.green.shade100),
                if (toilet.cctvYn == 'Y')
                  _Tag(label: 'CCTV', color: Colors.orange.shade100),
                if (toilet.alarmYn == 'Y')
                  _Tag(label: '비상벨', color: Colors.purple.shade100),
              ],
            ),

            const SizedBox(height: 16),

            // 버튼
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onNavigateTap,
                    icon: const Icon(Icons.directions, size: 18),
                    label: const Text('길 안내'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: onDetailTap,
                    icon: const Icon(Icons.info_outline, size: 18),
                    label: const Text('상세보기'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey.shade600),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String label;
  final Color color;

  const _Tag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }
}
