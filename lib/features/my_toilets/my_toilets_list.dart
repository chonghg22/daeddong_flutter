import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:daeddong/features/my_toilets/my_toilet.dart';
import 'package:daeddong/features/my_toilets/my_toilet_detail.dart';
import 'package:daeddong/features/my_toilets/my_toilet_editor.dart';
import 'package:daeddong/features/my_toilets/my_toilets_store.dart';

class MyToiletsList extends ConsumerStatefulWidget {
  const MyToiletsList({super.key});

  @override
  ConsumerState<MyToiletsList> createState() => _MyToiletsListState();
}

class _MyToiletsListState extends ConsumerState<MyToiletsList>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final color = Theme.of(context).colorScheme;
    return ref
        .watch(myToiletsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('내 화장실을 불러오지 못했어요.'),
                TextButton(
                  onPressed: () => ref.invalidate(myToiletsProvider),
                  child: const Text('재시도'),
                ),
              ],
            ),
          ),
          data: (places) {
            final results = searchMyToilets(places, _search.text);
            return ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.only(top: 14),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 13),
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: '이름으로 검색',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '검색어 지우기',
                              onPressed: () => setState(_search.clear),
                              icon: const Icon(Icons.close),
                            ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 7),
                  child: MyToiletPrivacyNote(),
                ),
                if (results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _search.text.trim().isEmpty
                          ? '저장한 내 화장실이 없어요'
                          : '검색 결과가 없어요',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final place in results) ...[
                  ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      openMyToiletDetail(context, place.id);
                    },
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: Colors.green.shade50,
                      ),
                      child: Icon(Icons.lock_outline, color: color.primary),
                    ),
                    title: Text(
                      place.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: place.hasMemo
                        ? const Text('메모 있음', style: TextStyle(fontSize: 13))
                        : null,
                    trailing: Icon(Icons.chevron_right, color: color.outline),
                  ),
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: color.outlineVariant,
                  ),
                ],
              ],
            );
          },
        );
  }
}
