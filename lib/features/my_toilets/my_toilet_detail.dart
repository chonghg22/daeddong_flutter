import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:daeddong/features/my_toilets/my_toilet.dart';
import 'package:daeddong/features/my_toilets/my_toilet_editor.dart';
import 'package:daeddong/features/my_toilets/my_toilet_map.dart';
import 'package:daeddong/features/my_toilets/my_toilets_store.dart';

Future<void> openMyToiletDetail(BuildContext context, String id) =>
    Navigator.of(
      context,
      rootNavigator: true,
    ).push<void>(MaterialPageRoute(builder: (_) => _MyToiletDetail(id: id)));

Future<void> openMyToiletPreview(BuildContext context, MyToilet place) async {
  final showDetail = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final color = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        top: false,
        // 가로 화면·큰 글꼴에서 높이가 모자라면 스크롤한다.
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.lock_outline, size: 15, color: color.primary),
                  const SizedBox(width: 6),
                  const Text('내 화장실', style: TextStyle(fontSize: 13)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                place.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (place.hasMemo) ...[
                const SizedBox(height: 8),
                Text(
                  '메모 있음',
                  style: TextStyle(fontSize: 13, color: color.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton.icon(
                style: myToiletButtonStyle,
                onPressed: () => Navigator.pop(sheetContext, true),
                icon: const Icon(Icons.info_outline, size: 18),
                label: const Text('상세보기'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (showDetail == true && context.mounted) {
    await openMyToiletDetail(context, place.id);
  }
}

/// Used when the saved pin is outside the original public viewport.
Future<void> showSavedMyToiletOnMap(BuildContext context, MyToilet place) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => _SavedMyToiletMap(place: place)),
    );

class _SavedMyToiletMap extends ConsumerStatefulWidget {
  const _SavedMyToiletMap({required this.place});
  final MyToilet place;

  @override
  ConsumerState<_SavedMyToiletMap> createState() => _SavedMyToiletMapState();
}

class _SavedMyToiletMapState extends ConsumerState<_SavedMyToiletMap> {
  bool _previewOpen = false;
  MyToilet? get _current => ref
      .read(myToiletsProvider)
      .valueOrNull
      ?.where((place) => place.id == widget.place.id)
      .firstOrNull;

  Future<void> _showPreview() async {
    final place = _current;
    if (_previewOpen || place == null || !mounted) return;
    _previewOpen = true;
    try {
      await openMyToiletPreview(context, place);
      if (mounted && _current == null) Navigator.pop(context);
    } finally {
      _previewOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final place = ref
        .watch(myToiletsProvider)
        .valueOrNull
        ?.where((entry) => entry.id == widget.place.id)
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('내 화장실')),
      body: place == null
          ? const SizedBox.shrink()
          : MyToiletMap(
              key: ValueKey(place.position),
              position: place.position,
              interactive: true,
              showPin: false,
              onMapReady: (controller) async {
                try {
                  final image = await myToiletPinImage(context);
                  if (!mounted || _current?.position != place.position) return;
                  final marker = myToiletMarker(
                    place,
                    image,
                    'personal-focused',
                  );
                  marker.setOnTapListener((_) {
                    if (mounted) _showPreview();
                  });
                  await controller.addOverlay(marker);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('개인 핀을 표시하지 못했어요.')),
                    );
                  }
                }
              },
            ),
    );
  }
}

class _MyToiletDetail extends ConsumerStatefulWidget {
  const _MyToiletDetail({required this.id});
  final String id;

  @override
  ConsumerState<_MyToiletDetail> createState() => _MyToiletDetailState();
}

class _MyToiletDetailState extends ConsumerState<_MyToiletDetail> {
  bool _deleting = false;

  Future<void> _delete(MyToilet place) async {
    if (_deleting) return;
    setState(() => _deleting = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('내 화장실 삭제'),
          content: Text('‘${place.name}’ 항목을 삭제할까요?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              child: const Text('삭제'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final deleted = await ref
          .read(myToiletsProvider.notifier)
          .remove(place.id);
      if (!mounted) return;
      Navigator.pop(context);
      if (deleted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('내 화장실을 삭제했어요')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('삭제하지 못했어요. 다시 시도해 주세요.')));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    final place = ref
        .watch(myToiletsProvider)
        .valueOrNull
        ?.where((entry) => entry.id == widget.id)
        .firstOrNull;
    return PopScope(
      canPop: !_deleting,
      child: Scaffold(
        appBar: AppBar(title: const Text('내 화장실')),
        body: place == null
            ? const Center(child: Text('저장한 화장실을 찾을 수 없어요.'))
            : SafeArea(
                top: false,
                child: LayoutBuilder(
                  builder: (context, constraints) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: MyToiletMap(
                          key: ValueKey(place.position),
                          position: place.position,
                        ),
                      ),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: constraints.maxHeight * .52,
                        ),
                        child: ColoredBox(
                          color: color.surfaceContainerLow,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  place.name,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (place.hasMemo) ...[
                                  const SizedBox(height: 10),
                                  Visibility(
                                    visible: !_deleting,
                                    maintainState: true,
                                    maintainAnimation: true,
                                    maintainSize: true,
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Icon(
                                          Icons.notes,
                                          size: 18,
                                          color: color.onSurfaceVariant,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            place.memo,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              height: 1.55,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 13),
                                const MyToiletPrivacyNote(),
                                const SizedBox(height: 18),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: _deleting
                                            ? null
                                            : () => _delete(place),
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          size: 18,
                                        ),
                                        label: const Text('삭제'),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: FilledButton.icon(
                                        style: myToiletButtonStyle,
                                        onPressed: _deleting
                                            ? null
                                            : () => editMyToilet(
                                                context,
                                                position: place.position,
                                                zoom: 16,
                                                existing: place,
                                              ),
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 18,
                                        ),
                                        label: const Text('수정'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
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
