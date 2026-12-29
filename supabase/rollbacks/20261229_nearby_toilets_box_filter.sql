-- 20261229_nearby_toilets_box_filter.sql 을 되돌린다(2026-12-29 이전 운영 정의).
-- 적용과 되돌리기: docs/nearby-toilets-query.md

begin;

set local lock_timeout = '2s';
set local statement_timeout = '5s';

-- 지금 정의가 예상과 다르면 멈춘다.
do $guard$
declare
  found_md5 text;
begin
  select md5(prosrc) into found_md5 from pg_proc
  where oid = to_regprocedure('public.get_nearby_toilets(double precision, double precision, double precision)');
  if found_md5 is distinct from '5779eb9361a1e927c48cb3b5853aaf25' then
    raise exception 'get_nearby_toilets 정의가 예상과 다릅니다: %', coalesce(found_md5, '없음');
  end if;
end
$guard$;

CREATE OR REPLACE FUNCTION public.get_nearby_toilets(lat double precision, lng double precision, distance_meters double precision)
 RETURNS SETOF toilet
 LANGUAGE sql
AS $function$
  SELECT * FROM public.toilet
  WHERE open_yn = 'Y'
    AND latitude != ''
    AND longitude != ''
    AND earth_distance(
      ll_to_earth(CAST(latitude AS float), CAST(longitude AS float)),
      ll_to_earth(lat, lng)
    ) <= distance_meters
  ORDER BY earth_distance(
    ll_to_earth(CAST(latitude AS float), CAST(longitude AS float)),
    ll_to_earth(lat, lng)
  )
  LIMIT 100;
$function$;

-- 바꾼 뒤의 정의를 확인한다.
do $guard$
begin
  if (select md5(prosrc) from pg_proc
      where oid = to_regprocedure('public.get_nearby_toilets(double precision, double precision, double precision)'))
     is distinct from '2a06cfe30269c132c4bcb01fdf918cfc' then
    raise exception 'get_nearby_toilets 가 예상대로 바뀌지 않았습니다';
  end if;
end
$guard$;

commit;
