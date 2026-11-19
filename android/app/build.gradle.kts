import java.util.Properties
plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.kotlin.compose)
}
android {
    namespace = "com.tienmai.matmonkey"
    compileSdk = 36
    defaultConfig { applicationId = "com.tienmai.matmonkey"; minSdk = 29; testInstrumentationRunner = "android.test.InstrumentationTestRunner"; targetSdk = 36; versionCode = providers.gradleProperty("versionCode").orNull?.toInt() ?: 1; versionName = "0.1.0" }
    flavorDimensions += "environment"
    productFlavors {
        listOf("staging", "prod").forEach { env -> create(env) {
            dimension = "environment"
            if (env == "staging") applicationIdSuffix = ".staging"
            val config = Properties().apply {
                if (env == "staging") rootProject.file("config/staging.properties.example").inputStream().use { load(it) }
                rootProject.file("config/$env.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
            }
            listOf("SUPABASE_URL", "SUPABASE_PUBLISHABLE_KEY", "GOOGLE_WEB_CLIENT_ID", "GOOGLE_PLACES_API_KEY", "TERMS_URL", "PRIVACY_URL", "FIREBASE_APP_ID", "FIREBASE_API_KEY", "FIREBASE_PROJECT_ID", "FIREBASE_SENDER_ID").forEach { key ->
                val value = config.getProperty(key, "").replace("\\", "\\\\").replace("\"", "\\\"")
                buildConfigField("String", key, "\"$value\"")
            }
            buildConfigField("String", "APP_LINK_HOST", "\"mymatmonkey.com\"")
            buildConfigField("boolean", "PUSH_ENABLED", config.getProperty("PUSH_ENABLED", "false"))
            buildConfigField("boolean", "APP_LINKS_ENABLED", config.getProperty("APP_LINKS_ENABLED", "false"))
            manifestPlaceholders["appLinkHost"] = "mymatmonkey.com"
            resValue("string", "app_name", if (env == "staging") "Mat Monkey Staging" else "Mat Monkey")
        } }
    }
    signingConfigs {
        val path = providers.environmentVariable("MM_UPLOAD_KEYSTORE_PATH").orNull
        if (path != null) create("upload") {
            storeFile = file(path)
            storePassword = providers.environmentVariable("MM_UPLOAD_STORE_PASSWORD").get()
            keyAlias = providers.environmentVariable("MM_UPLOAD_KEY_ALIAS").get()
            keyPassword = providers.environmentVariable("MM_UPLOAD_KEY_PASSWORD").get()
        }
    }
    buildTypes {
        debug { applicationIdSuffix = ".debug" }
        release { signingConfig = signingConfigs.findByName("upload"); isMinifyEnabled = true; isShrinkResources = true; proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro") }
    }
    buildFeatures { compose = true; buildConfig = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
}
kotlin { jvmToolchain(21); compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }
dependencies {
    implementation(project(":core:data"))
    implementation(project(":core:designsystem"))
    implementation(libs.serialization.json)
    implementation(libs.coroutines.android)
    implementation(libs.activity.compose)
    implementation(libs.splashscreen)
    implementation(libs.lifecycle.compose)
    implementation(libs.lifecycle.viewmodel)
    implementation(libs.navigation.compose)
    implementation(libs.credentials)
    implementation(libs.credentials.play)
    implementation(libs.googleid)
    implementation(libs.browser)
    implementation(libs.firebase.messaging)
    implementation(libs.places)
    implementation(libs.zxing)
    implementation(libs.code.scanner)
    implementation(libs.compose.tooling.preview)
    debugImplementation(libs.compose.tooling)
    androidTestCompileOnly(files("${android.sdkDirectory}/platforms/android-${android.compileSdk}/optional/android.test.base.jar"))
    androidTestCompileOnly(files("${android.sdkDirectory}/platforms/android-${android.compileSdk}/optional/android.test.runner.jar"))
}
// A release must be deliberately configured; an empty developer build can still be inspected.
tasks.matching { it.name == "preProdReleaseBuild" || it.name == "preStagingReleaseBuild" }.configureEach {
    doFirst {
        val env = if (name.contains("Prod")) "prod" else "staging"
        val configFile = rootProject.file("config/$env.properties")
        require(configFile.exists()) { "Copy config/$env.properties.example to config/$env.properties and configure it before release." }
        val config = Properties().apply { configFile.inputStream().use { load(it) } }
        listOf("SUPABASE_URL", "SUPABASE_PUBLISHABLE_KEY", "GOOGLE_WEB_CLIENT_ID", "GOOGLE_PLACES_API_KEY", "TERMS_URL", "PRIVACY_URL").forEach { require(!config.getProperty(it).isNullOrBlank()) { "$it is required for release" } }
        require(config.getProperty("SUPABASE_URL").startsWith("https://"))
        require(!config.getProperty("SUPABASE_PUBLISHABLE_KEY").startsWith("sb_secret_")) { "Use a publishable key in the app." }
        if (env == "prod") require(android.signingConfigs.findByName("upload") != null) { "Configure the MM_UPLOAD_* environment variables before building a Play release." }
    }
}
