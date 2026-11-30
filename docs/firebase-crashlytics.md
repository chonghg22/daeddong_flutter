# Firebase Crashlytics 설정

앱은 Firebase Crashlytics(+NDK)로 Dart 오류, Java 크래시, 네이티브(.so) 크래시를 수집한다.
`google-services.json` 은 저장소에 없다(`.gitignore` 대상). 파일이 없으면 **Crashlytics만 꺼지고 빌드·실행은 그대로 된다**.

## google-services.json 넣기 (오너)

1. [Firebase 콘솔](https://console.firebase.google.com/)에서 프로젝트를 만들거나 고른다.
2. Android 앱 추가 → 패키지 이름 `kr.co.daeddong`.
3. 내려받은 `google-services.json` 을 다음 위치에 둔다.

   ```
   android/app/src/daeddong/google-services.json
   ```

   (flavor 폴더. `android/app/google-services.json` 에 둬도 인식한다.)
4. Firebase 콘솔 → Crashlytics 메뉴에서 "사용 설정"을 누른다.
5. 빌드: `flutter build appbundle --release --flavor daeddong -t lib/main_daeddong.dart`
   - 파일이 있으면 Gradle이 `com.google.gms.google-services`, `com.google.firebase.crashlytics` 플러그인을 자동 적용한다.
   - 파일이 없으면 Gradle 로그에 `[daeddong] google-services.json 없음 → Firebase Crashlytics 비활성 빌드` 경고가 뜬다.

## 네이티브 심볼 업로드 (선택)

릴리스 빌드 뒤 NDK 심볼을 올리면 네이티브 스택이 함수 이름으로 보인다.

```bash
cd android
./gradlew uploadCrashlyticsSymbolFileDaeddongRelease
```

## 동작 확인

- 릴리스(또는 profile) 빌드에서만 수집한다. 디버그 빌드는 `setCrashlyticsCollectionEnabled(false)`.
- 첫 실행 뒤 앱을 다시 열어야 리포트가 전송된다.
- 앱 코드: `lib/core/services/crash_reporting.dart`
  - `FlutterError.onError` → `recordFlutterFatalError`
  - `PlatformDispatcher.instance.onError` → `recordError(fatal: true)`
  - 초기화 단계 실패(Supabase/네이버 지도/AdMob)는 non-fatal 로 기록

## 개인정보처리방침

크래시 수집(기기 모델, OS 버전, 크래시 스택, 설치 ID)을 개인정보처리방침에 추가해야 한다. 출시 전에 오너가 확인한다.
