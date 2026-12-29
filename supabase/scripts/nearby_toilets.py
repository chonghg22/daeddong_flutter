#!/usr/bin/env python3
"""public.get_nearby_toilets 를 바꾸거나 되돌린다. 확인 문구가 없으면 해 보고 취소한다.

  python nearby_toilets.py check    --url-file <접속 주소 파일>
  python nearby_toilets.py apply    --url-file <접속 주소 파일> [--confirm APPLY-NEARBY-TOILETS]
  python nearby_toilets.py rollback --url-file <접속 주소 파일> [--confirm ROLLBACK-NEARBY-TOILETS]

psycopg 3 이 필요하다. 절차는 docs/nearby-toilets-query.md 에 있다.
"""
import argparse
import pathlib
import sys
import time

import psycopg

SUPABASE = pathlib.Path(__file__).resolve().parent.parent
NAME = '20261229_nearby_toilets_box_filter.sql'
OLD = '2a06cfe30269c132c4bcb01fdf918cfc'
NEW = '5779eb9361a1e927c48cb3b5853aaf25'
STEPS = {
    'apply': (SUPABASE / 'migrations' / NAME, OLD, NEW, 'APPLY-NEARBY-TOILETS'),
    'rollback': (SUPABASE / 'rollbacks' / NAME, NEW, OLD, 'ROLLBACK-NEARBY-TOILETS'),
}
SPOTS = [
    ('강남 2km', 37.4979, 127.0276, 2000),
    ('제주 2km', 33.4996, 126.5312, 2000),
    ('춘천 2km', 37.8813, 127.7298, 2000),
    ('서울시청 1km', 37.5665, 126.978, 1000),
]
INFO = """select md5(prosrc) as md5, pg_get_userbyid(proowner) as owner, proacl::text as acl,
  prosecdef, provolatile::text, proparallel::text, proisstrict, proleakproof, procost, prorows,
  proconfig::text, pg_get_function_arguments(oid) as args, pg_get_function_result(oid) as result
  from pg_proc where oid = to_regprocedure(
    'public.get_nearby_toilets(double precision, double precision, double precision)')"""
CALL = """select seq, earth_distance(
    ll_to_earth(latitude::float8, longitude::float8), ll_to_earth(%(lat)s, %(lng)s)) as d
  from public.get_nearby_toilets(%(lat)s, %(lng)s, %(d)s)"""


class Stop(Exception):
    pass


def info(c):
    cur = c.execute(INFO)
    row = cur.fetchone()
    if row is None:
        raise Stop('public.get_nearby_toilets 가 없습니다')
    return dict(zip([x.name for x in cur.description], row))


def sample(c):
    """앱과 같은 anon 권한과 3초 제한으로, 1초 간격으로 한 곳씩 부른다. 트랜잭션 안에서만 쓴다."""
    c.execute("set local role anon")
    c.execute("set local statement_timeout = '3s'")
    found = {}
    for name, lat, lng, d in SPOTS:
        t = time.monotonic()
        found[name] = c.execute(CALL, dict(lat=lat, lng=lng, d=d)).fetchall()
        print(f'  {name}: {len(found[name])}곳, 왕복 {(time.monotonic() - t) * 1000:.0f}ms')
        time.sleep(1)
    c.execute('reset role')
    c.execute("set local statement_timeout = '5s'")
    return found


def same(a, b):
    """거리 목록이 같고, 100번째와 거리가 같은 곳을 뺀 나머지가 같은지 본다."""
    if [round(d, 3) for _, d in a] != [round(d, 3) for _, d in b]:
        return False
    last = a[-1][1] - 0.001 if len(a) == 100 else float('inf')
    return {s for s, d in a if d < last} == {s for s, d in b if d < last}


def change(c, step, confirm):
    path, want, target, phrase = STEPS[step]
    if confirm not in (None, phrase):
        raise Stop('확인 문구가 다릅니다')
    lines = path.read_text().splitlines()
    if lines.count('begin;') != 1 or lines.count('commit;') != 1 or lines[-1] != 'commit;':
        raise Stop('SQL 파일의 begin/commit 모양이 다릅니다')
    sql = '\n'.join(x for x in lines if x not in ('begin;', 'commit;'))

    before = info(c)
    if before['md5'] != want:
        raise Stop(f"지금 정의가 예상과 다릅니다: {before['md5']} (예상 {want})")
    old = None
    if step == 'apply':
        print('바꾸기 전:')
        with c.transaction():
            old = sample(c)

    with c.transaction() as tx:
        c.execute(sql)
        after = info(c)
        if after != {**before, 'md5': target}:
            raise Stop(f'본문 말고도 달라졌습니다: {before} -> {after}')
        print('권한과 속성은 그대로이고 본문만 바뀌었습니다')
        if step == 'apply':
            print('바꾼 뒤:')
            new = sample(c)
            wrong = [k for k in old if not same(old[k], new[k])]
            if wrong:
                raise Stop(f'결과가 달라졌습니다: {wrong}')
            print('네 곳의 결과가 같습니다')
        if confirm is None:
            raise psycopg.Rollback(tx)
    now = info(c)['md5']
    if now != (want if confirm is None else target):
        raise Stop(f'끝난 뒤 정의가 예상과 다릅니다: {now}')
    print(f'취소했습니다(저장 없음). 저장하려면 --confirm {phrase}' if confirm is None else f'저장했습니다: {now}')


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('step', choices=['check', *STEPS])
    p.add_argument('--url-file', required=True, type=pathlib.Path)
    p.add_argument('--confirm')
    a = p.parse_args()
    try:
        c = psycopg.connect(a.url_file.read_text().strip(), autocommit=True, prepare_threshold=None, connect_timeout=10)
    except (psycopg.Error, OSError) as e:
        sys.exit(f'멈춤: 접속하지 못했습니다({type(e).__name__})')  # 주소가 섞일 수 있어 내용은 적지 않는다
    try:
        with c:
            c.execute("set statement_timeout = '5s'")
            c.execute("set lock_timeout = '2s'")
            c.execute('set search_path = public, extensions')
            if a.step == 'check':
                c.execute('set default_transaction_read_only = on')
                i = info(c)
                print({OLD: '옛 함수', NEW: '새 함수'}.get(i['md5'], '모르는 정의'), i)
                with c.transaction():
                    sample(c)
            else:
                change(c, a.step, a.confirm)
    except Stop as e:
        sys.exit(f'멈춤: {e}')
    except psycopg.Error as e:
        sys.exit(f'멈춤: {type(e).__name__} {e.sqlstate or ""} {e.diag.message_primary or ""}. '
                 'check 로 지금 정의를 확인하세요')


if __name__ == '__main__':
    main()
