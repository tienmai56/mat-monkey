package com.tienmai.matmonkey

import android.content.Intent
import android.os.Bundle
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import com.tienmai.matmonkey.design.MatMonkeyTheme

class MainActivity : ComponentActivity() {
    private val model: MatMonkeyViewModel by viewModels {
        object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST") override fun <T : ViewModel> create(modelClass: Class<T>): T = MatMonkeyViewModel(application as MatMonkeyApplication) as T
        }
    }
    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        intent.dataString?.let(model::receiveLink)
        model.notification(intent)
        if (savedInstanceState == null) model.widget(intent)
        setContent { MatMonkeyTheme { MatMonkeyApp(model) } }
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.dataString?.let(model::receiveLink)
        model.notification(intent)
        model.widget(intent)
    }
}
