plugins {
    id("gekko-format")
    id("com.android.application")
    kotlin("plugin.compose")
    id("io.github.jakala-germany.gekko")
}

gekko {
    // internal: a build for testers that is not debuggable and shrunk by R8, where the agent takes its key through its
    // provider instead of run-as
    variants.set(listOf("debug", "internal"))
    agent.set(project(":agent-android"))
    // The agent of this build is the one the hooks are made for
    networkMocks.set(true)
}

android {
    namespace = "com.jakala.gekko.sample"
    compileSdk = 37
    compileSdkMinor = 1

    defaultConfig {
        applicationId = "com.jakala.gekko.sample"
        minSdk = 24
        targetSdk = 37
        versionCode = 1
        versionName = "1.0"
    }

    buildFeatures { compose = true }

    buildTypes {
        create("internal") {
            initWith(getByName("release"))
            isDebuggable = false
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.getByName("debug")
            // The agent of this repository has debug and release only
            matchingFallbacks += listOf("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation(platform(libs.androidx.compose.bom))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation(libs.androidx.activity.compose)
    // The request the sample makes, hooked by the gekko plugin like the OkHttp of any app
    implementation(libs.okhttp)
}
