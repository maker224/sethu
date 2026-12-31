# Sethu release R8 rules.
# Local-first protocol serialization uses JSONObject/JSONArray and reflection-free
# registries, but keeping the app + protocol model classes intact protects
# sethu.* packet constants, serializers, widgets, services and native bridges.
-keep class com.maker224.sethu.** { *; }
-keep interface com.maker224.sethu.** { *; }
-keepattributes Signature,InnerClasses,EnclosingMethod,*Annotation*,SourceFile,LineNumberTable

# org.json is provided by the Android platform; keep model/serialization helpers.
-keep class org.json.** { *; }
-dontwarn org.json.**

# ML Kit Document Scanner + on-device text recognition (OCR).
-keep class com.google.mlkit.vision.documentscanner.** { *; }
-keep class com.google.mlkit.vision.text.** { *; }
-keep class com.google.mlkit.vision.common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_document_scanner** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**

# BiometricPrompt / AndroidX biometric compatibility.
-keep class android.hardware.biometrics.** { *; }
-keep class androidx.biometric.** { *; }

# SSH/SFTP vault service libraries.
-dontwarn org.apache.sshd.**
-dontwarn org.slf4j.**
