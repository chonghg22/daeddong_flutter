import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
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

val productionEnvFile = rootProject.file("../.env.example")
val verifyReleaseUmami by tasks.registering {
    description = "Checks the production Umami configuration before building the release."
    inputs.files(productionEnvFile, envFile)

    doLast {
        val expected = Properties().apply {
            productionEnvFile.reader(Charsets.UTF_8).use { load(it) }
        }
        check(
            expected.getProperty("UMAMI_HOST") == "https://analytics.near-book.com" &&
            !expected.getProperty("UMAMI_WEBSITE_ID").isNullOrBlank()
        ) {
            "Production Umami settings are missing or invalid in .env.example."
        }

        val releaseLines = if (envFile.isFile) envFile.readLines() else emptyList()
        for (key in listOf("UMAMI_HOST", "UMAMI_WEBSITE_ID")) {
            val assignment = Regex("""\s*(?:export\s+)?$key\s*=(.*)""")
            val values = releaseLines.mapNotNull { assignment.matchEntire(it)?.groupValues?.get(1)?.trim() }
            check(values == listOf(expected.getProperty(key))) {
                "Set $key in the root .env to the production value from .env.example."
            }
        }
    }
}

tasks.matching { it.name == "compileFlutterBuildDaeddongRelease" }.configureEach {
    dependsOn(verifyReleaseUmami)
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
            isMinifyEnabled = true
            isShrinkResources = true
            optimization.keepRules {
                // The rules in naver-map-sdk.keep replace the rules for this SDK version.
                ignoreFrom("com.naver.maps:map-sdk:3.23.0")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
