// Small Party World — Android 앱 안 Google 로그인 플러그인 (Credential Manager)
// 빌드: gradle -p tools/android_signin assembleRelease  →  build/outputs/aar/android_signin-release.aar
//       → addons/SpwSignIn/bin/SpwSignIn-release.aar 로 복사 (README "Android 로그인")
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "android_signin"
