import java.io.FileInputStream
import java.net.URI
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

val sherpaVersion = "1.12.34"
val sherpaAarName = "sherpa-onnx-static-link-onnxruntime-$sherpaVersion.aar"
val sherpaAarUrl =
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/v$sherpaVersion/$sherpaAarName"
val libsDir = file("libs")
val sherpaAarFile = file("libs/$sherpaAarName")

val fetchSherpaOnnxAar by tasks.registering {
    description = "Downloads official k2-fsa sherpa-onnx static-link Android AAR if missing."
    outputs.file(sherpaAarFile)
    onlyIf { !sherpaAarFile.exists() || sherpaAarFile.length() < 1_000_000L }
    doLast {
        libsDir.mkdirs()
        println("Downloading $sherpaAarUrl ...")
        val tmp = file("libs/$sherpaAarName.tmp")
        URI(sherpaAarUrl).toURL().openStream().use { input ->
            tmp.outputStream().use { output -> input.copyTo(output) }
        }
        if (!tmp.renameTo(sherpaAarFile)) {
            tmp.copyTo(sherpaAarFile, overwrite = true)
            tmp.delete()
        }
    }
}

val keystorePropsFile = rootProject.file("keystore.properties")
val keystoreProps = Properties().apply {
    if (keystorePropsFile.exists()) {
        FileInputStream(keystorePropsFile).use { load(it) }
    }
}

android {
    namespace = "com.bolkey.app"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.gurtejgill.bolkey"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "1.0.0"

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    signingConfigs {
        if (keystorePropsFile.exists()) {
            create("release") {
                storeFile = rootProject.file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        debug {
            applicationIdSuffix = ""
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    packaging {
        jniLibs {
            pickFirsts += listOf("**/libsherpa-onnx-jni.so", "**/libonnxruntime.so")
        }
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

tasks.named("preBuild") {
    dependsOn(fetchSherpaOnnxAar)
}

dependencies {
    implementation(files("libs/$sherpaAarName"))

    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("com.google.android.material:material:1.12.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
