import 'package:daeddong/core/utils/opening_hours.dart';

/// `open_time`, `close_time` 에 넣을 값. 앱의 [OpeningHours] 규칙에 맞춘다.
///
/// - 확실한 시간: 두 칸에 나눠 넣는다.
/// - 요일 조건처럼 단정할 수 없는 시간: 원문을 close 에만 넣는다.
///   앱은 "시간 미확인 · 원문" 으로 보여 준다.
/// - 모르는 시간: 둘 다 비운다. 앱은 "시간 미확인" 으로 보여 준다.
typedef Hours = ({String? open, String? close});

const Hours unknownHours = (open: null, close: null);
const Hours allDayHours = (open: '00:00', close: '24:00');

/// 이보다 긴 문구는 화면에 다 안 들어가므로 비운다.
const maxTextLength = 50;

final _range = RegExp(
  r'^(\d{1,2}):?(\d{2})?시?\s*[~-]\s*(익일)?\s*(\d{1,2}):?(\d{2})?시?$',
);
final _phone = RegExp(r'\d{2,4}-\d{3,4}-\d{4}');

/// 서울시 파일의 '개방시간' 과 휴무 요일 칸.
///
/// 휴무 요일은 원본의 '소재지 용도' 칸에 들어 있다(머리글이 어긋나 있음).
/// '평일' 이라고 적힌 340행 중 336행에서 이 칸이 토요일·일요일(·공휴일)이다.
Hours seoulHours(String raw, String closedDays) {
  var text = _squash(raw.replaceAll('|', ' ').replaceAll('::', ':'));
  text = text.replaceFirst(RegExp(r'^기타 ?'), '');
  text = text.replaceFirst(RegExp(r' 기타$'), '');
  if (text == '24시간') text = '상시(24시간)';

  final days = _squash(closedDays.replaceAll('|', ' '));
  final wrapped = RegExp(r'^정시 ?\( ?([^()]*?)(, ?평일)? ?\)$').firstMatch(text);
  if (wrapped != null) {
    text = '${wrapped[1]!}${wrapped[2] == null ? '' : ' (평일)'}';
  } else {
    text = text.replaceFirst(RegExp(r'^정시 ?:? ?(?=\d)'), '');
  }
  if (text == '영업시작~종료') text = '영업시간 내';

  if (text == '상시(24시간)') {
    return days.isEmpty ? allDayHours : _text('24시간 (${_dayNote(days)})');
  }
  if (days.isEmpty) return _definite(text) ?? _text(text);
  if (text.endsWith('(평일)') && _weekendOnly(days)) return _text(text);
  return _text(text.isEmpty ? '' : '$text (${_dayNote(days)})');
}

/// 제주시 파일의 '개방 시간 정보'.
Hours jejuHours(String raw) {
  var text = _squash(raw);
  if (text == '상시') return allDayHours;
  if (text == '불규칙') return (open: '불규칙', close: null);
  // 평일과 주말이 같으면 매일 같은 시간이다.
  final everyDay = RegExp(r'^\(평일/주말\)([^/+]*)$').firstMatch(text);
  if (everyDay != null) text = everyDay[1]!;
  return _definite(text) ?? _text(text);
}

Hours? _definite(String text) {
  final m = _range.firstMatch(text);
  if (m == null) return null;
  final start = int.parse(m[1]!), end = int.parse(m[4]!);
  if (m[3] != null && end >= start) return null;
  final hours = (
    open: '${m[1]!.padLeft(2, '0')}:${m[2] ?? '00'}',
    close: '${m[4]!.padLeft(2, '0')}:${m[5] ?? '00'}',
  );
  return isKnown(hours) ? hours : null;
}

Hours _text(String text) {
  if (text.isEmpty || text.length > maxTextLength || _phone.hasMatch(text)) {
    return unknownHours;
  }
  final hours = (open: null, close: text);
  // 조건이 붙은 문구를 앱이 확정 시간으로 읽으면 안 된다.
  return isKnown(hours) ? unknownHours : hours;
}

/// 앱이 이 값을 확정 시간으로 해석하는지.
bool isKnown(Hours hours) =>
    OpeningHours.parse(
      hours.open,
      hours.close,
    ).statusAt(DateTime(2026, 1, 1, 12)) !=
    OperatingStatus.unknown;

const _dayNames = {'월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일', '공휴일'};

bool _weekendOnly(String days) =>
    days.split(' ').every({'토요일', '일요일', '공휴일'}.contains);

/// 쉬는 날이 셋 이하로 분명할 때만 적는다. 거의 모든 요일이 적힌 행은
/// 여는 날을 적은 것일 수도 있다.
String _dayNote(String days) {
  final list = days.split(' ');
  return list.length <= 3 && list.every(_dayNames.contains)
      ? '${list.map((d) => d == '공휴일' ? d : d[0]).join('·')} 휴무'
      : '요일 확인 필요';
}

String _squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
