package com.tienmai.matmonkey

import android.location.Geocoder
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import com.google.android.gms.tasks.CancellationTokenSource
import com.google.android.libraries.places.api.Places
import com.google.android.libraries.places.api.model.AutocompleteSessionToken
import com.google.android.libraries.places.api.net.FindAutocompletePredictionsRequest
import com.google.android.libraries.places.api.net.PlacesClient
import com.tienmai.matmonkey.design.*
import kotlinx.coroutines.*
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** Google Places autocomplete with a system-geocoder fallback; typed gym names always remain valid. */
@Composable fun GymSearchField(value: String, change: (String) -> Unit, knownGyms: List<String>, label: String = "Your home gym") {
    val context = LocalContext.current
    val placesClient = remember(context) { if (Places.isInitialized()) Places.createClient(context) else null }
    var active by remember { mutableStateOf(false) }
    var sessionToken by remember { mutableStateOf<AutocompleteSessionToken?>(null) }
    var remoteSuggestions by remember { mutableStateOf(emptyList<String>()) }
    var googleAttribution by remember { mutableStateOf(false) }
    var searching by remember { mutableStateOf(false) }
    var unavailable by remember { mutableStateOf(false) }

    LaunchedEffect(value, active, placesClient, sessionToken) {
        remoteSuggestions = emptyList()
        googleAttribution = false
        searching = false
        unavailable = false
        val query = value.trim()
        if (!active || query.length < 2) return@LaunchedEffect
        delay(350)
        searching = true
        try {
            val googleResults = placesClient?.let { client ->
                runCatching {
                    client.autocomplete(query, sessionToken ?: AutocompleteSessionToken.newInstance())
                }.getOrElse { error ->
                    if (error is CancellationException) throw error
                    emptyList()
                }
            }.orEmpty()
            if (googleResults.isNotEmpty()) {
                remoteSuggestions = googleResults
                googleAttribution = true
            } else {
                @Suppress("DEPRECATION")
                remoteSuggestions = withContext(Dispatchers.IO) {
                    Geocoder(context).getFromLocationName(query, 5).orEmpty().mapNotNull { it.getAddressLine(0) }.distinct()
                }
            }
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            unavailable = true
        } finally {
            searching = false
        }
    }

    MMInput(value, change, label, Modifier.onFocusChanged { focus ->
        active = focus.isFocused
        sessionToken = if (focus.isFocused) sessionToken ?: AutocompleteSessionToken.newInstance() else null
    })
    if (active && value.trim().length >= 2) {
        val suggestions = (knownGyms.filter { it.contains(value, true) } + remoteSuggestions)
            .distinct().filter { it != value }.take(5)
        suggestions.forEach { place ->
            TextButton({
                active = false
                sessionToken = null
                change(place)
            }) { Text(place) }
        }
        if (googleAttribution && suggestions.isNotEmpty()) {
            Image(
                painterResource(com.google.android.libraries.places.R.drawable.google_maps_attribution_image),
                contentDescription = "Google Maps",
                modifier = Modifier.height(16.dp),
            )
        }
        Text(
            when {
                searching -> "Searching…"
                unavailable -> "Search unavailable. You can enter the venue name."
                suggestions.isEmpty() -> "No matches. You can keep the name you entered."
                else -> "Choose a gym or keep your own name."
            },
            color = MMColor.textSecondary,
            style = MaterialTheme.typography.bodySmall,
        )
    }
}

private suspend fun PlacesClient.autocomplete(query: String, sessionToken: AutocompleteSessionToken): List<String> =
    suspendCancellableCoroutine { continuation ->
        val cancellation = CancellationTokenSource()
        val request = FindAutocompletePredictionsRequest.builder()
            .setQuery(query)
            .setSessionToken(sessionToken)
            .setCancellationToken(cancellation.token)
            .build()
        findAutocompletePredictions(request)
            .addOnSuccessListener { response ->
                if (continuation.isActive) continuation.resume(
                    response.autocompletePredictions.map { it.getFullText(null).toString() }.distinct(),
                )
            }
            .addOnFailureListener { error -> if (continuation.isActive) continuation.resumeWithException(error) }
            .addOnCanceledListener { continuation.cancel() }
        continuation.invokeOnCancellation { cancellation.cancel() }
    }
