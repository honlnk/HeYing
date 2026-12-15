plugins {
    alias(libs.plugins.android.application)
}

android {
    namespace = "com.honlnk.heying"
    buildToolsVersion = "36.1.0"
    compileSdk {
        version = release(36) {
            minorApiLevel = 1
        }
    }

    defaultConfig {
        applicationId = "com.honlnk.heying"
        minSdk = 24
        targetSdk = 36
        versionCode = 2
        versionName = "0.2.0"
    }

    signingConfigs {
        create("release") {
            // CI / 本地发布构建：通过环境变量注入签名，仓库内不保存任何密钥材料。
            // KEYSTORE_PASSWORD 同时作为 store 与 key 密码（PKCS12 单密码约定）；未注入时回退 debug 签名。
            val keystoreFile = System.getenv("KEYSTORE_FILE")
            if (keystoreFile != null) {
                storeFile = file(keystoreFile)
                storeType = "PKCS12"
                storePassword = System.getenv("KEYSTORE_PASSWORD")
                keyAlias = System.getenv("KEY_ALIAS")
                keyPassword = System.getenv("KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = if (System.getenv("KEYSTORE_FILE") != null) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    buildFeatures {
        buildConfig = false
    }

    sourceSets {
        getByName("main") {
            // 与 macOS 共享同一份键位数据；打包后位于 APK 的 assets/flypy-keymap.json。
            assets.srcDirs("../../shared")
        }
        getByName("test") {
            resources.srcDirs("../../shared")
        }
    }
}

dependencies {
    testImplementation(libs.junit)
    testImplementation(libs.org.json)
}
