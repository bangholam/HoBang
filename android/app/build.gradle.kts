plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

val ciVersionCode = System.getenv("HOBANG_VERSION_CODE")?.toIntOrNull() ?: 1626
val ciVersionName = System.getenv("HOBANG_VERSION_NAME") ?: "1.6.26"

android {
    namespace = "com.hobang.cardash"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.hobang.cardash"
        // Hỗ trợ cả các máy Android cũ & màn hình Android ô tô cấu hình yếu (Android 7.0+)
        minSdk = 24
        targetSdk = 34
        versionCode = ciVersionCode
        versionName = ciVersionName
    }

    buildFeatures {
        buildConfig = true
    }

    signingConfigs {
        create("release") {
            val ks = file("hobang-release.jks")
            if (ks.exists()) {
                storeFile = ks
                storePassword = System.getenv("HOBANG_KEYSTORE_PASS") ?: "hobang2026"
                keyAlias = System.getenv("HOBANG_KEY_ALIAS") ?: "hobang"
                keyPassword = System.getenv("HOBANG_KEY_PASS") ?: "hobang2026"
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // Dùng chung 1 chữ ký cố định để cài đè cập nhật liên tục không bị lỗi xung đột chữ ký
            signingConfig = if (file("hobang-release.jks").exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
        debug {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    // Tối giản thư viện tuyệt đối -> APK siêu nhẹ, tốn RAM tối thiểu
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("androidx.recyclerview:recyclerview:1.3.2")

    // Mô-đun Android Auto chính thức (CarAppService + SurfaceCallback + Projected)
    implementation("androidx.car.app:app:1.4.0")
    implementation("androidx.car.app:app-projected:1.4.0")
}
