import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/favorites/providers/favorites_provider.dart';

/// 최근에 정보나 길 안내를 연 공중화장실. 휴대폰에만 두고 서버로 보내지 않는다.
class RecentToiletsNotifier extends StateNotifier<List<ToiletModel>> {
  RecentToiletsNotifier() : super(const []) {
    _loaded = _load();
  }

  static const _key = 'recent_toilets_json';
  static const maxCount = 10;

  late final Future<void> _loaded;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = (prefs.getStringList(_key) ?? const [])
          .map(
            (e) => ToiletModel.fromJson(jsonDecode(e) as Map<String, dynamic>),
          )
          .toList();
      if (mounted) state = saved;
    } catch (_) {
      // 읽지 못하면 빈 목록으로 시작한다.
    }
  }

  Future<void> add(ToiletModel toilet) async {
    if (toilet.seq == null) return;
    await _loaded;
    if (!mounted) return;
    state = [
      toilet,
      ...state.where((t) => t.seq != toilet.seq),
    ].take(maxCount).toList();
    await _save();
  }

  Future<void> clear() async {
    await _loaded;
    if (!mounted) return;
    state = const [];
    await _save();
  }

  Future<void> _save() async {
    final list = state.map((t) => jsonEncode(t.toJson())).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, list);
  }
}

final recentToiletsProvider =
    StateNotifierProvider<RecentToiletsNotifier, List<ToiletModel>>(
      (ref) => RecentToiletsNotifier(),
    );

/// 즐겨찾기 탭에 넣는 "최근 본 화장실". 이미 저장한 곳은 빼고, 없으면 자리를 차지하지 않는다.
class RecentToiletsSection extends ConsumerWidget {
  const RecentToiletsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(favoritesProvider).map((t) => t.seq).toSet();
    final recent = ref
        .watch(recentToiletsProvider)
        .where((t) => !saved.contains(t.seq))
        .toList();
    if (recent.isEmpty) return const SizedBox.shrink();

    final now = DateTime.now();
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 0),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '최근 본 화장실',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: () =>
                    unawaited(ref.read(recentToiletsProvider.notifier).clear()),
                child: const Text('기록 지우기'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(
            '하트를 누르면 즐겨찾기에 저장돼요. 이 목록은 휴대폰에만 있어요.',
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
          ),
        ),
        for (final toilet in recent)
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
            onTap: () => context.push('/detail/${toilet.seq}'),
            leading: Icon(Icons.history, color: colors.onSurfaceVariant),
            title: Text(
              toilet.name ?? '화장실',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              OpeningHours.of(toilet).summaryAt(now),
              style: const TextStyle(fontSize: 13),
            ),
            trailing: IconButton(
              tooltip: '즐겨찾기에 저장',
              icon: const Icon(Icons.favorite_border),
              onPressed: () => unawaited(
                ref.read(favoritesProvider.notifier).addFavorite(toilet),
              ),
            ),
          ),
      ],
    );
  }
}
