# 대똥여지도 (daeddong)

Flutter 기반 공중화장실 위치 지도 앱.

---

## 앱 개요

| 항목 | 내용 |
|------|------|
| 플랫폼 | Android (현재 주력) |
| 언어/프레임워크 | Flutter (Dart) |
| 상태관리 | flutter_riverpod |
| 라우팅 | go_router |
| 지도 | flutter_naver_map |
| 백엔드 | Supabase (PostgreSQL) |
| 광고 | Google AdMob |
| 위치 | geolocator + permission_handler |

---

## Flavor (빌드 구분)

| Flavor | applicationId | 앱 이름 | AdMob App ID |
|--------|--------------|---------|-------------|
| `daeddong` | `kr.co.daeddong` | 대똥여지도 | `ca-app-pub-1242280591895560~...` |

빌드 명령:
```bash
# daeddong flavor
flutter run --flavor daeddong -t lib/main_daeddong.dart
```

---

## 프로젝트 구조

```
lib/
├── main.dart                   # 기본 진입점
├── main_daeddong.dart          # daeddong flavor 진입점
│
├── core/
│   ├── constants/
│   │   └── app_constants.dart  # Supabase URL/Key, 네이버맵 ClientID, AdMob ID
│   ├── router/
│   │   └── app_router.dart     # GoRouter 라우트 정의
│   ├── theme/
│   │   └── app_theme.dart
│   └── widgets/
│       └── admob_banner_widget.dart
│
├── features/
│   ├── map/                    # 지도 화면 (메인)
│   ├── detail/                 # 화장실/기저귀갈이대 상세
│   ├── favorites/              # 즐겨찾기
│   └── report/                 # 정보 제보
│
├── data/
│   ├── models/toilet_model.dart
│   ├── datasources/toilet_remote_datasource.dart
│   └── repositories/toilet_repository.dart
│
└── providers/
```

### 화면 라우트

| 경로 | 화면 |
|------|------|
| `/map` | 지도 (초기 화면) |
| `/favorites` | 즐겨찾기 |
| `/detail/:seq` | 상세 조회 |
| `/report/:seq?name=` | 정보 제보 |

하단 네비게이션 바: 지도 / 즐겨찾기

---

## Android 설정

**빌드 환경 (2026-11 기준)**
- Flutter 3.50 이상(stable), JDK 17 이상
- Gradle 9.5.0, AGP 9.3.1, Kotlin 2.4.20 (Flutter 3.50 은 Gradle 9.3.1 미만이면 빌드 거부)
- compileSdk/targetSdk 36, minSdk 24 (Flutter 기본값), NDK r28 (16KB 페이지 정렬)

**android/app/build.gradle.kts**
- namespace: `kr.co.daeddong`
- compileSdk: flutter 기본값
- Java/Kotlin: VERSION_17
- Firebase Crashlytics(+NDK): `google-services.json` 이 있을 때만 활성. 설정은 [docs/firebase-crashlytics.md](docs/firebase-crashlytics.md)
- 서명: `android/key.properties` (gitignore 대상)
- flavor dimension: `app`

**android/app/src/main/AndroidManifest.xml**
- 권한: `INTERNET`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`
- 네이버맵 Client ID: `REDACTED_NAVER_CLIENT_ID` (meta-data)
- AdMob Application ID: meta-data로 주입 (현재 테스트 ID)
- 딥링크 queries: `nmap://` (네이버맵), `kakaomap://` (카카오맵)

---

## 외부 서비스 연동

### Supabase
- URL: `https://REDACTED_SUPABASE_HOST`
- Anon Key: `.env`에서 로드
- 테이블: 화장실 위치 데이터
- 동기화 자산: `supabase/`, `docs/supabase-sync-runbook.md`

### 네이버 지도 API
- Client ID: `REDACTED_NAVER_CLIENT_ID`
- AndroidManifest와 AppConstants 두 곳에 설정

### Google AdMob
- 릴리즈/디버그 자동 전환 (`dart.vm.product` 환경변수 활용)
- 디버그: 공식 테스트 광고 단위 ID 사용
- 릴리즈: 실제 광고 단위 ID 사용

### Google Play 앱 등록
- daeddong: `kr.co.daeddong`
- 서명 키: `android/key.properties` + keystore 파일 (별도 관리)

---

## 주요 외부 패키지

| 패키지 | 용도 |
|--------|------|
| `flutter_riverpod` | 상태관리 |
| `go_router` | 선언적 라우팅 |
| `flutter_naver_map` | 네이버 지도 |
| `geolocator` | GPS 위치 |
| `permission_handler` | 위치 권한 |
| `supabase_flutter` | 백엔드 API |
| `shared_preferences` | 로컬 저장 (즐겨찾기 등) |
| `google_mobile_ads` | AdMob 배너 |
| `url_launcher` | 외부 앱 연결 (지도 앱 등) |
| `in_app_review` | Google Play In-App Review |
| `flutter_launcher_icons` | 앱 아이콘 생성 (flavor별) |

---

## Google Play In-App Review

리뷰 요청은 앱 실행 직후나 별도 버튼에서 직접 호출하지 않는다. 상세/지도 화면에서 길 안내가 외부 지도 앱 또는 웹 지도로 성공적으로 열린 직후, 또는 즐겨찾기를 새로 추가한 직후에만 `ReviewPromptService`가 게이팅 조건을 확인한다.

게이팅/쿨다운 정책은 `lib/core/services/review_prompt_service.dart`의 `ReviewPromptConfig`에서 조정한다.

- 설치 후 3일 이상
- 앱 실행 누적 3회 이상
- 길 안내 또는 즐겨찾기 추가 1회 이상
- 요청 시도 후 90일 쿨다운
- 평생 최대 3회 시도

Google Play가 자체 쿼터로 표시 빈도를 제한하므로 조건을 만족해도 다이얼로그가 항상 표시되지는 않는다. 디버그 빌드에서는 실제 다이얼로그가 안 뜰 수 있으므로 게이팅 로직은 단위 테스트로 검증하고, 실제 표시 동작은 Internal App Sharing 또는 내부 테스트 트랙에서 확인한다. 명시적인 "평점 남기기" 버튼이 필요하면 In-App Review가 아니라 `market://details?id=kr.co.daeddong` 스토어 딥링크로 별도 구현한다.
