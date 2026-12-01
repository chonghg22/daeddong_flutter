# 사용 이벤트 측정 (Umami)

- 서버: 셀프호스팅 Umami `https://analytics.near-book.com` (jack-server `/opt/stacks/umami`, nearbook·Stamper와 공용)
- 사이트: "대똥여지도 앱" (domain `kr.co.daeddong`), website id `16569683-f051-40d3-845b-ebbbf2865569`
- 설정: 빌드에 쓰는 루트 `.env`의 `UMAMI_HOST`, `UMAMI_WEBSITE_ID`. 둘 중 하나라도 비면 전송하지 않는다.
- 코드: `lib/core/analytics/umami_client.dart`(전송), `lib/core/analytics/analytics.dart`(이벤트·재방문 계산)
- 전송: `POST /api/send` (type `event`). 실패는 무시, 메모리 큐 최대 20개·이벤트당 3회 시도, UI 비차단.

## 보내는 것

| 이벤트 | 언제 | data |
| --- | --- | --- |
| app_first_open | 설치 후 첫 실행(분석 도입 전부터 쓰던 사용자는 제외) | 없음 |
| app_open | 콜드 스타트, 또는 백그라운드 30분 이상 후 복귀 | `start` cold/resume, `day` d0·d1·d2_6·d7·d8_13·d14_29·d30+, `first_of_day`, `return_d1`/`return_d7`(그날 첫 실행일 때만 true) |
| location_permission | 지도 화면 진입 시 권한 확인 결과 | `result` granted/denied/permanently_denied, `step` already/requested/guide_cancelled |
| map_first_load | 실행 후 첫 화장실 목록 결과(1회) | `result` success/fail, `time` <1s·1-2s·2-3s·3-5s·5-10s·10s+ (앱 시작부터), `count` 0·1-9·10-49·50-99·100+ 또는 `error` network/other |
| marker_tap | 지도 마커 탭 | 없음 |
| detail_view | 상세 화면 열림 | 없음 |
| directions | 길 안내 앱 선택 | `app` naver/kakao |
| favorite_add / favorite_remove | 즐겨찾기 추가/삭제 | 없음 |

모든 요청의 공통 필드: `website`(사이트 id), `hostname`=`app.daeddong`, `url`=`/app`, `name`, `id`(설치마다 만든 무작위 UUID — Umami 세션·재방문 묶음용).
User-Agent는 `Mozilla/5.0 (Linux; Android) DaeddongApp` 고정.

## 보내지 않는 것

위치 좌표, 기기 ID(Android ID 등), 광고 ID, 화장실 ID·이름·주소, 기기 모델·OS 버전, 화면 크기, 언어.
Umami 서버는 요청 IP로 국가만 추정해 저장한다(IP 자체는 저장하지 않음).

## 확인 방법

대시보드 → 대똥여지도 앱 → Events. 재방문은 이벤트 `app_open`의 속성 `return_d1`/`return_d7` 개수.
Umami 세션의 기기 종류는 화면 크기를 안 보내서 `desktop`으로 찍힌다(무시).
