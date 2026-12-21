plugins {
    id("com.android.application")
}

val sethuVersionName = (project.findProperty("sethuVersionName") as String?) ?: "1.0.0"

android {
    namespace = "com.maker224.sethu"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.maker224.sethu"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = sethuVersionName
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            // Sideload release signed with the standard debug keystore so the
            // downloadable APK installs without requiring a private keystore.
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
