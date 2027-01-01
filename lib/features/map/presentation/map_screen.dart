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
import 'package:daeddong/core/services/current_position.dart';
import 'package:daeddong/core/services/review_prompt_service.dart';
import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:daeddong/core/utils/safe_launch.dart';
import 'package:daeddong/core/widgets/admob_banner_widget.dart';
import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/favorites/providers/favorites_provider.dart';
import 'package:daeddong/features/map/presentation/first_run_card.dart';
import 'package:daeddong/features/map/presentation/first_run_pick.dart';
import 'package:daeddong/features/map/presentation/marker_diff.dart';
import 'package:daeddong/features/map/providers/map_provider.dart';
import 'package:daeddong/features/map/providers/open_session.dart';
import 'package:daeddong/features/map/presentation/public_map_load_gate.dart';
import 'package:daeddong/features/map/presentation/unknown_hours_cards.dart';
import 'package:daeddong/features/my_toilets/my_toilet.dart';
import 'package:daeddong/features/my_toilets/my_toilet_detail.dart';
import 'package:daeddong/features/my_toilets/my_toilet_editor.dart';
import 'package:daeddong/features/my_toilets/my_toilet_map.dart';
import 'package:daeddong/features/my_toilets/my_toilets_store.dart';

// 필터 칩 바 높이 (포지셔닝 계산에 사용)
const double _kFilterBarHeight = 52.0;

const double _kBannerHeight = 50.0;

/// 화면 아래쪽 자리. 네이버 로고는 앱의 UI 에 가려지면 안 된다(네이버 지도 SDK
/// 안내서). 좁은 화면은 아래에서부터 광고, 로고, 버튼 순으로 쌓고, 가로 화면처럼 넓으면
/// 가운데 광고(폭 320)의 왼쪽에 로고를 둔다. 광고가 안 떠도 로고는 움직이지 않는다.
({double logo, double controls}) _bottomSlots(double width) {
  const logoSize = Size(48, 17);
  final besideBanner = width >= 320 + 2 * (16 + logoSize.width + 8);
  if (besideBanner) return (logo: 16, controls: _kBannerHeight + 12);
  const logo = _kBannerHeight + 6;
  return (logo: logo, controls: logo + logoSize.height + 6);
}

final _initialMapSeenProvider = StateProvider<bool>((ref) => false);

