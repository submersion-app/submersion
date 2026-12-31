allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// Flutter's integration_test asks for open versions ("1.2+"), so Gradle asks
// every repository for the newest one again once its answer is a day old, and
// Maven Central refused CI with HTTP 429 (issue #6280). These are the versions
// "1.2+" and "3.3+" came to: espresso-core 3.3.0 itself needs runner 1.3.0.
// Only these exact requests are answered. A force would also replace the newer
// runner that libdivecomputer_plugin names for its instrumented tests.
// test/architecture/android_open_versions_test.dart fails when a build script
// asks for an open version that is not listed here.
fun ResolutionStrategy.pinOpenVersions() {
    eachDependency {
        when ("${requested.group}:${requested.name}:${requested.version}") {
            "androidx.test:runner:1.2+" -> useVersion("1.3.0")
            "androidx.test:rules:1.2+" -> useVersion("1.2.0")
            "androidx.test.espresso:espresso-core:3.3+" -> useVersion("3.3.0")
        }
    }
}

// Force consistent dependency versions to resolve AAR metadata conflicts
subprojects {
    // configurations.all below leaves out what a build script itself runs on.
    buildscript.configurations.all {
        resolutionStrategy { pinOpenVersions() }
    }
    configurations.all {
        resolutionStrategy {
            // Force compatible versions of media libraries
            force("androidx.media:media:1.7.0")
            // Force one Media3 version for every module: the version
            // video_player_android is built against, which
            // submersion_transcoder matches. Mixing versions crashes as soon
            // as the transformer applies an effect (issue #3521).
            val media3 = "1.9.2"
            force("androidx.media3:media3-common:$media3")
            force("androidx.media3:media3-exoplayer:$media3")
            force("androidx.media3:media3-exoplayer-dash:$media3")
            force("androidx.media3:media3-exoplayer-hls:$media3")
            pinOpenVersions()
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// Ensure Kotlin and Java JVM targets match within each subproject.
//
// AGP 8+ rejects mismatched Kotlin/Java targets. Third-party Flutter plugins
// (e.g. desktop_drop) set compileOptions to 1.8 but don't set kotlinOptions,
// causing Kotlin to inherit a different default. Rather than forcing all
// subprojects to JVM 21 (which breaks plugins whose source requires JVM 1.8),
// we align Kotlin to each subproject's own Java target after evaluation.
gradle.projectsEvaluated {
    subprojects {
        // Read the Java bytecode target that the plugin's build script configured.
        // Prefer targetCompatibility (what AGP checks against) with a fallback
        // to sourceCompatibility.
        val compileOptions = extensions.findByType(
            com.android.build.gradle.BaseExtension::class.java,
        )?.compileOptions ?: return@subprojects
        val javaTarget = compileOptions.targetCompatibility
            ?: compileOptions.sourceCompatibility
            ?: return@subprojects

        val kotlinTarget = when (javaTarget) {
            JavaVersion.VERSION_1_8 ->
                org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_1_8
            JavaVersion.VERSION_11 ->
                org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11
            JavaVersion.VERSION_17 ->
                org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
            JavaVersion.VERSION_21 ->
                org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_21
            else ->
                org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_1_8
        }

        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>()
            .configureEach {
                compilerOptions {
                    jvmTarget.set(kotlinTarget)
                }
            }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
