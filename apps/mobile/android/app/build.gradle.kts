plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "ar.avoir.campo"
    compileSdk = 37  // permission_handler_android exige 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ar.avoir.campo"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Firma fija: sin ella cada build de CI sale con una clave debug distinta y
    // Android rechaza la actualización. El keystore llega del secret ANDROID_KEYSTORE_B64.
    val ks = System.getenv("AVOIR_KEYSTORE")?.let { file(it) }?.takeIf { it.exists() }
    signingConfigs {
        if (ks != null) create("avoir") {
            storeFile = ks
            storePassword = "avoir-campo-piloto"  // la protección es el keystore (secret), no la contraseña
            keyAlias = "avoir"
            keyPassword = "avoir-campo-piloto"
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (ks != null) "avoir" else "debug")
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
