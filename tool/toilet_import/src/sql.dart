import 'records.dart';

const _table = 'daeddong."TOILET"';

const _columns = [
  'external_source', 'external_id', 'name', 'latitude', 'longitude',
  'address', 'si', 'gungu', 'open_time', 'close_time', 'toilet_type',
  'count_man', 'count_women', 'baby_yn', 'unusual_yn', 'cctv_yn', 'alarm_yn',
  'open_yn', 'last_synced_at', 'is_active', //
];

String _q(Object? value) =>
    value == null ? 'null' : "'${'$value'.replaceAll("'", "''")}'";

/// 모르면 null 을 적는다. 칸을 빼면 표의 기본값 'N' 이 들어간다.
String _yn(bool? value) => switch (value) {
  true => "'Y'",
  false => "'N'",
  null => 'null',
};

String _values(ImportRow r) => [
  _q(r.source), _q(r.id), _q(r.name), _q(r.lat), _q(r.lng), //
  _q(r.address), _q(r.si), _q(r.gungu), _q(r.hours.open), _q(r.hours.close),
  _q(r.toiletType), r.countMan ?? 'null', r.countWomen ?? 'null',
  _yn(r.baby), _yn(r.disabled), _yn(r.cctv), _yn(r.alarm),
  // 비우면 지도 조회에서 빠진다. 지금 열려 있다는 뜻은 아니다.
  "'Y'", 'now()', 'true',
].join(', ');

String _sourceList(Iterable<ImportRow> rows) =>
    ({for (final r in rows) r.source}.toList()..sort()).map(_q).join(', ');

/// 새 행만 넣는 SQL. 끝이 rollback 이라 그대로 돌리면 아무것도 남지 않는다.
String buildLoadSql(List<ImportRow> rows) {
  final sources = _sourceList(rows);
  final out = StringBuffer('''
-- 공개 파일의 화장실 ${rows.length}행 추가. 기존 행은 고치지 않는다.
-- 그대로 실행하면 마지막 rollback 때문에 아무것도 저장되지 않는다(점검용).
-- 실제로 넣을 때만, 승인을 받은 뒤 마지막 줄을 commit 으로 바꾼다.
begin;
set local statement_timeout = '60s';

do \$\$
begin
  if exists (select 1 from $_table where external_source in ($sources)) then
    raise exception '이미 넣은 자료가 있습니다. 먼저 되돌리기 SQL 을 확인하세요.';
  end if;
end
\$\$;

''');
  for (var i = 0; i < rows.length; i += 500) {
    out.write('insert into $_table\n  (${_columns.join(', ')})\nvalues\n');
    out.write(
      rows.skip(i).take(500).map((r) => '  (${_values(r)})').join(',\n'),
    );
    out.write(';\n\n');
  }
  out.write('''
do \$\$
declare
  added integer;
begin
  select count(*) into added from $_table where external_source in ($sources);
  if added <> ${rows.length} then
    raise exception '추가된 행이 %개입니다. ${rows.length}개여야 합니다.', added;
  end if;
end
\$\$;

select external_source, gungu, count(*) from $_table
where external_source in ($sources) group by 1, 2 order by 1, 2;

-- 되돌릴 때 대조할 수 있게 이 목록을 저장해 둔다.
select seq, external_source, external_id from $_table
where external_source in ($sources) order by seq;

rollback;
''');
  return out.toString();
}

/// [buildLoadSql] 로 넣은 행만 지우는 SQL. 이것도 끝이 rollback 이다.
String buildRollbackSql(List<ImportRow> rows) {
  final sources = _sourceList(rows);
  return '''
-- 이 도구로 넣은 행만 지운다. 다른 external_source 의 행은 건드리지 않는다.
-- 그대로 실행하면 저장되지 않는다. 실제로 지울 때만 마지막 줄을 commit 으로 바꾼다.
begin;
set local statement_timeout = '60s';

select external_source, count(*) from $_table
where external_source in ($sources) group by 1;

delete from $_table where external_source in ($sources);

do \$\$
begin
  if exists (select 1 from $_table where external_source in ($sources)) then
    raise exception '지우지 못한 행이 있습니다.';
  end if;
end
\$\$;

rollback;
''';
}
