import 'package:flutter/material.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:daeddong/features/my_toilets/my_toilet.dart';
import 'package:daeddong/features/my_toilets/my_toilet_map.dart';
import 'package:daeddong/features/my_toilets/my_toilets_store.dart';

Future<NLatLng?> chooseMyToiletPosition(
  BuildContext context,
  NLatLng initialPosition,
  double zoom,
) => Navigator.of(context, rootNavigator: true).push<NLatLng>(
  MaterialPageRoute(
    builder: (_) => _PositionPicker(position: initialPosition, zoom: zoom),
  ),
);

class _PositionPicker extends StatefulWidget {
  const _PositionPicker({required this.position, required this.zoom});
  final NLatLng position;
  final double zoom;

  @override
  State<_PositionPicker> createState() => _PositionPickerState();
}

class _PositionPickerState extends State<_PositionPicker> {
  NaverMapController? _controller;
  bool _moving = false;
  bool _confirming = false;

  Future<void> _confirm() async {
    if (_confirming || _moving) return;
    setState(() => _confirming = true);
    try {
      final camera = await _controller?.getCameraPosition();
      if (mounted && camera != null && !_moving) {
        Navigator.pop(context, camera.target);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('위치를 선택하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('위치 선택')),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: MyToiletMap(
              position: widget.position,
              zoom: widget.zoom,
              interactive: true,
              onMapReady: (controller) {
                if (mounted) setState(() => _controller = controller);
              },
              onCameraChange: (_, _) {
                if (!_moving && mounted) setState(() => _moving = true);
              },
              onCameraIdle: () {
                if (_moving && mounted) setState(() => _moving = false);
              },
            ),
          ),
          Container(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '지도를 움직여 핀을 맞춰주세요',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: myToiletButtonStyle,
                  onPressed: _controller == null || _moving || _confirming
                      ? null
                      : _confirm,
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('이 위치 선택'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

final myToiletButtonStyle = FilledButton.styleFrom(
  minimumSize: const Size(64, 48),
);

Future<MyToilet?> editMyToilet(
  BuildContext context, {
  required NLatLng position,
  required double zoom,
  MyToilet? existing,
}) => Navigator.of(context, rootNavigator: true).push<MyToilet>(
  MaterialPageRoute(
    builder: (_) =>
        _Editor(initialPosition: position, zoom: zoom, existing: existing),
  ),
);

class _Editor extends ConsumerStatefulWidget {
  const _Editor({
    required this.initialPosition,
    required this.zoom,
    this.existing,
  });
  final NLatLng initialPosition;
  final double zoom;
  final MyToilet? existing;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _memo = TextEditingController(text: widget.existing?.memo);
  late NLatLng _position = widget.initialPosition;
  bool _saving = false;
  bool _choosing = false;

  @override
  void dispose() {
    _name.dispose();
    _memo.dispose();
    super.dispose();
  }

  Future<void> _changePosition() async {
    if (_choosing) return;
    setState(() => _choosing = true);
    FocusScope.of(context).unfocus();
    final result = await chooseMyToiletPosition(
      context,
      _position,
      widget.zoom,
    );
    if (!mounted) return;
    setState(() {
      if (result != null) _position = result;
      _choosing = false;
    });
  }

  Future<void> _save() async {
    if (_saving || _choosing || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final store = ref.read(myToiletsProvider.notifier);
      final existing = widget.existing;
      final name = _name.text;
      final memo = _memo.text;
      final MyToilet place;
      if (existing == null) {
        final result = await store.add(
          latitude: _position.latitude,
          longitude: _position.longitude,
          name: name,
          memo: memo,
        );
        if (!result.created) throw const DuplicateMyToilet();
        place = result.place;
      } else {
        place = await store.edit(
          MyToilet(
            id: existing.id,
            latitude: _position.latitude,
            longitude: _position.longitude,
            name: name,
            memo: memo,
          ),
        );
      }
      if (mounted) Navigator.pop(context, place);
    } catch (error) {
      if (!mounted) return;
      final message = error is DuplicateMyToilet
          ? '같은 내 화장실이 이미 저장돼 있어요.'
          : '저장하지 못했어요. 다시 시도해 주세요.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.existing != null;
    final color = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(10));
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(edit ? '내 화장실 수정' : '내 화장실 추가')),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: Form(
                  key: _form,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          height: 230,
                          child: MyToiletMap(
                            key: ValueKey(_position),
                            position: _position,
                            zoom: widget.zoom,
                          ),
                        ),
                      ),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 2,
                        ),
                        minLeadingWidth: 24,
                        leading: Icon(
                          Icons.location_on_outlined,
                          color: color.primary,
                        ),
                        title: Text(
                          edit ? '저장한 위치' : '선택한 위치',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: TextButton(
                          onPressed: _saving || _choosing
                              ? null
                              : _changePosition,
                          child: const Text('위치 변경'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _name,
                        enabled: !_saving,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: '이름',
                          border: border,
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? '이름을 입력해 주세요.'
                            : null,
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: _memo,
                        enabled: !_saving,
                        maxLines: 3,
                        autocorrect: false,
                        enableSuggestions: false,
                        enableIMEPersonalizedLearning: false,
                        decoration: InputDecoration(
                          labelText: '메모 (선택)',
                          hintText: '예: 2층 · 동쪽 출입구 옆\n출입문 비밀번호 0000#',
                          hintMaxLines: 3,
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          alignLabelWithHint: true,
                          border: border,
                        ),
                      ),
                      const SizedBox(height: 16),
                      MyToiletPrivacyNote(expanded: !edit),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: myToiletButtonStyle,
                    onPressed: _saving || _choosing ? null : _save,
                    child: Text(edit ? '변경사항 저장' : '저장'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MyToiletPrivacyNote extends StatelessWidget {
  const MyToiletPrivacyNote({super.key, this.expanded = false});
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.lock_outline, size: 17, color: color.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '이 기기에만 저장돼요',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color.onSurfaceVariant,
                ),
              ),
              if (expanded) ...[
                const SizedBox(height: 4),
                Text(
                  '기기를 바꾸거나 앱을 삭제하면 복원할 수 없어요.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: color.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
