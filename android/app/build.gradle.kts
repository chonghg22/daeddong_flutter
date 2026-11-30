import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    // 클래스패스에만 올리고, 적용은 아래에서 조건부로 한다.
    id("com.google.gms.google-services") apply false
    id("com.google.firebase.crashlytics") apply false
}

// ── Firebase (Crashlytics) ─────────────────────────────────────────
// google-services.json 은 저장소에 없다(오너 제공, .gitignore 대상).
// 파일이 있을 때만 google-services / crashlytics 플러그인을 적용해서
// 파일이 없어도 빌드는 그대로 통과한다(앱은 Firebase 없이 동작).
// 위치: android/app/src/daeddong/google-services.json (docs/firebase-crashlytics.md)
val hasGoogleServicesJson = listOf(
    "google-services.json",
    "src/daeddong/google-services.json",
).any { file(it).exists() }

if (hasGoogleServicesJson) {
    apply(plugin = "com.google.gms.google-services")
    apply(plugin = "com.google.firebase.crashlytics")
} else {
    logger.warn(
        "[daeddong] google-services.json 없음 → Firebase Crashlytics 비활성 빌드. " +
            "docs/firebase-crashlytics.md 참고",
    )
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val envProperties = Properties()
val envFile = rootProject.file("../.env")
if (envFile.exists()) {
    envProperties.load(FileInputStream(envFile))
}

android {
    namespace = "kr.co.daeddong"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "kr.co.daeddong"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["NAVER_MAP_CLIENT_ID"] =
            envProperties.getProperty("NAVER_MAP_CLIENT_ID", "")
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    flavorDimensions += "app"

    productFlavors {
        create("daeddong") {
            dimension = "app"
            applicationId = "kr.co.daeddong"
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
            if (hasGoogleServicesJson) {
                // 네이티브(.so) 크래시 스택을 읽을 수 있게 심볼 업로드.
                // `./gradlew uploadCrashlyticsSymbolFileDaeddongRelease` 로 올린다.
                (this as ExtensionAware).extensions.findByName("firebaseCrashlytics")?.let {
                    (it as com.google.firebase.crashlytics.buildtools.gradle.CrashlyticsExtension)
                        .nativeSymbolUploadEnabled = true
                }
            }
        }
    }
}

dependencies {
    // NDK 크래시 리포팅(네이버 지도 libnavermap, WebView 등 네이티브 크래시 수집).
    // firebase_crashlytics 플러그인은 Java/Dart 만 포함하므로 직접 추가한다.
    implementation(platform("com.google.firebase:firebase-bom:35.2.0"))
    implementation("com.google.firebase:firebase-crashlytics-ndk")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
