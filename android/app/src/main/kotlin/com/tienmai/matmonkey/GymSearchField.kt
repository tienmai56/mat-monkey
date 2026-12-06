package com.tienmai.matmonkey

import android.location.Geocoder
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.google.android.gms.tasks.CancellationTokenSource
import com.google.android.libraries.places.api.Places
import com.google.android.libraries.places.api.model.AutocompleteSessionToken
import com.google.android.libraries.places.api.model.AutocompletePrediction
import com.google.android.libraries.places.api.net.FindAutocompletePredictionsRequest
import com.google.android.libraries.places.api.net.PlacesClient
import com.tienmai.matmonkey.design.*
import kotlinx.coroutines.*
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

internal data class GymSuggestion(
    val title: String,
    val subtitle: String = "",
    val fromGoogle: Boolean = false,
)

/** Google Places autocomplete with a system-geocoder fallback; typed gym names always remain valid. */
@Composable internal fun GymSearchField(
    value: String,
    change: (String) -> Unit,
    knownGyms: List<String>,
    label: String = "Your home gym",
    formStyle: Boolean = false,
    enabled: Boolean = true,
    iconLeft: String? = null,
    onPick: (GymSuggestion) -> Unit = {},
) {
    val context = LocalContext.current
    val focusManager = LocalFocusManager.current
    val placesClient = remember(context) { if (Places.isInitialized()) Places.createClient(context) else null }
    var active by remember { mutableStateOf(false) }
    var sessionToken by remember { mutableStateOf<AutocompleteSessionToken?>(null) }
    var remoteSuggestions by remember { mutableStateOf(emptyList<GymSuggestion>()) }
    var searching by remember { mutableStateOf(false) }
    var unavailable by remember { mutableStateOf(false) }

    LaunchedEffect(value, active, enabled, placesClient, sessionToken) {
        remoteSuggestions = emptyList()
        searching = false
        unavailable = false
        val query = value.trim()
        if (!active || !enabled || query.length < 2) return@LaunchedEffect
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
            } else {
                @Suppress("DEPRECATION")
                remoteSuggestions = withContext(Dispatchers.IO) {
                    Geocoder(context).getFromLocationName(query, 5).orEmpty().mapNotNull { address ->
                        val fullAddress = address.getAddressLine(0)?.trim().orEmpty()
                        val title = address.featureName?.trim().orEmpty().ifBlank { fullAddress }
                        title.takeIf(String::isNotBlank)?.let {
                            GymSuggestion(title, fullAddress.takeUnless { line -> line.equals(title, ignoreCase = true) }.orEmpty())
                        }
                    }.distinct()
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

    val fieldModifier = Modifier.onFocusChanged { focus ->
        active = enabled && focus.isFocused
        sessionToken = if (enabled && focus.isFocused) sessionToken ?: AutocompleteSessionToken.newInstance() else null
    }
    if (formStyle) MMFormInput(value, change, label, fieldModifier, enabled = enabled, accessibilityLabel = label, compact = iconLeft != null, iconLeft = iconLeft)
    else MMInput(value, change, label, fieldModifier)
    if (active && value.trim().length >= 2) {
        val suggestions = (knownGyms.filter { it.contains(value, true) }.map(::GymSuggestion) + remoteSuggestions)
            .distinctBy { it.title to it.subtitle }
            .filterNot { it.title.equals(value, ignoreCase = true) && it.subtitle.isBlank() }
            .take(5)
        if (suggestions.isNotEmpty()) {
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(MMRadius.radiusMd),
                color = MMColor.surfaceCard,
                shadowElevation = 2.dp,
            ) {
                Column {
                    suggestions.forEachIndexed { index, place ->
                        if (index > 0) HorizontalDivider(Modifier.padding(start = 44.dp), color = MMColor.ink200)
                        GymSuggestionRow(place) {
                            active = false
                            sessionToken = null
                            onPick(place)
                            change(place.title)
                            focusManager.clearFocus()
                        }
                    }
                }
            }
        }
        if (suggestions.any(GymSuggestion::fromGoogle)) {
            Image(
                painterResource(com.google.android.libraries.places.R.drawable.google_maps_attribution_image),
                contentDescription = "Google Maps",
                modifier = Modifier.padding(start = 14.dp, top = 4.dp).height(16.dp),
            )
        }
        val status = when {
                searching -> "Searching…"
                unavailable -> "Search unavailable. You can enter the venue name."
                suggestions.isEmpty() -> "No matches. You can keep the name you entered."
                else -> null
            }
        status?.let { Text(it, color = MMColor.textTertiary, style = MaterialTheme.typography.bodySmall) }
    }
}

@Composable internal fun GymSuggestionRow(suggestion: GymSuggestion, select: () -> Unit) {
    val description = listOf(suggestion.title, suggestion.subtitle).filter(String::isNotBlank).joinToString(", ")
    TextButton(
        onClick = select,
        modifier = Modifier.fillMaxWidth().heightIn(min = MMSpacing.tapTarget).semantics { contentDescription = description },
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
        colors = ButtonDefaults.textButtonColors(contentColor = MMColor.textPrimary),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            MMIcon("map-pin", null, Modifier.size(18.dp).padding(top = 2.dp), MMColor.textTertiary)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    suggestion.title,
                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                    color = MMColor.textPrimary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                if (suggestion.subtitle.isNotBlank()) Text(
                    suggestion.subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MMColor.textTertiary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

internal suspend fun PlacesClient.autocomplete(query: String, sessionToken: AutocompleteSessionToken): List<GymSuggestion> =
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
                    response.autocompletePredictions.map(AutocompletePrediction::toGymSuggestion).distinct(),
                )
            }
            .addOnFailureListener { error -> if (continuation.isActive) continuation.resumeWithException(error) }
            .addOnCanceledListener { continuation.cancel() }
        continuation.invokeOnCancellation { cancellation.cancel() }
    }

private fun AutocompletePrediction.toGymSuggestion() = GymSuggestion(
    title = getPrimaryText(null).toString(),
    subtitle = getSecondaryText(null).toString(),
    fromGoogle = true,
)
