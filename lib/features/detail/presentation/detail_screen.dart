import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:go_router/go_router.dart';

import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/core/services/review_prompt_service.dart';
import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:daeddong/core/utils/safe_launch.dart';
import 'package:daeddong/features/detail/providers/detail_provider.dart';
import 'package:daeddong/features/favorites/providers/favorites_provider.dart';

class DetailScreen extends ConsumerStatefulWidget {
  final int seq;

  const DetailScreen({super.key, required this.seq});

  @override
  ConsumerState<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends ConsumerState<DetailScreen> {
  bool _removingMissing = false;

  @override
  void initState() {
    super.initState();
    Analytics.instance.detailView();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(detailProvider.notifier).loadToiletDetail(widget.seq);
    });
  }

  // ─────────────────────── 즐겨찾기 토글 ───────────────────────────

  Future<void> _toggleFavorite(ToiletModel toilet) async {
    final notifier = ref.read(favoritesProvider.notifier);
    // 저장하는 동안 화면을 나가면 ref 를 쓸 수 없어 먼저 읽어 둔다.
    final reviewPrompt = ref.read(reviewPromptServiceProvider);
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('즐겨찾기를 저장하지 못했어요. 다시 시도해 주세요.')),
      );
    }
  }

  // ─────────────────────── 없어진 화장실 ───────────────────────────

  void _leave() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      context.go('/favorites');
    }
  }

  Future<void> _removeMissingFavorite() async {
    if (_removingMissing) return;
    _removingMissing = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(favoritesProvider.notifier).removeFavorite(widget.seq);
      if (!mounted) return;
      // 지우는 사이 뒤로 갔으면 이미 돌아간 화면을 또 옮기지 않는다.
      if (ModalRoute.of(context)?.isCurrent ?? true) _leave();
      messenger.showSnackBar(
        const SnackBar(content: Text('즐겨찾기에서 지웠어요.')),
      );
    } catch (_) {
      _removingMissing = false;
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('삭제하지 못했어요. 다시 시도해 주세요.')),
      );
    }
  }

  // ─────────────────────── 길 안내 다이얼로그 ──────────────────────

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
              unawaited(_launchKakaoMap(toilet));
            },
            child: const Text('카카오맵'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(_launchNaverMap(toilet));
            },
            child: const Text('네이버맵'),
          ),
        ],
      ),
    );
  }

  Future<void> _launchKakaoMap(ToiletModel toilet) async {
    Analytics.instance.directions('kakao');
    final appUrl = Uri.parse(
      'kakaomap://route?ep=${toilet.latitude},${toilet.longitude}&by=FOOT',
    );
    final launched = await safeLaunchUrl(appUrl);
    if (launched) {
      _recordNavigationSuccess();
      return;
    }

    final storeUrl = Platform.isIOS
        ? Uri.parse('https://apps.apple.com/app/id304608425')
        : Uri.parse(
            'https://play.google.com/store/apps/details?id=net.daum.android.map',
          );
    final openedStore = await safeLaunchUrl(
      storeUrl,
      mode: LaunchMode.externalApplication,
    );
    if (!openedStore) _showLaunchFailed();
  }

  Future<void> _launchNaverMap(ToiletModel toilet) async {
    Analytics.instance.directions('naver');
    final name = Uri.encodeComponent(toilet.name ?? '화장실');
    final appUrl = Uri.parse(
      'nmap://navigation?dlat=${toilet.latitude}&dlng=${toilet.longitude}&dname=$name&appname=kr.co.daeddong',
    );
    final launched = await safeLaunchUrl(appUrl);
    if (launched) {
      _recordNavigationSuccess();
      return;
    }

    final storeUrl = Platform.isIOS
        ? Uri.parse('https://apps.apple.com/app/id311867728')
        : Uri.parse(
            'https://play.google.com/store/apps/details?id=com.nhn.android.nmap',
          );
    final openedStore = await safeLaunchUrl(
      storeUrl,
      mode: LaunchMode.externalApplication,
    );
    if (!openedStore) _showLaunchFailed();
  }

  void _showLaunchFailed() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('지도 앱을 열 수 없어요.')));
  }

  void _recordNavigationSuccess() {
    unawaited(
      ref
          .read(reviewPromptServiceProvider)
          .recordSuccessfulCoreActionAndMaybeRequest(ReviewTrigger.navigation),
    );
  }

  // ────────────────────────────── UI ───────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(detailProvider);
    // 저장해 둔 값. 서버에서 없어진 화장실은 이 이름·주소로 알려 준다.
    final saved = ref.watch(
      favoritesProvider.select((list) {
        for (final toilet in list) {
          if (toilet.seq == widget.seq) return toilet;
        }
        return null;
      }),
    );
    final isFavorite = saved != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          state.toilet?.name ?? (state.notFound ? saved?.name : null) ?? '화장실 상세',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (state.toilet != null)
            IconButton(
              tooltip: isFavorite ? '즐겨찾기 삭제' : '즐겨찾기 추가',
              icon: Icon(
                isFavorite ? Icons.favorite : Icons.favorite_border,
                color: isFavorite ? Colors.red : null,
              ),
              onPressed: () => unawaited(_toggleFavorite(state.toilet!)),
            ),
        ],
      ),
      body: state.notFound ? _buildNotFound(saved) : _buildBody(state),
    );
  }

  Widget _buildNotFound(ToiletModel? saved) {
    return SafeArea(
      child: Center(
        // 큰 글꼴·가로 화면에서 높이가 모자라면 스크롤한다.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.wrong_location_outlined,
                size: 56,
                color: Colors.grey.shade600,
              ),
              const SizedBox(height: 16),
              const Text(
                '더 이상 찾을 수 없는 화장실이에요',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                '화장실 정보에서 없어져 상세 내용을 볼 수 없어요.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
              ),
              if (saved?.address != null) ...[
                const SizedBox(height: 16),
                Text(
                  '저장한 주소: ${saved!.address}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                ),
              ],
              const SizedBox(height: 24),
              if (saved != null) ...[
                FilledButton.icon(
                  onPressed: () => unawaited(_removeMissingFavorite()),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('즐겨찾기에서 지우기'),
                ),
                const SizedBox(height: 8),
                TextButton(onPressed: _leave, child: const Text('그대로 두기')),
              ] else
                FilledButton(onPressed: _leave, child: const Text('돌아가기')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(DetailState state) {
    if (state.isLoading) {
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: '불러오는 중'),
      );
    }

    if (state.error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.red),
            const SizedBox(height: 12),
            const Text('데이터를 불러오지 못했어요.', style: TextStyle(fontSize: 15)),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => ref
                  .read(detailProvider.notifier)
                  .loadToiletDetail(widget.seq),
              icon: const Icon(Icons.refresh),
              label: const Text('재시도'),
            ),
          ],
        ),
      );
    }

    final toilet = state.toilet;
    if (toilet == null) return const SizedBox.shrink();

    final openingHours = OpeningHours.of(toilet);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 운영 상태 뱃지 ──
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _OperatingBadge(status: openingHours.statusAt(DateTime.now())),
              if (toilet.toiletType != null)
                _TypeBadge(type: toilet.toiletType!),
            ],
          ),
          const SizedBox(height: 20),

          // ── 기본 정보 ──
          const _SectionTitle(title: '기본 정보'),
          const SizedBox(height: 8),
          _InfoCard(
            children: [
              if (toilet.address != null)
                _InfoRow(
                  icon: Icons.location_on_outlined,
                  label: '주소',
                  value: toilet.address!,
                ),
              _InfoRow(
                icon: Icons.access_time,
                label: '운영시간',
                value: openingHours.label,
              ),
              if (toilet.countMan != null || toilet.countWomen != null)
                _InfoRow(
                  icon: Icons.wc,
                  label: '대변기 수',
                  value:
                      '남성 ${toilet.countMan ?? 0}개 / 여성 ${toilet.countWomen ?? 0}개',
                ),
            ],
          ),

          const SizedBox(height: 20),

          // ── 편의 시설 ──
          const _SectionTitle(title: '편의 시설'),
          const SizedBox(height: 8),
          _InfoCard(
            children: [
              _FacilityRow(
                icon: Icons.child_care,
                label: '기저귀 교환대',
                value: toilet.babyYn,
              ),
              _FacilityRow(
                icon: Icons.accessible,
                label: '장애인 화장실',
                value: toilet.unusualYn,
              ),
              _FacilityRow(
                icon: Icons.videocam_outlined,
                label: 'CCTV',
                value: toilet.cctvYn,
              ),
              _FacilityRow(
                icon: Icons.notifications_active_outlined,
                label: '비상벨',
                value: toilet.alarmYn,
              ),
            ],
          ),

          // ── 비고 ──
          if (toilet.etc != null && toilet.etc!.isNotEmpty) ...[
            const SizedBox(height: 20),
            const _SectionTitle(title: '비고'),
            const SizedBox(height: 8),
            _InfoCard(
              children: [
                Text(
                  toilet.etc!,
                  style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
                ),
              ],
            ),
          ],

          const SizedBox(height: 32),

          // ── 길 안내 버튼 ──
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _showNavigationDialog(toilet),
              icon: const Icon(Icons.directions),
              label: const Text('길 안내'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                textStyle: const TextStyle(fontSize: 16),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ── 정보 오류 신고 ──
          Center(
            child: TextButton.icon(
              onPressed: () {
                final name = Uri.encodeComponent(toilet.name ?? '');
                context.push('/report/${toilet.seq}?name=$name');
              },
              icon: Icon(
                Icons.flag_outlined,
                size: 16,
                color: Colors.grey.shade500,
              ),
              label: Text(
                '정보 오류 신고',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────── 보조 위젯 ───────────────────────────────────

class _OperatingBadge extends StatelessWidget {
  final OperatingStatus status;

  const _OperatingBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      OperatingStatus.open => Colors.green,
      OperatingStatus.closed => Colors.red,
      OperatingStatus.unknown => Colors.blueGrey,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: color.shade100,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: color.shade700,
        ),
      ),
    );
  }
}

