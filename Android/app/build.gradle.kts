plugins {
    id("com.android.application")
}

val sethuVersionName = (project.findProperty("sethuVersionName") as String?) ?: "1.1.18"
val sethuVersionCode = (project.findProperty("sethuVersionCode") as String?)?.toIntOrNull() ?: 20
val sethuBuildFingerprint = (project.findProperty("sethuBuildFingerprint") as String?) ?: ""

android {
    namespace = "com.maker224.sethu"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.maker224.sethu"
        minSdk = 26
        targetSdk = 35
        versionCode = sethuVersionCode
        versionName = sethuVersionName
        buildConfigField("String", "SETHU_BUILD_FINGERPRINT", "\"$sethuBuildFingerprint\"")
    }

    buildFeatures {
        buildConfig = true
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

    packaging {
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE",
                "META-INF/NOTICE",
                "META-INF/maven/**"
            )
        }
    }
}

dependencies {
    // Minimal SSH/SFTP server for the Sethu Vault SFTP service (sshd-core
    // covers the server/client core, sshd-sftp adds the SFTP subsystem).
    implementation("org.apache.sshd:sshd-core:2.21.0") {
        exclude(group = "org.slf4j", module = "jcl-over-slf4j")
    }
    implementation("org.apache.sshd:sshd-sftp:2.21.0") {
        exclude(group = "org.slf4j", module = "jcl-over-slf4j")
    }
    implementation("org.slf4j:slf4j-nop:1.7.36")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
