import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Chave própria de assinatura (para a Play Store). Fica FORA do projeto, para nunca ir para o git:
//   C:\dev\iptv-chave-android\key.properties  (criada por tools/criar_chave_android.ps1)
// Outro lugar: variável de ambiente V_IPTV_KEY_PROPERTIES com o caminho do key.properties.
val keyPropertiesFile: File = System.getenv("V_IPTV_KEY_PROPERTIES")?.let { file(it) }
    ?: rootProject.file("../../../../iptv-chave-android/key.properties")
val keyProperties = Properties().apply {
    if (keyPropertiesFile.exists()) FileInputStream(keyPropertiesFile).use { load(it) }
}
val hasReleaseKey = keyPropertiesFile.exists()

// Pacote da Play Store (.aab) sem a chave própria seria recusado pela loja: falha logo, com explicação.
if (!hasReleaseKey && gradle.startParameter.taskNames.any { it.contains("bundleRelease", ignoreCase = true) }) {
    throw GradleException(
        "Chave de assinatura não encontrada em ${keyPropertiesFile.path}. " +
            "Rode tools/criar_chave_android.ps1 (uma vez) antes de gerar o pacote da Play Store."
    )
}

android {
    namespace = "dev.iptvplayer.iptv_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Identidade do app no Android. NÃO mudar depois de distribuir: o Android trata como outro app
        // (e a Play Store não aceita troca).
        applicationId = "dev.iptvplayer.iptv_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Com a chave própria: assinado com ela (APK e .aab). Sem ela: chave de desenvolvimento deste PC,
            // que serve para testar e compartilhar o APK, mas não para a Play Store.
            signingConfig = if (hasReleaseKey) signingConfigs.getByName("release")
            else signingConfigs.getByName("debug")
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
