allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

// IMPORTANT: the `afterEvaluate { compileSdk = 36 }` override MUST be
// registered before the `evaluationDependsOn(":app")` block — once the
// subproject is evaluated Gradle refuses to attach further afterEvaluate
// hooks (see /.cursor/rules/gray_part_pitfalls.md §2 & §7).
//
// Some legacy plugins still ship with compileSdk=33/34 while their
// transitive deps demand 36. Without this override, R8 aborts with
// "requires compileSdk 36 or later".
subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)

    afterEvaluate {
        extensions
            .findByType(com.android.build.gradle.LibraryExtension::class.java)
            ?.apply {
                if ((compileSdk ?: 0) < 36) {
                    compileSdk = 36
                }
            }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