/// 안내 카드의 단계. [returning] 은 두 번째 실행부터 뜨는 가까운 화장실 카드이고,
/// 나머지는 첫 실행 안내다. 한 자리를 함께 써서 둘이 같이 뜨지 않는다.
enum _FirstRunStage { hidden, intro, locating, browse, nearby, returning }

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({
    super.key,
    @visibleForTesting this.mapBuilder = _showMap,
    @visibleForTesting this.now = DateTime.now,
  });

  /// 네이버 지도는 Android·iOS 에서만 그려져, 테스트에서는 다른 위젯으로 바꾼다.
  final Widget Function(NaverMap map) mapBuilder;

  final DateTime Function() now;

  static Widget _showMap(NaverMap map) => map;

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  NaverMapController? _mapController;
  ProviderSubscription<List<ToiletModel>>? _filteredListSubscription;
  ProviderSubscription<String?>? _errorSubscription;

  _FirstRunStage _firstRunStage = _FirstRunStage.hidden;
  bool _requestingLocation = false;
  bool _waitingForSettings = false;
  bool _locationUnavailable = false;
  PermissionStatus? _locationPermission;
  NLatLng? _nearbyOrigin;

  /// 앱에 돌아와 위치를 다시 찾는 중인지. 그동안 [_FirstRunStage.returning] 카드는
  /// 이전 추천 대신 찾는 중이라고 보여 준다.
  bool _relocating = false;

  /// 앱에 돌아왔을 때 다른 화면이 열려 있어 미룬 위치 찾기. 값은 새로 연 것으로 볼지.
  bool? _pendingRevisit;
  ProviderSubscription<AppReturn>? _appReturnSubscription;

  /// 앱이 지도를 옮기는 중인 횟수.
  int _autoMoves = 0;
  final _reportedReturnResults = <FirstRunOutcome>{};
  late final AppLifecycleListener _lifecycleListener;

  /// 위치 찾기의 번호. 늦게 끝난 이전 찾기의 결과와 실패는 버린다.
  int _locationSearch = 0;

  /// 지도가 처음 보여 줄 자리. 다른 탭에 다녀왔으면 떠날 때 보던 자리다.
  late final NCameraPosition _initialCamera =
      _session.camera ??
      const NCameraPosition(
        target: NLatLng(AppConstants.defaultLat, AppConstants.defaultLng),
        zoom: 15,
      );
  late NLatLng _currentCameraPosition = _initialCamera.target;
  late double _currentZoom = _initialCamera.zoom;

  bool _mapReady = false;
  bool _isUpdatingMarkers = false;

  /// 지금 지도에 올라가 있는 마커(id → 화장실).
  final Map<String, ToiletModel> _markerToilets = {};

  /// 갱신 중에 들어온 최신 목록. 끝나면 이것으로 한 번 더 갱신한다.
  List<ToiletModel>? _pendingMarkers;

  Timer? _loadDebounce;
  final _publicLoads = PublicMapLoadGate();

  /// 지도가 멈췄지만 아직 그 자리의 목록을 부르지 않았는지.
  bool _loadPending = false;

  /// 내 화장실 화면이 열려 있어 아직 옮기지 못한 위치.
  NLatLng? _deferredMove;

  /// 대략적인 위치만 허용한 상태인지.
  bool _approximateOnly = false;

  /// 대략적인 위치로 옮기는 중인 자리. 이 자리의 목록이 올 때까지는 이전 지역의
  /// 목록을 첫 실행 결과로 보지 않는다.
  NLatLng? _browseTarget;

  /// 손으로 지도를 움직인 횟수. 앱을 켤 때 위치를 찾는 사이에 움직였는지 본다.
  int _gestures = 0;
  ProviderSubscription<AsyncValue<List<MyToilet>>>? _myToiletsSubscription;
  final _personalMarkers = <String, NMarker>{};
  List<MyToilet>? _pendingPersonalMarkers;
  bool _updatingPersonalMarkers = false;
  NOverlayImage? _personalPinImage;
  int _nextPersonalMarker = 0;

  @override
  void initState() {
    super.initState();
    _appReturnSubscription = ref.listenManual(
      openSessionProvider,
      (_, next) => _onAppReturn(next.reopened),
    );
    _lifecycleListener = AppLifecycleListener(onResume: _onResume);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initializeLocation());
    });
    _filteredListSubscription = ref.listenManual(
      mapProvider.select((s) => s.filteredToiletList),
      (prev, filtered) {
        _updateMarkers(filtered);
        if (!mounted) return;
        final state = ref.read(mapProvider);
        // 카드로 0건을 안내하는 동안에는 같은 안내를 겹쳐 띄우지 않는다.
        if (filtered.isEmpty &&
            prev != null &&
            prev.isNotEmpty &&
            state.filterState.hasAnyFilter &&
            state.unknownHoursOffer == 0 &&
            _firstRunStage == _FirstRunStage.hidden) {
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
      if (_firstRunStage == _FirstRunStage.hidden &&
          error != null &&
          error.startsWith(kNetworkErrorPrefix)) {
        _showNetworkErrorSnackBar();
      }
    });
  }

  @override
  void deactivate() {
    _session.camera = _cameraToKeep;
    super.deactivate();
  }

  /// 옮기는 중이면 도착할 자리, 아니면 지금 보이는 자리.
  NCameraPosition get _cameraToKeep {
    final controller = _mapController;
    if (controller != null && _autoMoves == 0) {
      // 떠날 때는 네이티브에 물어볼 시간이 없어 플러그인이 받아 둔 값을 쓴다.
      // ignore: experimental_member_use
      return controller.nowCameraPosition;
    }
    return _currentCameraPosition == _initialCamera.target
        ? _initialCamera
        : NCameraPosition(target: _currentCameraPosition, zoom: _currentZoom);
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _mapController = null;
    _pendingMarkers = null;
    _loadDebounce?.cancel();
    _filteredListSubscription?.close();
    _errorSubscription?.close();
    _appReturnSubscription?.close();
    _myToiletsSubscription?.close();
    super.dispose();
  }

  // ───────────────────────── 위치 권한 처리 ──────────────────────────

  Future<void> _initializeLocation() async {
    final seen = ref.read(_initialMapSeenProvider);
    ref.read(_initialMapSeenProvider.notifier).state = true;
    final firstLaunch =
        !seen && await ref.read(reviewPromptServiceProvider).isFirstLaunch();
    final current = await Permission.location.status;
    if (!mounted) return;

    setState(() {
      _locationPermission = current;
      if (firstLaunch) _firstRunStage = _FirstRunStage.intro;
    });
    // 첫 실행 안내를 본 동안에는 그 안내를 닫은 뒤에도 띄우지 않는다.
    if (firstLaunch) _session.cardDone = true;
    final approximate = await _hasOnlyApproximate(current);
    if (!mounted) return;
    if (current.isGranted || approximate) {
      Analytics.instance.locationPermission('granted', step: 'already');
      // 다른 탭에 다녀온 것뿐이면 보던 지도를 둔다.
      if (_session.needsLocation) {
        await _moveToCurrentLocation(approximate: approximate);
      }
    } else if (!firstLaunch) {
      Analytics.instance.locationPermission(
        current.isPermanentlyDenied ? 'permanently_denied' : 'denied',
        step: 'already',
      );
    }
  }

  /// 더 물어도 시스템 팝업이 뜨지 않아 설정에서만 켤 수 있는지. iOS 는 한 번 거부하면
  /// 바로 이 상태가 되고, 자녀 보호 등으로 막히면 restricted 로 알려 준다.
  static bool _isBlocked(PermissionStatus? status) =>
      status != null && (status.isPermanentlyDenied || status.isRestricted);

  /// "대략적인 위치"만 허용했는지. Android 의 permission_handler 는 이때도 거부로 알려
  /// 주지만 지도를 근처로 옮길 만큼의 위치는 받을 수 있다. iOS 는 "정확한 위치"를 꺼도
  /// 허용으로 알려 주므로 정확도를 따로 확인한다.
  Future<bool> _hasOnlyApproximate(PermissionStatus status) async {
    if (status.isGranted) {
      return _approximateOnly =
          defaultTargetPlatform == TargetPlatform.iOS &&
          await Geolocator.getLocationAccuracy() ==
              LocationAccuracyStatus.reduced;
    }
    final permission = await Geolocator.checkPermission();
    return _approximateOnly =
        permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }

  /// [openSettings] 면 대략적인 위치만 허용한 상태에서 설정을 연다. 정확한 위치를 더
  /// 물을 수 없게 돼도 영구 거부로 알려 주지 않아, 다시 요청하면 아무 창도 안 뜬다.
  Future<void> _requestLocation({bool openSettings = false}) async {
    if (_requestingLocation) return;
    if (_firstRunStage == _FirstRunStage.intro) {
      Analytics.instance.firstRunChoice(FirstRunChoice.useLocation);
    }
    setState(() => _requestingLocation = true);
    try {
      var status = await Permission.location.status;
      if (!mounted) return;
      final wasApproximate = await _hasOnlyApproximate(status);
      if (!mounted) return;
      if (wasApproximate ? openSettings : _isBlocked(status)) {
        setState(() => _locationPermission = status);
        _waitingForSettings = true;
        if (!await openAppSettings()) _waitingForSettings = false;
        return;
      }
      final alreadyGranted = status.isGranted;
      // 대략적인 위치만 허용했으면 정확한 위치를 다시 묻는다. 막혔으면 창이 뜨지 않는다.
      if (!alreadyGranted) status = await Permission.location.request();
      final approximate = await _hasOnlyApproximate(status);
      if (!mounted) return;
      final usable = status.isGranted || approximate;
      Analytics.instance.locationPermission(
        usable
            ? 'granted'
            : status.isPermanentlyDenied
            ? 'permanently_denied'
            : 'denied',
        step: alreadyGranted ? 'already' : 'requested',
      );
      setState(() => _locationPermission = status);
      if (usable) {
        await _moveToCurrentLocation(requested: true, approximate: approximate);
      } else if (_isFirstRun) {
        _browseMap();
      }
    } finally {
      if (mounted) setState(() => _requestingLocation = false);
    }
  }

  void _onResume() {
    // 추천한 곳이 그사이 닫혔을 수 있다.
    if (_firstRunStage != _FirstRunStage.hidden) setState(() {});
    if (!_waitingForSettings) return;
    _waitingForSettings = false;
    unawaited(_checkSettingsResult());
  }

  Future<void> _checkSettingsResult() async {
    final wasApproximate = _approximateOnly;
    final status = await Permission.location.status;
    final approximate = await _hasOnlyApproximate(status);
    if (!mounted) return;
    setState(() => _locationPermission = status);
    // 대략적인 위치 그대로 돌아왔으면 보던 지도를 둔다.
    if (approximate ? !wasApproximate : status.isGranted) {
      await _moveToCurrentLocation(requested: true, approximate: approximate);
    }
  }

  OpenSession get _session => ref.read(openSessionProvider.notifier);

  /// 요약 시트, 상세, 제보, 내 화장실처럼 지도를 덮은 화면이 없는지. 상세처럼 바깥
  /// Navigator 에 뜬 화면도 봐야 해서 위로 올라가며 확인한다.
  bool get _isOnTop {
    for (BuildContext? c = context; c != null;) {
      final route = ModalRoute.of(c);
      if (route == null) break;
      if (!route.isCurrent) return false;
      c = route.navigator?.context;
    }
    return true;
  }

  /// 오래 떠났다가 돌아왔을 때. 다른 곳으로 옮겨 갔을 수 있어 이전 추천을 바로 숨긴다.
  void _onAppReturn(bool reopened) {
    // 설정에 다녀온 것은 [_checkSettingsResult] 가 이어서 처리한다.
    if (_waitingForSettings) return;
    final recommending =
        _firstRunStage == _FirstRunStage.nearby ||
        _firstRunStage == _FirstRunStage.returning;
    if (recommending) {
      setState(() {
        if (_firstRunStage == _FirstRunStage.nearby) {
          _firstRunStage = _FirstRunStage.locating;
        } else {
          _relocating = true;
        }
      });
    } else if (!reopened ||
        _firstRunStage == _FirstRunStage.intro ||
        _firstRunStage == _FirstRunStage.locating) {
      return;
    }
    _locationSearch++;
    _session.needsLocation = true;
    unawaited(_revisit(reopened));
  }

  /// 돌아온 뒤 위치를 다시 찾는다. 다른 화면이 열려 있으면 그 화면을 닫을 때까지 미룬다.
  Future<void> _revisit(bool reopened) async {
    if (!_isOnTop) {
      _pendingRevisit = reopened || (_pendingRevisit ?? false);
      return;
    }
    _pendingRevisit = null;
    final gestures = _gestures;
    final status = await Permission.location.status;
    final approximate = await _hasOnlyApproximate(status);
    if (!mounted) return;
    _locationPermission = status;
    if (!status.isGranted && !approximate) {
      if (_firstRunStage == _FirstRunStage.locating) _browseMap();
      if (_relocating) _dismissFirstRun();
      return;
    }
    if (gestures != _gestures) return;
    if (reopened) {
      _reportedReturnResults.clear();
      _session.cardDone = !approximate;
      setState(() {
        _relocating = !approximate;
        _firstRunStage = approximate
            ? _FirstRunStage.hidden
            : _FirstRunStage.returning;
      });
    } else if (!_relocating && _firstRunStage != _FirstRunStage.locating) {
      return; // 그사이 카드를 닫았다.
    }
    await _moveToCurrentLocation(approximate: approximate, revisit: true);
  }

  /// 지도를 덮었던 화면이 닫힌 뒤. 시트에서 상세로 넘어가는 사이를 피해 잠시 기다린다.
  void _onCoverClosed() {
    if (_pendingRevisit == null) return;
    Timer(const Duration(milliseconds: 300), () {
      final reopened = _pendingRevisit;
      if (mounted && reopened != null) unawaited(_revisit(reopened));
    });
  }

  bool get _isFirstRun =>
      _firstRunStage != _FirstRunStage.hidden &&
      _firstRunStage != _FirstRunStage.returning;

  /// 두 번째 실행부터 현재 위치를 찾으면 카드를 띄운다. 한 번 연 동안 한 번만 띄우고,
  /// 떠 있는 동안 다시 찾으면 위치만 바꾼다.
  void _showReturnCard(NLatLng origin, {required bool approximate}) {
    final showing = _firstRunStage == _FirstRunStage.returning;
    // 대략적인 위치로는 가장 가까운 곳과 거리를 말할 수 없다.
    if (approximate) {
      if (showing) _dismissFirstRun();
      return;
    }
    if (!showing) {
      if (_firstRunStage != _FirstRunStage.hidden || _session.cardDone) {
        return;
      }
      _session.cardDone = true;
    }
    setState(() {
      _nearbyOrigin = origin;
      _relocating = false;
      _firstRunStage = _FirstRunStage.returning;
    });
  }

  /// 묶음 핀을 눌러 확대하는 것처럼 손짓 없이도 지도가 현재 위치를 떠난다. 그대로 두면
  /// 카드가 현재 위치의 목록을 끝없이 기다린다.
  void _leaveNearbyIfMoved() {
    final origin = _nearbyOrigin;
    if (_autoMoves > 0 ||
        origin == null ||
        Geolocator.distanceBetween(
              origin.latitude,
              origin.longitude,
              _currentCameraPosition.latitude,
              _currentCameraPosition.longitude,
            ) <=
            25) {
      return;
    }
    if (_firstRunStage == _FirstRunStage.nearby) _browseMap();
    if (_firstRunStage == _FirstRunStage.returning) _dismissFirstRun();
  }

  void _browseMap() {
    _session.needsLocation = false;
    setState(() => _firstRunStage = _FirstRunStage.browse);
  }

  void _chooseBrowseOnFirstRun() {
    Analytics.instance.firstRunChoice(FirstRunChoice.browseMap);
    Analytics.instance.locationPermission('denied', step: 'guide_cancelled');
    _browseMap();
  }

  void _dismissFirstRun() {
    _session.needsLocation = false;
    setState(() {
      _relocating = false;
      _firstRunStage = _FirstRunStage.hidden;
    });
  }

  /// [requested] 는 사용자가 직접 눌렀는지, [approximate] 는 대략적인 위치만 받는지,
  /// [revisit] 은 앱에 돌아와 다시 찾는 것인지.
  Future<void> _moveToCurrentLocation({
    bool requested = false,
    bool approximate = false,
    bool revisit = false,
  }) async {
    final search = ++_locationSearch;
    bool outdated() => !mounted || search != _locationSearch;
    _session.needsLocation = true;
    final showNearby = _isFirstRun;
    final gestures = _gestures;
    if (showNearby) {
      setState(() {
        _firstRunStage = _FirstRunStage.locating;
        _locationUnavailable = false;
      });
    }
    try {
      // 직접 눌렀으면 끄고 있어도 위치를 요청해, 켤 수 있는 시스템 팝업이 뜨게 한다.
      if (!requested && !await Geolocator.isLocationServiceEnabled()) {
        if (!outdated()) _onLocationUnavailable(showNearby);
        return;
      }

      // 저장된 위치는 기존 지도 이동에만 쓰고, 가까운 화장실은 현재 위치로 계산한다.
      // 카드가 떠 있으면 지도가 이미 근처라, 새 위치를 찾은 뒤에만 옮긴다.
      if (!revisit && _firstRunStage == _FirstRunStage.hidden) {
        final last = await Geolocator.getLastKnownPosition().timeout(
          const Duration(seconds: 2),
          onTimeout: () => null,
        );
        if (last != null &&
            !outdated() &&
            (requested || gestures == _gestures)) {
          await _moveCamera(last.latitude, last.longitude);
        }
      }

      final position = await getCurrentPositionOnce();
      if (outdated() ||
          (showNearby
              ? _firstRunStage != _FirstRunStage.locating
              : !requested && gestures != _gestures)) {
        return;
      }
      if (revisit) {
        // 찾는 동안 카드를 닫았으면 지도도 그대로 둔다.
        if (!showNearby && !approximate && !_relocating) return;
        if (!_isOnTop) {
          _pendingRevisit = false;
          return;
        }
      }
      if (!showNearby) {
        _showReturnCard(
          NLatLng(position.latitude, position.longitude),
          approximate: approximate,
        );
      }
      await _moveCamera(position.latitude, position.longitude);
      if (!outdated() && _firstRunStage == _FirstRunStage.locating) {
        // 대략적인 위치로는 가장 가까운 곳과 거리를 말할 수 없다.
        if (approximate) {
          _browseTarget = NLatLng(position.latitude, position.longitude);
          _browseMap();
          return;
        }
        setState(() {
          _nearbyOrigin = NLatLng(position.latitude, position.longitude);
          _firstRunStage = _FirstRunStage.nearby;
        });
      }
    } catch (_) {
      if (!outdated()) _onLocationUnavailable(showNearby);
    } finally {
      // 화면을 떠났거나 다른 화면이 닫힐 때까지 미뤘으면 아직 끝난 것이 아니다.
      if (!outdated() && _pendingRevisit == null) {
        _session.needsLocation = false;
      }
    }
  }

  void _onLocationUnavailable(bool showNearby) {
    if (!mounted) return;
    if (!showNearby) {
      if (_relocating) {
        // 이전 추천을 남기지 않는다. 사용자가 닫은 것은 아니라 다시 찾으면 띄운다.
        _dismissFirstRun();
        _session.cardDone = false;
      }
      if (_isOnTop) _showSnackBar('현재 위치를 확인하지 못했어요.');
    } else if (_firstRunStage == _FirstRunStage.locating) {
      Analytics.instance.firstRunResult(
        FirstRunSource.gps,
        FirstRunOutcome.locationUnavailable,
      );
      setState(() {
        _locationUnavailable = true;
        _firstRunStage = _FirstRunStage.browse;
      });
    }
  }

  /// 내 화장실 화면이 열려 있으면 돌아온 뒤에 옮긴다.
  Future<void> _moveCamera(double lat, double lng) async {
    if (!mounted) return;
    final latLng = NLatLng(lat, lng);
    if (_publicLoads.ticket == null) {
      _deferredMove = latLng;
      return;
    }
    _currentCameraPosition = latLng;
    _currentZoom = 15;
    _autoMoves++;
    try {
      await _mapController?.updateCamera(
        NCameraUpdate.withParams(target: latLng, zoom: 15),
      );
    } finally {
      _autoMoves--;
    }
  }

  // ─────────────────────── 화장실 데이터 로드 ────────────────────────

  double _getDistanceByZoom(double zoom) {
    if (zoom >= 15) return 500;
    if (zoom >= 13) return 1000;
    return 2000;
  }

  void _loadToilets(NLatLng position, double zoom) {
    if (_publicLoads.ticket == null) return;
    _loadPending = false;
    final distance = _getDistanceByZoom(zoom);
    ref
        .read(mapProvider.notifier)
        .loadToilets(position.latitude, position.longitude, distance);
  }

  // ──────────────────────── 카메라 이벤트 ───────────────────────────

  void _onCameraChange(NCameraUpdateReason reason, bool isAnimated) {
    if (reason != NCameraUpdateReason.gesture) return;
    _gestures++;
    _session.needsLocation = false;
    _browseTarget = null;
    if (_firstRunStage == _FirstRunStage.nearby ||
        _firstRunStage == _FirstRunStage.locating) {
      _browseMap();
    } else if (_firstRunStage == _FirstRunStage.returning) {
      _dismissFirstRun();
    }
  }

  Future<void> _onCameraIdle() async {
    _loadPending = true;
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
    _leaveNearbyIfMoved();
    // 묶음 핀으로 자리를 옮겼으면 처음 자리가 아니라 옮긴 자리의 결과를 기다린다.
    if (_browseTarget != null && _autoMoves == 0) {
      _browseTarget = _currentCameraPosition;
    }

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
      unawaited(_resumePublicMap());
      _onCoverClosed();
    }
  }

  /// 내 화장실 화면이 열려 있는 동안 미룬 이동과 불러오기를 마저 한다.
  Future<void> _resumePublicMap() async {
    final target = _deferredMove;
    _deferredMove = null;
    if (target != null) await _moveCamera(target.latitude, target.longitude);
    if (mounted && (!_mapReady || _loadPending)) await _onCameraIdle();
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
      // 낮은 화면에서도 버튼까지 보이게 화면 절반 제한을 푼다.
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _ToiletBottomSheet(
        toilet: toilet,
        onDetailTap: toilet.seq == null
            ? null
            : () {
                Navigator.pop(ctx);
                unawaited(
                  context
                      .push('/detail/${toilet.seq}')
                      .whenComplete(_onCoverClosed),
                );
              },
        onNavigateTap: () {
          Navigator.pop(ctx);
          _showNavigationDialog(toilet);
        },
      ),
    ).whenComplete(() {
      _onCoverClosed();
      ref.read(mapProvider.notifier).clearSelection();
    });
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
    ).whenComplete(_onCoverClosed);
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
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _FilterBottomSheet(
        initialFilter: currentFilter,
        onApply: (filter) => ref.read(mapProvider.notifier).applyFilter(filter),
      ),
    ).whenComplete(_onCoverClosed);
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
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          // 칩은 그대로 두고 누르는 영역만 바 높이만큼 쓴다.
          crossAxisAlignment: CrossAxisAlignment.stretch,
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

  void _zoomOutForFirstRun() {
    unawaited(
      _mapController?.updateCamera(
        NCameraUpdate.withParams(
          target: _currentCameraPosition,
          zoom: _currentZoom >= 15 ? 13 : 11,
        ),
      ),
    );
  }

  void _reportFirstRunResultOnFrame(
    FirstRunSource source,
    FirstRunOutcome outcome,
  ) {
    final returning = _firstRunStage == _FirstRunStage.returning;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!returning) {
        Analytics.instance.firstRunResult(source, outcome);
      } else if (_reportedReturnResults.add(outcome)) {
        Analytics.instance.nearbyCard(outcome.value);
      }
    });
  }

  /// 두 번째 실행부터 뜬 카드이면 누른 버튼을 기록한다. 첫 실행 카드는 기록하지 않는다.
  VoidCallback _cardAction(String action, VoidCallback run) => () {
    if (_firstRunStage == _FirstRunStage.returning) {
      Analytics.instance.nearbyAction(action);
    }
    run();
  };

  /// 지금 목록이 [target] 주변을 불러온 결과인지.
  bool _isLoadedAt(NLatLng target, MapState state) {
    final center = state.loadedCenter;
    return center != null &&
        Geolocator.distanceBetween(
              target.latitude,
              target.longitude,
              center.latitude,
              center.longitude,
            ) <=
            25;
  }

  Widget _buildFirstRunCard(MapState state) {
    final locationAction =
        _approximateOnly || _isBlocked(_locationPermission)
        ? '위치 설정 열기'
        : '내 위치로 찾기';
    final requestLocation = _requestingLocation
        ? null
        : () => _requestLocation(openSettings: true);

    switch (_firstRunStage) {
      case _FirstRunStage.hidden:
        return const SizedBox.shrink();
      case _FirstRunStage.intro:
        return FirstRunCard(
          icon: Icons.wc_rounded,
          title: '가까운 화장실을 찾아요',
          description: '현재 위치를 사용하면 가까운 화장실과 길 안내를 바로 볼 수 있어요.',
          primaryLabel: locationAction,
          primaryIcon: Icons.my_location,
          onPrimary: requestLocation,
          secondaryLabel: '지도에서 찾기',
          onSecondary: _requestingLocation ? null : _chooseBrowseOnFirstRun,
        );
      case _FirstRunStage.locating:
        return FirstRunCard(
          icon: Icons.my_location,
          title: '현재 위치를 찾는 중이에요',
          description: '지도를 움직여 다른 지역을 먼저 볼 수도 있어요.',
          secondaryLabel: '지도에서 찾기',
          onSecondary: _browseMap,
          loading: true,
        );
      case _FirstRunStage.browse:
        final target = _browseTarget;
        final arrived = target == null || _isLoadedAt(target, state);
        if (arrived && state.error != null) {
          return _buildFirstRunError(FirstRunSource.map);
        }
        if (arrived && state.loadedCenter != null && !state.isLoading) {
          if (state.filteredToiletList.isEmpty) {
            return _buildFirstRunEmpty(state, FirstRunSource.map);
          }
          _reportFirstRunResultOnFrame(
            FirstRunSource.map,
            FirstRunOutcome.found,
          );
        }
        return FirstRunCard(
          icon: Icons.map_outlined,
          title: _locationUnavailable ? '현재 위치를 확인하지 못했어요' : '지도에서 화장실 찾기',
          description: '찾고 싶은 지역으로 지도를 움직이고 화장실 핀을 눌러보세요.',
          secondaryLabel: locationAction,
          onSecondary: requestLocation,
          onClose: _dismissFirstRun,
        );
      case _FirstRunStage.nearby:
      case _FirstRunStage.returning:
        if (_relocating) {
          return FirstRunCard(
            icon: Icons.my_location,
            title: '현재 위치를 찾는 중이에요',
            description: '지도를 움직여 다른 지역을 먼저 볼 수도 있어요.',
            loading: true,
            onClose: _cardAction('close', _dismissFirstRun),
          );
        }
        final origin = _nearbyOrigin!;
        if (state.isLoading || !_isLoadedAt(origin, state)) {
          return FirstRunCard(
            icon: Icons.wc_rounded,
            title: '근처 화장실을 찾는 중이에요',
            description: '현재 위치 주변의 화장실 정보를 불러오고 있어요.',
            secondaryLabel: _isFirstRun ? '지도에서 찾기' : null,
            onSecondary: _browseMap,
            loading: true,
            onClose: _cardAction('close', _dismissFirstRun),
          );
        }
        if (state.error != null) return _buildFirstRunError(FirstRunSource.gps);

        final pick = pickFirstRunToilet(
          state.filteredToiletList,
          latitude: origin.latitude,
          longitude: origin.longitude,
          now: widget.now(),
        );
        if (pick == null) {
          return _buildFirstRunEmpty(state, FirstRunSource.gps);
        }
        final (:toilet, meters: distance, :status) = pick;
        _reportFirstRunResultOnFrame(FirstRunSource.gps, FirstRunOutcome.found);
        final name = toilet.name?.trim();
        final distanceLabel = distance < 1000
            ? '${distance.round()} m'
            : '${(distance / 1000).toStringAsFixed(1)} km';
        return FirstRunCard(
          icon: Icons.wc_rounded,
          title: name == null || name.isEmpty ? '가까운 화장실' : name,
          description: status == OperatingStatus.open
              ? '지금 운영중인 가장 가까운 화장실 · 직선거리 약 $distanceLabel'
              : '운영시간 미확인 · 직선거리 약 $distanceLabel',
          primaryLabel: '길 안내',
          primaryIcon: Icons.directions_outlined,
          onPrimary: _cardAction(
            'directions',
            () => _showNavigationDialog(toilet),
          ),
          secondaryLabel: '화장실 정보',
          onSecondary: _cardAction(
            'info',
            () => _showToiletBottomSheet(toilet),
          ),
          onClose: _cardAction('close', _dismissFirstRun),
        );
    }
  }

  Widget _buildFirstRunEmpty(MapState state, FirstRunSource source) {
    _reportFirstRunResultOnFrame(source, FirstRunOutcome.empty);
    if (state.unknownHoursOffer > 0) return _buildNoOpenToiletCard(state);
    final filtered = state.filterState.hasAnyFilter;
    final canZoomOut = _currentZoom >= 13;
    return FirstRunCard(
      icon: Icons.search_off_rounded,
      // 핀은 있지만 모두 지금 닫힌 곳일 수 있다.
      title: state.filteredToiletList.isNotEmpty
          ? '지금 이용할 수 있는 화장실이 없어요'
          : filtered
          ? '필터에 맞는 화장실이 없어요'
          : '이 범위에 화장실이 없어요',
      description: filtered
          ? '필터를 해제하거나 다른 지역을 찾아보세요.'
          : '검색 범위를 넓히거나 지도를 움직여 보세요.',
      primaryLabel: filtered
          ? '필터 해제'
          : canZoomOut
          ? '범위 넓히기'
          : '지도 둘러보기',
      primaryIcon: filtered
          ? Icons.filter_alt_off_outlined
          : Icons.zoom_out_map,
      onPrimary: filtered
          ? _cardAction('clear_filter', _clearFilter)
          : canZoomOut
          ? _cardAction('widen', _zoomOutForFirstRun)
          : _cardAction('browse', _dismissFirstRun),
      onClose: _cardAction('close', _dismissFirstRun),
    );
  }

  void _clearFilter() =>
      ref.read(mapProvider.notifier).applyFilter(const FilterState());

  /// 운영중인 곳은 없지만 시간 미확인인 곳이 있을 때. 첫 실행 카드로도 쓴다.
  Widget _buildNoOpenToiletCard(MapState state) {
    final firstRun = _firstRunStage != _FirstRunStage.hidden;
    return NoOpenToiletCard(
      unknownCount: state.unknownHoursOffer,
      onShowUnknown: _cardAction('show_unknown', () {
        // 첫 실행 카드가 미확인인 곳을 추천하지 않도록 먼저 닫는다.
        if (firstRun) _dismissFirstRun();
        ref.read(mapProvider.notifier).showUnknownHours();
      }),
      onClearFilter: _cardAction('clear_filter', _clearFilter),
      onClose: firstRun ? _cardAction('close', _dismissFirstRun) : null,
    );
  }

  Widget _buildFirstRunError(FirstRunSource source) {
    _reportFirstRunResultOnFrame(source, FirstRunOutcome.error);
    return FirstRunCard(
      icon: Icons.cloud_off_outlined,
      title: '화장실 정보를 불러오지 못했어요',
      description: '연결을 확인하고 다시 시도해 주세요.',
      primaryLabel: '다시 시도',
      primaryIcon: Icons.refresh,
      onPrimary: _cardAction(
        'retry',
        () => _loadToilets(_currentCameraPosition, _currentZoom),
      ),
      onClose: _cardAction('close', _dismissFirstRun),
    );
  }

  /// 안내 카드와 아래 두 버튼. 카드는 필터 바를 덮지 않는 높이 안에서 줄어든다.
  Widget _buildBottomControls(Widget? card) => LayoutBuilder(
    builder: (context, constraints) {
      final showButtons = _mapController != null;
      final location = FloatingActionButton(
        heroTag: 'map-location',
        tooltip: '내 위치',
        onPressed: _requestingLocation ? null : _requestLocation,
        child: const Icon(Icons.my_location),
      );
      // 가로 화면은 카드를 버튼 위에 쌓을 높이가 없어 버튼 사이에 둔다.
      final sideways =
          card != null &&
          constraints.maxHeight < 260 &&
          constraints.maxWidth >= 560;
      // 큰 글꼴이면 카드 폭이 모자라 아이콘만 남긴다.
      final iconOnly =
          sideways && MediaQuery.textScalerOf(context).scale(14) > 18;
      final add = FloatingActionButton.extended(
        tooltip: iconOnly ? '내 화장실' : null,
        isExtended: !iconOnly,
        onPressed: () => unawaited(_createMyToilet()),
        icon: const Icon(Icons.add),
        label: const Text('내 화장실'),
      );
      if (sideways) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (showButtons) ...[location, const SizedBox(width: 12)],
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: card,
              ),
            ),
            if (showButtons) ...[const SizedBox(width: 12), add],
          ],
        );
      }
      return Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (card != null)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 10),
                child: card,
              ),
            ),
          SizedBox(
            height: 56,
            child: showButtons
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [location, add],
                  )
                : null,
          ),
        ],
      );
    },
  );

  // ────────────────────────────── UI ───────────────────────────────

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final mapState = ref.watch(mapProvider);

    final slots = _bottomSlots(MediaQuery.sizeOf(context).width);
    final showFirstRun = _firstRunStage != _FirstRunStage.hidden;

    return Scaffold(
      body: Stack(
        children: [
          // ── 네이버 지도 ──
          widget.mapBuilder(
            NaverMap(
              options: NaverMapViewOptions(
                initialCameraPosition: _initialCamera,
                // contentPadding 과 달리 지도 중심은 그대로다.
                logoMargin: EdgeInsets.fromLTRB(16, 16, 12, slots.logo),
              ),
              // Avoid the assertion reproduced during Android cluster transitions.
              clusterOptions: defaultTargetPlatform == TargetPlatform.android
                  ? const NaverMapClusteringOptions(
                      animationDuration: Duration.zero,
                    )
                  : const NaverMapClusteringOptions(),
              onMapReady: (controller) async {
                if (!mounted) return;
                _mapController = controller;
                setState(() {});
                final personal = ref.read(myToiletsProvider).valueOrNull;
                if (personal != null) {
                  unawaited(_updateMyToiletMarkers(personal));
                }
                // 지도가 준비되기 전에 받은 목록이 있으면 반영.
                _updateMarkers(ref.read(mapProvider).filteredToiletList);
                // 첫 onCameraIdle 이 컨트롤러 준비 전에 와서 무시되면, 위치 권한을
                // 거부한 사용자는 지도를 움직이기 전까지 마커가 없다. 여기서 첫 로드를 보장한다.
                if (_currentCameraPosition != _initialCamera.target) {
                  await _moveCamera(
                    _currentCameraPosition.latitude,
                    _currentCameraPosition.longitude,
                  );
                }
                if (!_mapReady && mounted) unawaited(_onCameraIdle());
              },
              onMapLongTapped: (_, position) =>
                  unawaited(_createMyToilet(position)),
              onCameraChange: _onCameraChange,
              onCameraIdle: _onCameraIdle,
            ),
          ),

          // ── 필터 칩 바 ──
          Positioned(
            top: topPadding,
            left: 0,
            right: 0,
            child: _buildFilterChipBar(mapState.filterState),
          ),

          // ── 시간 미확인 보기 표시 · 로딩 인디케이터 ──
          if (!showFirstRun)
            Positioned(
              top: topPadding + _kFilterBarHeight + 8,
              left: 16,
              right: 16,
              child: Column(
                children: [
                  if (mapState.showingUnknownHours) ...[
                    UnknownHoursNotice(
                      count: mapState.filteredToiletList.length,
                      onShowOpenOnly: ref
                          .read(mapProvider.notifier)
                          .hideUnknownHours,
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (mapState.isLoading)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        semanticsLabel: '화장실을 불러오는 중',
                      ),
                    ),
                ],
              ),
            ),

          // ── API 에러 카드 ──
          if (mapState.error != null && !showFirstRun)
            Positioned(
              bottom: slots.controls + 64,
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

          // ── 안내 카드 · 내 위치 · 내 화장실 ──
          Positioned(
            top: topPadding + _kFilterBarHeight,
            bottom: slots.controls,
            left: 16,
            right: 16,
            child: _buildBottomControls(
              showFirstRun
                  ? _buildFirstRunCard(mapState)
                  : mapState.unknownHoursOffer > 0 && mapState.error == null
                  ? _buildNoOpenToiletCard(mapState)
                  : null,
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
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          widthFactor: 1,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? color : Colors.white,
              border: Border.all(
                color: selected ? color : Colors.grey.shade300,
              ),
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
      child: SingleChildScrollView(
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
            // 칩의 누르는 영역(48)이 위아래로 더 커서 간격을 줄인다.
            const SizedBox(height: 2),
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

            const SizedBox(height: 14),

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
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? color : Colors.white,
                border: Border.all(
                  color: selected ? color : Colors.grey.shade300,
                ),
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
          ),
        ),
      ),
    );
  }
}

// ─────────────────────── 바텀시트 위젯 ──────────────────────────────

class _ToiletBottomSheet extends ConsumerStatefulWidget {
  final ToiletModel toilet;
  final VoidCallback? onDetailTap;
  final VoidCallback onNavigateTap;

  const _ToiletBottomSheet({
    required this.toilet,
    required this.onDetailTap,
    required this.onNavigateTap,
  });

  @override
  ConsumerState<_ToiletBottomSheet> createState() => _ToiletBottomSheetState();
}

class _ToiletBottomSheetState extends ConsumerState<_ToiletBottomSheet> {
  static const _saveFailedMessage = '즐겨찾기를 저장하지 못했어요. 다시 시도해 주세요.';
  bool _saveFailed = false;

  Future<void> _toggleFavorite() async {
    final toilet = widget.toilet;
    // 저장하는 동안 시트를 닫으면 ref 와 context 를 쓸 수 없어 먼저 읽어 둔다.
    final notifier = ref.read(favoritesProvider.notifier);
    final reviewPrompt = ref.read(reviewPromptServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    if (_saveFailed) setState(() => _saveFailed = false);
    try {
      if (notifier.isFavorite(toilet.seq)) {
        await notifier.removeFavorite(toilet.seq!);
      } else {
        await notifier.addFavorite(toilet);
        unawaited(
          reviewPrompt.recordSuccessfulCoreActionAndMaybeRequest(
            ReviewTrigger.favoriteAdded,
          ),
        );
      }
    } catch (_) {
      // 스낵바는 시트 뒤에 가려져, 시트가 열려 있으면 시트 안에서 알린다.
      if (mounted) {
        setState(() => _saveFailed = true);
      } else if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text(_saveFailedMessage)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final toilet = widget.toilet;
    final isFavorite = ref.watch(
      favoritesProvider.select((list) => list.any((t) => t.seq == toilet.seq)),
    );

    return SafeArea(
      child: SingleChildScrollView(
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
                  tooltip: isFavorite ? '즐겨찾기 삭제' : '즐겨찾기 추가',
                  icon: Icon(
                    isFavorite ? Icons.favorite : Icons.favorite_border,
                    color: isFavorite ? Colors.red : Colors.grey.shade400,
                  ),
                  onPressed: () => unawaited(_toggleFavorite()),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 8),

            if (_saveFailed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _saveFailedMessage,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),

            // 주소
            if (toilet.address != null)
              _InfoRow(icon: Icons.location_on_outlined, text: toilet.address!),

            // 개방시간
            _InfoRow(
              icon: Icons.access_time,
              text: OpeningHours.of(toilet).summaryAt(DateTime.now()),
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
                    onPressed: widget.onNavigateTap,
                    icon: const Icon(Icons.directions, size: 18),
                    label: const Text('길 안내'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: widget.onDetailTap,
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
