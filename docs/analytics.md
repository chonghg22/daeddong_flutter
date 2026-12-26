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
| nearby_card | 두 번째 실행부터 현재 위치를 찾은 뒤 뜨는 카드의 결과(위치마다 결과별 1회) | `result` found/empty/error |
| nearby_action | 그 카드의 버튼 | `action` directions/info/widen/clear_filter/close |
| marker_tap | 지도 마커 탭 | 없음 |
| detail_view | 상세 화면 열림 | 없음 |
| directions | 길 안내 앱 선택 | `app` naver/kakao |
| favorite_add / favorite_remove | 공용 화장실 즐겨찾기 추가/삭제 | 없음 |
| my_toilet_add / my_toilet_delete | 내 화장실 추가·삭제 로컬 쓰기 성공 후 각각 1회 | 없음 |

기존 이벤트 요청의 공통 필드: `website`(사이트 id), `hostname`=`app.daeddong`, `url`=`/app`, `name`, `id`(설치마다 만든 무작위 UUID — Umami 세션·재방문 묶음용).
내 화장실 이벤트 두 개는 설치별 `id`도 생략하고 전송은 최대 1회 시도한다. 이름·좌표·검색어·메모(출입문 비밀번호 포함)·내 화장실 식별자는 전달하지 않는다. 수정, 조회, 취소, 실패나 이미 처리한 요청은 기록하지 않는다. 네트워크 실패나 앱 종료에 따라 측정이 빠질 수 있다.

User-Agent는 `Mozilla/5.0 (Linux; Android) DaeddongApp` 고정.

## 보내지 않는 것

위치 좌표, 기기 ID(Android ID 등), 광고 ID, 화장실 ID·이름·주소, 기기 모델·OS 버전, 화면 크기, 언어.
Umami 서버는 요청 IP로 국가만 추정해 저장한다(IP 자체는 저장하지 않음).

## 확인 방법

대시보드 → 대똥여지도 앱 → Events. 재방문은 이벤트 `app_open`의 속성 `return_d1`/`return_d7` 개수.
Umami 세션의 기기 종류는 화면 크기를 안 보내서 `desktop`으로 찍힌다(무시).
