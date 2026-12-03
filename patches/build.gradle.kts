group = "dboard.morphe"

patches {
    about {
        name = "Dboard"
        description = "An ungoogled, no-telemetry Gboard: Google's tracking, analytics and ad hosts " +
            "cut off, federated learning and usage-stats forced off, promo nags and the AI writing " +
            "tools flag left off by default — while voice typing, Emoji Kitchen, GIFs, stickers and " +
            "the rest of ordinary typing keep working."
        source = "Dboard (trimmed Gboard-only fork of Entree3k/Morning-Entree-Patches, GPL-3.0)"
        author = "Dboard"
        contact = "na"
        website = "https://morphe.software"
        license = "GPLv3"
    }
}

kotlin {
    compilerOptions {
        freeCompilerArgs.add("-Xcontext-parameters")
    }
}

// Separate configuration so gson is available at runtime for the
// generatePatchesList task but never bundled into the APK.
val patchListGeneratorClasspath: Configuration by configurations.creating

dependencies {
    compileOnly(libs.gson)
    patchListGeneratorClasspath(libs.gson)
}

tasks {
    register<JavaExec>("generatePatchesList") {
        description = "Build patch with patch list"

        dependsOn(build)

        classpath = sourceSets["main"].runtimeClasspath + patchListGeneratorClasspath
        mainClass.set("util.PatchListGeneratorKt")
    }

    // Used by gradle-semantic-release-plugin.
    publish {
        dependsOn("generatePatchesList")
    }
}
