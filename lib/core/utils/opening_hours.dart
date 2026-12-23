import 'package:daeddong/data/models/toilet_model.dart';

/// 지금 이용할 수 있는지. 확실하지 않으면 [unknown] 이다.
enum OperatingStatus {
  open('운영중'),
  closed('운영종료'),
  unknown('시간 미확인');

  final String label;

  const OperatingStatus(this.label);
}

/// 화장실 운영시간 해석. 상세 화면, 지도 요약 시트, 지도 필터가 함께 쓴다.
///
/// 공공데이터 값은 형식이 제각각이다. 값 전체가 아는 형태일 때만 해석하고,
/// 요일·계절 조건처럼 남는 문구가 있으면 추측하지 않고 원문을 보여 준다.
///
/// `open_yn` 은 보지 않는다. 적재된 행이 거의 모두 Y 라서(미개방 포함)
/// 지금 열려 있다는 근거가 되지 못한다.
class OpeningHours {
  static const noInfoLabel = '시간 정보 없음';

  /// 화면에 보여 줄 운영시간 문구.
  final String label;

  /// 하루 종일 운영하는지("24시간" 필터).
  final bool isAllDay;

  final bool _notOpenToPublic;
  final int? _start; // 0시부터의 분
  final int? _end; // 자정을 넘기면 _start 보다 작다

  const OpeningHours._(
    this.label, {
    this.isAllDay = false,
    bool notOpenToPublic = false,
    int? start,
    int? end,
  }) : _notOpenToPublic = notOpenToPublic,
       _start = start,
       _end = end;

  factory OpeningHours.of(ToiletModel toilet) =>
      OpeningHours.parse(toilet.openTime, toilet.closeTime);

  factory OpeningHours.parse(String? openTime, String? closeTime) {
    final open = _clean(openTime);
    final close = _clean(closeTime);

    // open_time 이 구분값이면 시간은 close_time 에 통째로 들어 있고,
    // 아니면 시작·종료가 두 칸에 나뉘어 있다.
    final hasCategory = open.isEmpty || _categories.contains(open);
    final category = hasCategory ? open : '';
    final detail = hasCategory
        ? close
        : close.isEmpty
        ? open
        : '$open~$close';

    if (category == '미개방' || _notOpenWords.contains(detail)) {
      final extra = _hasInfo(detail) && !_notOpenWords.contains(detail);
      return OpeningHours._(
        extra ? '미개방 ($detail)' : '미개방',
        notOpenToPublic: true,
      );
    }

    final parsed = _parseDetail(detail);
    if (category == '상시') {
      if (!_hasInfo(detail) ||
          detail == '연중무휴' ||
          (parsed?.isAllDay ?? false)) {
        return _allDay;
      }
      return OpeningHours._('상시 / $detail'); // 서로 어긋나는 값
    }
    if (category == '불규칙') {
      return OpeningHours._(_hasInfo(detail) ? '불규칙 / $detail' : '불규칙');
    }
    if (parsed != null) return parsed;
    if (detail == '연중무휴') {
      return const OpeningHours._('연중무휴 ($noInfoLabel)');
    }
    return OpeningHours._(_hasInfo(detail) ? detail : noInfoLabel);
  }

  OperatingStatus statusAt(DateTime now) {
    if (_notOpenToPublic) return OperatingStatus.closed;
    if (isAllDay) return OperatingStatus.open;
    final start = _start;
    final end = _end;
    if (start == null || end == null) return OperatingStatus.unknown;

    final minute = now.hour * 60 + now.minute;
    final isOpen = end > start
        ? minute >= start && minute < end
        : minute >= start || minute < end;
    return isOpen ? OperatingStatus.open : OperatingStatus.closed;
  }

  /// 상태와 시간을 한 줄로. 보여 줄 시간이 없으면 상태만 쓴다.
  String summaryAt(DateTime now) {
    final status = statusAt(now).label;
    return label == noInfoLabel ? status : '$status · $label';
  }

  // ──────────────── 해석 ────────────────────────────────

  static const _allDay = OpeningHours._('24시간', isAllDay: true);
  static const _day = 24 * 60;

  static const _categories = {'정시', '상시', '미개방', '불규칙'};
  static const _notOpenWords = {'미개방', '폐쇄', '임시폐쇄'};
  static const _allDayWords = {
    '상시',
    '상시개방',
    '상시개방(24시)',
    '24시',
    '24시간',
    '24시간개방',
    '24시간운영',
  };

  static const _time = r'(\d{1,2})(?::(\d{2})(?::\d{2})?|시(?:(\d{1,2})분)?)?';
  static final _range = RegExp('^$_time~$_time\$');
  static final _compactRange = RegExp(r'^(\d{2})(\d{2})~(\d{2})(\d{2})$');
  static final _wrapped = RegExp(r'^(?:정시|(\d{1,2})시간)?\(([^()]*)\)$');

  static String _clean(String? value) =>
      (value ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// 이용자에게 보여 줄 만한 문구인지. '-', ':~:', '24', '정시' 는 뜻이 없다.
  static bool _hasInfo(String detail) =>
      !_categories.contains(detail) &&
      (RegExp('[가-힣]').hasMatch(detail) || RegExp(r'\d\D+\d').hasMatch(detail));

  static OpeningHours? _parseDetail(String detail) {
    var text = detail.replaceAll(' ', '').replaceAll(RegExp('[-∼～〜–—]'), '~');
    if (_allDayWords.contains(text)) return _allDay;

    // '정시(09:00~18:00)', '9시간(09:00~18:00)'
    int? statedHours;
    final wrapped = _wrapped.firstMatch(text);
    if (wrapped != null) {
      statedHours = int.tryParse(wrapped[1] ?? '');
      text = wrapped[2]!;
    }

    final int? start;
    final int? end;
    final compact = _compactRange.firstMatch(text);
    final range = _range.firstMatch(text);
    if (compact != null) {
      start = _minutes(compact[1], compact[2]);
      end = _minutes(compact[3], compact[4]);
    } else if (range != null) {
      start = _minutes(range[1], range[2] ?? range[3]);
      end = _minutes(range[4], range[5] ?? range[6]);
    } else {
      return null;
    }
    if (start == null || end == null || start >= _day) return null;

    if (start == 0 && (end == 0 || end == _day - 1 || end == _day)) {
      return _allDay;
    }

    // '05:00~25:00' 은 다음 날 01:00 까지다.
    final closesAt = end > _day ? end - _day : end;
    final overnight = closesAt < start;
    if (closesAt == start || (end > _day && !overnight)) return null;
    final length = overnight ? closesAt + _day - start : closesAt - start;
    // '09:00~06:00', '19:00~18:00' 은 오기일 수 있어 자정을 넘긴다고 단정하지 않는다.
    if (overnight && closesAt > 3 * 60 && length > 16 * 60) return null;
    if (statedHours != null && statedHours * 60 != length) return null;

    final closeLabel = _format(closesAt);
    return OpeningHours._(
      '${_format(start)} ~ ${overnight && closesAt > 0
          ? '다음 날 $closeLabel'
          : closesAt == 0
          ? '24:00'
          : closeLabel}',
      start: start,
      end: closesAt,
    );
  }

  static int? _minutes(String? hour, String? minute) {
    final h = int.parse(hour!);
    final m = int.parse(minute ?? '0');
    return h > 29 || m > 59 ? null : h * 60 + m;
  }

  static String _format(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';
}
