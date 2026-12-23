import 'package:flutter/material.dart';

import 'package:daeddong/features/map/presentation/first_run_card.dart';

/// "운영중" 필터 결과가 0건이고 시간 미확인인 곳이 있을 때의 안내.
class NoOpenToiletCard extends StatelessWidget {
  const NoOpenToiletCard({
    super.key,
    required this.unknownCount,
    required this.onShowUnknown,
    required this.onClearFilter,
    this.onClose,
  });

  final int unknownCount;
  final VoidCallback onShowUnknown;
  final VoidCallback onClearFilter;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return FirstRunCard(
      icon: Icons.search_off_rounded,
      title: '운영중으로 확인된 화장실이 없어요',
      description: '시간을 알 수 없는 곳은 닫혀 있을 수도 있어요.',
      primaryLabel: '시간 미확인 $unknownCount곳도 보기',
      primaryIcon: Icons.help_outline,
      onPrimary: onShowUnknown,
      secondaryLabel: '필터 해제',
      onSecondary: onClearFilter,
      onClose: onClose,
    );
  }
}

/// 지도에 시간 미확인인 곳을 보여 주는 동안 계속 띄우는 표시.
class UnknownHoursNotice extends StatelessWidget {
  const UnknownHoursNotice({
    super.key,
    required this.count,
    required this.onShowOpenOnly,
  });

  final int count;
  final VoidCallback onShowOpenOnly;

  @override
  Widget build(BuildContext context) {
    final color = Colors.blueGrey;
    return Material(
      elevation: 3,
      color: color.shade50,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        child: Row(
          children: [
            Icon(Icons.help_outline, size: 20, color: color.shade700),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '시간 미확인 $count곳을 보고 있어요',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: color.shade900,
                    ),
                  ),
                  Text(
                    '지금 닫혀 있을 수도 있어요',
                    style: TextStyle(fontSize: 12, color: color.shade700),
                  ),
                ],
              ),
            ),
            TextButton(onPressed: onShowOpenOnly, child: const Text('운영중만 보기')),
          ],
        ),
      ),
    );
  }
}
