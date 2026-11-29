import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.gradle.api.execution.TaskExecutionGraph
import org.gradle.api.execution.TaskExecutionGraphListener
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("com.google.gms.google-services")
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseSigningPropertiesFile = rootProject.file("key.properties")
val releaseSigningProperties = Properties()
val releaseSigningPropertiesReadable = releaseSigningPropertiesFile.isFile &&
    runCatching {
        releaseSigningPropertiesFile.inputStream().use { input ->
            releaseSigningProperties.load(input)
        }
    }.isSuccess
val releaseStoreFilePath = releaseSigningProperties.getProperty("storeFile")
val releaseStoreFile = releaseStoreFilePath?.takeIf { it.isNotBlank() }?.let {
    rootProject.file(it)
}
val releaseSigningConfigured = releaseSigningPropertiesReadable &&
    releaseStoreFile?.isFile == true &&
    !releaseSigningProperties.getProperty("storePassword").isNullOrBlank() &&
    !releaseSigningProperties.getProperty("keyAlias").isNullOrBlank() &&
    !releaseSigningProperties.getProperty("keyPassword").isNullOrBlank()

val releaseSigningSetupMessage =
    "Android release signing is not configured. Add the required values to the ignored android/key.properties file and provide the referenced keystore."

val appProject = project
gradle.taskGraph.addTaskExecutionGraphListener(
    object : TaskExecutionGraphListener {
        override fun graphPopulated(taskGraph: TaskExecutionGraph) {
            val releaseArtifactRequested = taskGraph.allTasks.any { task ->
                val taskName = task.name.lowercase()
                task.project == appProject &&
                    taskName.contains("release") &&
                    (taskName.startsWith("assemble") ||
                        taskName.startsWith("bundle") ||
                        taskName.startsWith("package") ||
                        taskName.startsWith("sign"))
            }
            if (releaseArtifactRequested && !releaseSigningConfigured) {
                throw GradleException(releaseSigningSetupMessage)
            }
        }
    },
)

android {
    namespace = "com.example.dormease"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    if (releaseSigningConfigured) {
        signingConfigs.create("release") {
            storeFile = releaseStoreFile!!
            storePassword = releaseSigningProperties.getProperty("storePassword")
            keyAlias = releaseSigningProperties.getProperty("keyAlias")
            keyPassword = releaseSigningProperties.getProperty("keyPassword")
        }
    }

    defaultConfig {
        applicationId = "com.example.dormease"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            if (releaseSigningConfigured) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

tasks.configureEach {
    val taskName = name.lowercase()
    val createsReleaseArtifact = taskName.contains("release") &&
        (taskName.startsWith("assemble") ||
            taskName.startsWith("bundle") ||
            taskName.startsWith("package") ||
            taskName.startsWith("sign"))
    if (createsReleaseArtifact) {
        doFirst {
            if (!releaseSigningConfigured) {
                throw GradleException(releaseSigningSetupMessage)
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
