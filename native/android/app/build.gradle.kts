plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

val appVersionName: String = (project.findProperty("versionName") as String?)
    ?.takeIf { it.isNotBlank() } ?: "0.1.8"

android {
    namespace = "com.sethu.sync"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.sethu.sync"
        minSdk = 26
        targetSdk = 35
        versionCode = 2
        versionName = appVersionName
    }

    buildTypes {
        getByName("release") {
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
    implementation("androidx.core:core-ktx:1.13.1")
}
