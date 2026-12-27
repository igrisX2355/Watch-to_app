plugins {
    kotlin("jvm") version "2.4.20"
    application
}

repositories {
    mavenCentral()
    maven("https://jitpack.io") { content { includeGroup("com.github.TeamNewPipe") } }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    implementation("com.github.TeamNewPipe:NewPipeExtractor:v0.27.1")
    implementation("com.google.code.gson:gson:2.11.0")
}

kotlin.sourceSets.main {
    kotlin.srcDir("../../android/app/src/main/kotlin")
    kotlin.include("**/YtStreams.kt", "**/WatchtoDownloader.kt", "**/Extractor.kt", "**/WindowsHls.kt")
}

application { mainClass = "app.watchto.watchto.ExtractorKt" }
