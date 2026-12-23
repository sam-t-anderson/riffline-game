// A MIDI keyboard made of software: a tiny app whose "piano" plays by itself, so that Riffline's MIDI plugin
// can be tried on a phone (also a simulated one) with nothing plugged in. Never part of the game.
//   gradle :fake-piano:assembleDebug
plugins {
    id("com.android.application")
}

android {
    namespace = "org.riffline.fakepiano"
    compileSdk = 35
    defaultConfig {
        minSdk = 24
        targetSdk = 35
        versionCode = 1
        versionName = "1"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
