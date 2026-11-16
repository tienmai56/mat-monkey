package com.tienmai.matmonkey

import android.location.Geocoder
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalContext
import com.tienmai.matmonkey.design.*
import kotlinx.coroutines.*

/** Optional system address lookup: typed names remain valid without a location service. */
@Composable fun GymSearchField(value: String, change: (String) -> Unit, knownGyms: List<String>, label: String = "Your home gym") {
    val context = LocalContext.current
    var active by remember { mutableStateOf(false) }
    var places by remember { mutableStateOf(emptyList<String>()) }
    var searching by remember { mutableStateOf(false) }
    var unavailable by remember { mutableStateOf(false) }
    LaunchedEffect(value, active) {
        places = emptyList(); searching = false; unavailable = false
        if (!active || value.trim().length < 2) return@LaunchedEffect
        delay(350); searching = true
        try {
            @Suppress("DEPRECATION")
            val found = withContext(Dispatchers.IO) { Geocoder(context).getFromLocationName(value.trim(), 5).orEmpty().mapNotNull { it.getAddressLine(0) } }
            places = found.distinct()
        } catch (e: CancellationException) { throw e } catch (_: Exception) { unavailable = true }
        finally { searching = false }
    }
    MMInput(value, change, label, Modifier.onFocusChanged { active = it.isFocused })
    if (active && value.trim().length >= 2) {
        val suggestions = (knownGyms.filter { it.contains(value, true) } + places).distinct().filter { it != value }.take(5)
        suggestions.forEach { place -> TextButton({ active = false; change(place) }) { Text(place) } }
        Text(when { searching -> "Searching…"; unavailable -> "Search unavailable. You can enter the venue name."; suggestions.isEmpty() -> "No matches. You can keep the name you entered."; else -> "Choose a gym or keep your own name." }, color = MMColor.textSecondary, style = MaterialTheme.typography.bodySmall)
    }
}
