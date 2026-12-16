import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

val pluginName = "RifflineMidi"
val godotVersion = "4.8.0.stable" // match the Godot editor you export with

android {
    namespace = "org.riffline.midi"
    compileSdk = 35

    defaultConfig {
        minSdk = 24 // android.media.midi needs 23; Godot 4 needs 24
        manifestPlaceholders["godotPluginName"] = pluginName
        manifestPlaceholders["godotPluginPackageName"] = "org.riffline.midi.RifflineMidi"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions { jvmTarget.set(JvmTarget.JVM_17) }
}

dependencies {
    // Provided by the Godot app at runtime; only compiled against here.
    compileOnly("org.godotengine:godot:$godotVersion")
    testImplementation("junit:junit:4.13.2")
}

// `gradle installToGodot` builds both AARs and copies them into the Godot project,
// where godot/addons/riffline_midi/plugin.gd adds them to Android exports.
tasks.register<Copy>("installToGodot") {
    dependsOn("assembleDebug", "assembleRelease")
    from(layout.buildDirectory.dir("outputs/aar"))
    include("riffline-midi-debug.aar", "riffline-midi-release.aar")
    into(rootProject.file("../../godot/addons/riffline_midi/android"))
}
