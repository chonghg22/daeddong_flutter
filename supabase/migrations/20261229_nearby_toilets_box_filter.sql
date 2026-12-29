-- 가까운 화장실 조회를 가볍게 한다: 네모 범위로 먼저 거른 뒤 거리를 계산한다.
-- 이름, 인자, 반환형, 권한, 100개 제한, 거리순은 그대로다. 거리가 같으면 seq 순서다.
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
  if found_md5 is distinct from '2a06cfe30269c132c4bcb01fdf918cfc' then
    raise exception 'get_nearby_toilets 정의가 예상과 다릅니다: %', coalesce(found_md5, '없음');
  end if;
end
$guard$;

CREATE OR REPLACE FUNCTION public.get_nearby_toilets(lat double precision, lng double precision, distance_meters double precision)
 RETURNS SETOF toilet
 LANGUAGE sql
AS $function$
  -- 1) 원을 모두 포함하는 네모. 만들 수 없으면(극지방, 1,000km 초과, 음수, NULL, 범위 밖 좌표) 전 세계로 둔다.
  WITH half AS MATERIALIZED (
    SELECT
      degrees((distance_meters + 1) / earth()) AS lat_half,
      CASE
        WHEN distance_meters BETWEEN 0 AND 1000000
          AND lng BETWEEN -180 AND 180
          AND abs(lat) + degrees((distance_meters + 1) / earth()) < 89
        THEN degrees(asin(sin((distance_meters + 1) / earth()) / cos(radians(lat))))
      END AS lng_half
  ), box AS MATERIALIZED (
    SELECT
      CASE WHEN lng_half IS NULL THEN -90 ELSE lat - lat_half END AS lat_min,
      CASE WHEN lng_half IS NULL THEN 90 ELSE lat + lat_half END AS lat_max,
      CASE WHEN lng_half IS NULL OR lng - lng_half < -180 OR lng + lng_half > 180
        THEN -180 ELSE lng - lng_half END AS lng_min,
      CASE WHEN lng_half IS NULL OR lng - lng_half < -180 OR lng + lng_half > 180
        THEN 180 ELSE lng + lng_half END AS lng_max
    FROM half
  ), near AS MATERIALIZED (
    -- 2) 네모 밖은 버리고, 남은 곳만 정확한 거리를 계산한다.
    --    MATERIALIZED 를 빼면 거르기 전에 전국의 거리를 계산해 정렬하는 계획이 나와 빨라지지 않는다.
    --    CASE 는 빈 좌표를 숫자로 바꾸지 않게 순서를 고정한다.
    SELECT
      t,
      earth_distance(
        ll_to_earth(CAST(t.latitude AS float), CAST(t.longitude AS float)),
        ll_to_earth(lat, lng)
      ) AS meters
    FROM public.toilet t CROSS JOIN box
    WHERE CASE
      WHEN t.open_yn = 'Y' AND t.latitude != '' AND t.longitude != '' THEN
        (CAST(t.latitude AS float) BETWEEN box.lat_min AND box.lat_max
          AND CAST(t.longitude AS float) BETWEEN box.lng_min AND box.lng_max)
        -- 위도 90도, 경도 180도를 넘는 잘못된 좌표는 네모로 거르지 않고 예전처럼 계산한다.
        OR CAST(t.latitude AS float) NOT BETWEEN -90 AND 90
        OR CAST(t.longitude AS float) NOT BETWEEN -180 AND 180
      ELSE false
    END
  ), picked AS MATERIALIZED (
    SELECT near.t, near.meters FROM near
    WHERE near.meters <= distance_meters
    ORDER BY near.meters, (near.t).seq
    LIMIT 100
  )
  SELECT (picked.t).* FROM picked
  ORDER BY picked.meters, (picked.t).seq;
$function$;

-- 바꾼 뒤의 정의를 확인한다.
do $guard$
begin
  if (select md5(prosrc) from pg_proc
      where oid = to_regprocedure('public.get_nearby_toilets(double precision, double precision, double precision)'))
     is distinct from '5779eb9361a1e927c48cb3b5853aaf25' then
    raise exception 'get_nearby_toilets 가 예상대로 바뀌지 않았습니다';
  end if;
end
$guard$;

commit;
