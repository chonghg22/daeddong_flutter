# 사용 이벤트 측정 (Umami)

- 서버: 셀프호스팅 Umami `https://analytics.near-book.com` (jack-server `/opt/stacks/umami`, nearbook·Stamper와 공용)
- 사이트: "대똥여지도 앱" (domain `kr.co.daeddong`), website id `16569683-f051-40d3-845b-ebbbf2865569`
- 설정: 빌드에 쓰는 루트 `.env`의 `UMAMI_HOST`, `UMAMI_WEBSITE_ID`. 둘 중 하나라도 비면 전송하지 않는다.
- Android 릴리스 빌드 전에 `.env.example`의 운영 Umami 설정 두 줄을 루트 `.env`에 복사한다. Gradle은 두 값이 운영 설정과 일치하는지 확인한 뒤 릴리스 APK 또는 AAB를 빌드한다.
- 코드: `lib/core/analytics/umami_client.dart`(전송), `lib/core/analytics/analytics.dart`(이벤트·재방문 계산)
- 전송: `POST /api/send` (type `event`). 실패는 무시, 메모리 큐 최대 20개·기본 이벤트당 최대 3회 시도, UI 비차단.

## 보내는 것

| 이벤트 | 언제 | data |
| --- | --- | --- |
| app_first_open | 설치 후 첫 실행(분석 도입 전부터 쓰던 사용자는 제외) | 없음 |
| app_open | 콜드 스타트, 또는 백그라운드 30분 이상 후 복귀 | `start` cold/resume, `day` d0·d1·d2_6·d7·d8_13·d14_29·d30+, `first_of_day`, `return_d1`/`return_d7`(그날 첫 실행일 때만 true) |
| location_permission | 지도 화면 진입 시 권한 확인 결과 | `result` granted/denied/permanently_denied, `step` already/requested/guide_cancelled |
| first_run_choice | 새 설치의 첫 지도 안내에서 처음 선택할 때 1회 | `choice` use_location/browse_map |
| first_run_result | 첫 실행에 탐색 방식별로 처음 노출된 조회 결과 또는 GPS 확인 실패 | `source` gps/map, `result` found/empty/error/location_unavailable, `elapsed` 첫 선택 이후 시간 구간(선택 없이 위치가 이미 허용된 경우 앱 시작 기준) |
| map_first_load | 실행 후 첫 화장실 목록 결과(1회) | `result` success/fail, `time` <1s·1-2s·2-3s·3-5s·5-10s·10s+ (앱 시작부터), `count` 0·1-9·10-49·50-99·100+ 또는 `error` network/other |
| marker_tap | 지도 마커 탭 | 없음 |
| detail_view | 상세 화면 열림 | 없음 |
| directions | 길 안내 앱 선택 | `app` naver/kakao |
| favorite_add / favorite_remove | 공용 화장실 즐겨찾기 추가/삭제 | 없음 |
| my_toilet_add / my_toilet_delete | 내 화장실 추가·삭제 로컬 쓰기 성공 후 각각 1회 | 없음 |

모든 이벤트의 data에는 표의 값과 함께 앱 버전이 들어간다(1.0.0+13부터. v12까지의 이벤트에는 없다).

| 키 | 값 | 예 |
| --- | --- | --- |
| `app_version` | 버전 이름 | `1.0.0` |
| `app_build` | Android 버전 코드. Umami가 숫자를 `13.0000`으로 저장해서 문자열로 보낸다 | `13` |

값은 Flutter가 빌드할 때 `pubspec.yaml`(또는 `--build-name`/`--build-number`)에서 넣어 주는 `appBuildName`·`appBuildNumber`다. 별도 패키지나 네이티브 호출이 없다. 값이 없으면 그 키만 빼고 이벤트는 그대로 보낸다.

기존 이벤트 요청의 공통 필드: `website`(사이트 id), `hostname`=`app.daeddong`, `url`=`/app`, `name`, `id`(설치마다 만든 무작위 UUID — Umami 세션·재방문 묶음용).
내 화장실 이벤트 두 개는 앱 버전만 data로 보내고 설치별 `id`도 생략하며 전송은 최대 1회 시도한다. 이름·좌표·검색어·메모(출입문 비밀번호 포함)·내 화장실 식별자는 전달하지 않는다. 수정, 조회, 취소, 실패나 이미 처리한 요청은 기록하지 않는다. 네트워크 실패나 앱 종료에 따라 측정이 빠질 수 있다.

User-Agent는 `Mozilla/5.0 (Linux; Android) DaeddongApp` 고정.

## 보내지 않는 것

위치 좌표, 기기 ID(Android ID 등), 광고 ID, 화장실 ID·이름·주소, 기기 모델·OS 버전, 화면 크기, 언어.
Umami 서버는 요청 IP로 국가만 추정해 저장한다(IP 자체는 저장하지 않음).

## 확인 방법

대시보드 → 대똥여지도 앱 → Events. 재방문은 이벤트 `app_open`의 속성 `return_d1`/`return_d7` 개수.
Umami 세션의 기기 종류는 화면 크기를 안 보내서 `desktop`으로 찍힌다(무시).

### 버전별 조회 (SQL, 읽기만)

Umami는 data를 `event_data`에 키마다 한 행으로 저장한다. 이벤트(`website_event`)와 `website_event_id = event_id`로 잇는다. 문자열 값은 `string_value`에 있다. v12까지의 이벤트에는 버전 행이 없으므로 `LEFT JOIN`으로 남긴다.

```sql
-- 최근 14일, 버전 코드·이벤트별 건수와 세션 수
SELECT coalesce(b.string_value, '(v12 이하)') AS app_build,
       e.event_name,
       count(*) AS events,
       count(DISTINCT e.session_id) AS sessions
FROM website_event e
LEFT JOIN event_data b
  ON b.website_event_id = e.event_id
 AND b.website_id = e.website_id
 AND b.data_key = 'app_build'
WHERE e.website_id = '16569683-f051-40d3-845b-ebbbf2865569'
  AND e.created_at >= now() - interval '14 days'
  AND e.event_name IS NOT NULL
GROUP BY 1, 2
ORDER BY 1, 2;

-- 버전별 첫 지도 조회 성공·실패
SELECT coalesce(b.string_value, '(v12 이하)') AS app_build,
       r.string_value AS result,
       count(*) AS events
FROM website_event e
JOIN event_data r
  ON r.website_event_id = e.event_id
 AND r.website_id = e.website_id
 AND r.data_key = 'result'
LEFT JOIN event_data b
  ON b.website_event_id = e.event_id
 AND b.website_id = e.website_id
 AND b.data_key = 'app_build'
WHERE e.website_id = '16569683-f051-40d3-845b-ebbbf2865569'
  AND e.event_name = 'map_first_load'
  AND e.created_at >= now() - interval '14 days'
GROUP BY 1, 2
ORDER BY 1, 2;
```

`my_toilet_add`·`my_toilet_delete`는 설치별 `id`가 없어 세션 수가 사용자 수와 맞지 않는다. 건수만 본다.