class _TypeBadge extends StatelessWidget {
  final String type;

  const _TypeBadge({required this.type});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        type,
        style: TextStyle(fontSize: 13, color: Colors.blue.shade700),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;

  const _SectionTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final List<Widget> children;

  const _InfoCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.grey.shade500),
          const SizedBox(width: 8),
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
            ),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}

class _FacilityRow extends StatelessWidget {
  final IconData icon;
  final String label;

  /// 원본의 Y/N 값. 그 밖의 값은 모르는 것이라 '없음'으로 단정하지 않는다.
  final String? value;

  const _FacilityRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final (iconColor, labelColor, status) = switch (value) {
      'Y' => (
          Colors.green.shade500,
          Colors.black87,
          Icon(
            Icons.check_circle,
            semanticLabel: '있음',
            size: 18,
            color: Colors.green.shade400,
          ) as Widget,
        ),
      'N' => (
          Colors.grey.shade400,
          Colors.grey.shade400,
          Icon(
            Icons.cancel_outlined,
            semanticLabel: '없음',
            size: 18,
            color: Colors.grey.shade300,
          ),
        ),
      _ => (
          Colors.grey.shade600,
          Colors.grey.shade700,
          Text(
            '정보 없음',
            style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
          ),
        ),
    };
    // 화면 읽기에서 '시설 이름 + 있음/없음/정보 없음'을 한 번에 읽게 한다.
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(icon, size: 18, color: iconColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 13, color: labelColor),
              ),
            ),
            const SizedBox(width: 8),
            status,
          ],
        ),
      ),
    );
  }
}
