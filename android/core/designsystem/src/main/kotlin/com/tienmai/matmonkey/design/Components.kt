package com.tienmai.matmonkey.design

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import coil3.ImageLoader
import coil3.compose.AsyncImage
import coil3.svg.SvgDecoder
import com.tienmai.matmonkey.core.designsystem.R

val DisplayFont = FontFamily(Font(R.font.bricolage_extra_bold, FontWeight.ExtraBold))
val BodyFont = FontFamily(Font(R.font.archivo_regular), Font(R.font.archivo_semibold, FontWeight.SemiBold))
val MonoFont = FontFamily(Font(R.font.jetbrains_mono))
@Composable fun MatMonkeyTheme(content: @Composable () -> Unit) {
    val typography = Typography(
        displayLarge = TextStyle(fontFamily = DisplayFont, fontSize = MMType.displayXl, lineHeight = 46.sp, letterSpacing = (-1.44).sp),
        headlineLarge = TextStyle(fontFamily = DisplayFont, fontSize = MMType.displayL, lineHeight = 36.sp, letterSpacing = (-1.08).sp),
        headlineMedium = TextStyle(fontFamily = DisplayFont, fontSize = MMType.displayM, lineHeight = 30.sp),
        titleLarge = TextStyle(fontFamily = DisplayFont, fontSize = MMType.titleL),
        titleMedium = TextStyle(fontFamily = DisplayFont, fontSize = MMType.titleM),
        titleSmall = TextStyle(fontFamily = DisplayFont, fontSize = MMType.titleS),
        bodyLarge = TextStyle(fontFamily = BodyFont, fontSize = MMType.bodyL, lineHeight = 25.sp),
        bodyMedium = TextStyle(fontFamily = BodyFont, fontSize = MMType.body, lineHeight = 22.sp),
        bodySmall = TextStyle(fontFamily = BodyFont, fontSize = MMType.bodyS, lineHeight = 18.sp),
        labelLarge = TextStyle(fontFamily = DisplayFont, fontSize = MMType.titleS),
        labelMedium = TextStyle(fontFamily = BodyFont, fontSize = MMType.caption),
    )
    MaterialTheme(colorScheme = lightColorScheme(primary = MMColor.accent, onPrimary = MMColor.white, secondary = MMColor.ink900,
        background = MMColor.bgApp, onBackground = MMColor.textPrimary, surface = MMColor.surfaceCard, onSurface = MMColor.textPrimary,
        surfaceVariant = MMColor.paper2, onSurfaceVariant = MMColor.textSecondary, error = MMColor.danger500), typography = typography, content = content)
}
@Composable private fun svgLoader(): ImageLoader {
    val context = LocalContext.current
    return remember(context) { ImageLoader.Builder(context).components { add(SvgDecoder.Factory()) }.build() }
}
@Composable fun MMIcon(name: String, description: String?, modifier: Modifier = Modifier, tint: Color = MMColor.ink900) {
    AsyncImage("file:///android_asset/icons/$name.svg", description, imageLoader = svgLoader(), modifier = modifier.size(24.dp), colorFilter = ColorFilter.tint(tint))
}
@Composable fun MMLogo(modifier: Modifier = Modifier) { AsyncImage("file:///android_asset/logo-mark.svg", "Mat Monkey", imageLoader = svgLoader(), modifier = modifier.size(40.dp)) }
@Composable fun MMGoogleSignInIcon(modifier: Modifier = Modifier) { AsyncImage("file:///android_asset/google-sign-in.svg", null, imageLoader = svgLoader(), modifier = modifier.size(18.dp)) }
@Composable fun MMWordmark(modifier: Modifier = Modifier, markSize: androidx.compose.ui.unit.Dp = 32.dp) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        MMLogo(Modifier.size(markSize))
        Row {
            Text("mat monkey", style = MaterialTheme.typography.titleLarge, color = MMColor.ink900)
            Text(".", style = MaterialTheme.typography.titleLarge, color = MMColor.accent)
        }
    }
}
enum class MMButtonSize(val minHeight: Dp, val iconSize: Dp) {
    Small(36.dp, 16.dp), Medium(48.dp, 18.dp), Large(56.dp, 20.dp)
}

@Composable fun MMButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    primary: Boolean = true,
    foreground: Color? = null,
    iconLeft: String? = null,
    size: MMButtonSize = MMButtonSize.Medium,
    container: Color? = null,
) {
    val content = foreground ?: if (primary) MMColor.textOnAccent else MMColor.ink900
    val small = size == MMButtonSize.Small
    val large = size == MMButtonSize.Large
    val padding = if (small) PaddingValues(horizontal = 14.dp, vertical = 0.dp) else ButtonDefaults.ContentPadding
    val textStyle = when (size) {
        MMButtonSize.Small -> MaterialTheme.typography.labelLarge.copy(fontSize = 14.sp, lineHeight = 14.sp, fontWeight = FontWeight.Bold)
        MMButtonSize.Medium -> MaterialTheme.typography.labelLarge
        MMButtonSize.Large -> MaterialTheme.typography.labelLarge.copy(fontSize = 17.sp)
    }
    if (primary) Button(
        onClick,
        modifier.heightIn(min = size.minHeight).drawBehind {
            if (large && enabled) drawRoundRect(MMColor.accentShade, topLeft = Offset(0f, 3.dp.toPx()),
                size = this.size, cornerRadius = CornerRadius(this.size.height / 2))
        },
        enabled = enabled,
        shape = RoundedCornerShape(MMRadius.radiusPill),
        contentPadding = padding,
        colors = ButtonDefaults.buttonColors(
            containerColor = container ?: MMColor.accent,
            contentColor = content,
            disabledContainerColor = if (large) MMColor.ink100 else Color.Unspecified,
            disabledContentColor = if (large) MMColor.textDisabled else content.copy(alpha = .48f),
        ),
    ) {
        if (iconLeft != null) {
            MMIcon(iconLeft, null, Modifier.size(size.iconSize), LocalContentColor.current)
            Spacer(Modifier.width(8.dp))
        }
        Text(text, style = textStyle,
            maxLines = if (small) 1 else Int.MAX_VALUE, overflow = if (small) TextOverflow.Ellipsis else TextOverflow.Clip)
    }
    else OutlinedButton(
        onClick,
        modifier.heightIn(min = size.minHeight),
        enabled = enabled,
        shape = RoundedCornerShape(MMRadius.radiusPill),
        contentPadding = padding,
        border = BorderStroke(1.5.dp, content.copy(alpha = if (enabled) .72f else .32f)),
        colors = ButtonDefaults.outlinedButtonColors(
            containerColor = container ?: Color.Transparent,
            contentColor = content,
            disabledContentColor = content.copy(alpha = .42f),
        ),
    ) {
        if (iconLeft != null) {
            MMIcon(iconLeft, null, Modifier.size(size.iconSize), LocalContentColor.current)
            Spacer(Modifier.width(8.dp))
        }
        Text(text, style = textStyle,
            maxLines = if (small) 1 else Int.MAX_VALUE, overflow = if (small) TextOverflow.Ellipsis else TextOverflow.Clip)
    }
}

enum class MMDialogActionStyle { Primary, Secondary, Danger }

/** Button treatment used by Mat Monkey sheets and modals, including the iOS danger tint. */
@Composable
fun MMDialogAction(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    style: MMDialogActionStyle = MMDialogActionStyle.Secondary,
    enabled: Boolean = true,
    iconLeft: String? = null,
) {
    if (style != MMDialogActionStyle.Danger) {
        MMButton(
            text = text,
            onClick = onClick,
            modifier = modifier,
            enabled = enabled,
            primary = style == MMDialogActionStyle.Primary,
            iconLeft = iconLeft,
        )
        return
    }
    Button(
        onClick = onClick,
        modifier = modifier.heightIn(min = 48.dp),
        enabled = enabled,
        shape = CircleShape,
        colors = ButtonDefaults.buttonColors(
            containerColor = MMColor.dangerTint,
            contentColor = MMColor.danger500,
            disabledContainerColor = MMColor.ink100,
            disabledContentColor = MMColor.textDisabled,
        ),
        elevation = ButtonDefaults.buttonElevation(0.dp, 0.dp, 0.dp, 0.dp, 0.dp),
    ) {
        if (iconLeft != null) {
            MMIcon(iconLeft, null, Modifier.size(18.dp), if (enabled) MMColor.danger500 else MMColor.textDisabled)
            Spacer(Modifier.width(8.dp))
        }
        Text(text)
    }
}

/** Shared iOS-style dialog heading: 22dp display title, optional body copy and filled close target. */
@Composable
fun MMDialogHeader(
    title: String,
    description: String? = null,
    onClose: (() -> Unit)? = null,
) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                title,
                style = MaterialTheme.typography.titleLarge.copy(fontSize = 22.sp, lineHeight = 25.sp),
                color = MMColor.textPrimary,
            )
            if (description != null) Text(
                description,
                style = MaterialTheme.typography.bodyMedium.copy(fontSize = 15.sp, lineHeight = 22.sp),
                color = MMColor.textSecondary,
            )
        }
        if (onClose != null) Surface(
            onClick = onClose,
            modifier = Modifier.size(36.dp),
            shape = CircleShape,
            color = MMColor.paper2,
        ) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                MMIcon("x", "Close", Modifier.size(18.dp), MMColor.ink900)
            }
        }
    }
}

/** White 28dp content sheet matching SwiftUI's shared mmSheet wrapper. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MMSheet(
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    dismissEnabled: Boolean = true,
    skipPartiallyExpanded: Boolean = false,
    containerColor: Color = MMColor.white,
    content: @Composable ColumnScope.() -> Unit,
) {
    val currentDismissEnabled by rememberUpdatedState(dismissEnabled)
    // Material 3 keys SheetState on this callback. Keep it stable across saves
    // so changing the dismissal guard does not recreate and reopen the sheet.
    val confirmValueChange: (SheetValue) -> Boolean = remember {
        { currentDismissEnabled || it != SheetValue.Hidden }
    }
    val sheetState = rememberModalBottomSheetState(
        skipPartiallyExpanded = skipPartiallyExpanded,
        confirmValueChange = confirmValueChange,
    )
    ModalBottomSheet(
        onDismissRequest = { if (dismissEnabled) onDismissRequest() },
        modifier = modifier,
        sheetState = sheetState,
        properties = ModalBottomSheetProperties(shouldDismissOnBackPress = dismissEnabled),
        shape = RoundedCornerShape(topStart = MMRadius.radiusXl, topEnd = MMRadius.radiusXl),
        containerColor = containerColor,
        contentColor = MMColor.textPrimary,
        tonalElevation = 0.dp,
        scrimColor = MMColor.ink900.copy(alpha = .48f),
        dragHandle = {
            Box(
                Modifier.padding(top = 10.dp, bottom = 16.dp).width(40.dp).height(5.dp)
                    .background(MMColor.ink200, CircleShape),
            )
        },
        content = content,
    )
}

/**
 * Destructive confirmation counterpart to SwiftUI confirmationDialog: a compact
 * bottom sheet with the destructive choice first and an explicit safe choice.
 */
@Composable
fun MMConfirmationSheet(
    title: String,
    message: String? = null,
    confirmTitle: String,
    dismissTitle: String,
    onConfirm: () -> Unit,
    onDismissRequest: () -> Unit,
    confirmEnabled: Boolean = true,
    extraDestructiveTitle: String? = null,
    onExtraDestructive: (() -> Unit)? = null,
) {
    MMSheet(onDismissRequest, dismissEnabled = confirmEnabled) {
        Column(
            Modifier.fillMaxWidth().semantics { paneTitle = title; contentDescription = "$title confirmation" }
                .padding(horizontal = 20.dp).padding(bottom = 34.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(
                title,
                Modifier.fillMaxWidth(),
                style = MaterialTheme.typography.titleLarge.copy(fontSize = 22.sp, lineHeight = 25.sp),
                color = MMColor.textPrimary,
                textAlign = TextAlign.Center,
            )
            if (message != null) Text(
                message,
                Modifier.fillMaxWidth().padding(bottom = 10.dp),
                style = MaterialTheme.typography.bodyMedium.copy(fontSize = 15.sp, lineHeight = 22.sp),
                color = MMColor.textSecondary,
                textAlign = TextAlign.Center,
            )
            MMDialogAction(confirmTitle, onConfirm, Modifier.fillMaxWidth(), MMDialogActionStyle.Danger, confirmEnabled)
            if (extraDestructiveTitle != null && onExtraDestructive != null) MMDialogAction(
                extraDestructiveTitle,
                onExtraDestructive,
                Modifier.fillMaxWidth(),
                MMDialogActionStyle.Danger,
                confirmEnabled,
            )
            MMDialogAction(dismissTitle, onDismissRequest, Modifier.fillMaxWidth(), enabled = confirmEnabled)
        }
    }
}

/** Centered white 28dp modal matching SwiftUI's mmModal and its 48% ink overlay. */
@Composable
fun MMModalDialog(
    title: String,
    onDismissRequest: () -> Unit,
    description: String? = null,
    content: (@Composable ColumnScope.() -> Unit)? = null,
    actions: @Composable RowScope.() -> Unit,
) {
    Dialog(onDismissRequest, DialogProperties(dismissOnClickOutside = true, usePlatformDefaultWidth = true)) {
        val window = (LocalView.current.parent as DialogWindowProvider).window
        SideEffect {
            window.setDimAmount(.48f)
            window.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(android.graphics.Color.TRANSPARENT))
        }
        Surface(
            Modifier.widthIn(max = 340.dp).fillMaxWidth().semantics { paneTitle = title; contentDescription = "$title dialog" },
            shape = RoundedCornerShape(MMRadius.radiusXl),
            color = MMColor.white,
            tonalElevation = 0.dp,
            shadowElevation = 12.dp,
        ) {
            Column(Modifier.padding(22.dp)) {
                MMDialogHeader(title, description, onDismissRequest)
                if (content != null) Column(Modifier.padding(top = 16.dp), content = content)
                Row(
                    Modifier.fillMaxWidth().padding(top = 20.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    content = actions,
                )
            }
        }
    }
}

/**
 * Compact iOS-style menu shared by every overflow and picker menu. Raw Material
 * menus use a tonal lavender surface and platform typography, which breaks the
 * paper/ink hierarchy used by the SwiftUI app.
 */
@Composable
fun MMDropdownMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    DropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismissRequest,
        modifier = modifier.widthIn(min = 196.dp),
        shape = RoundedCornerShape(18.dp),
        containerColor = MMColor.white,
        tonalElevation = 0.dp,
        shadowElevation = 10.dp,
        border = BorderStroke(1.dp, MMColor.ink900.copy(alpha = .08f)),
        content = content,
    )
}

@Composable
fun MMMenuItem(
    text: String,
    onClick: () -> Unit,
    icon: String? = null,
    destructive: Boolean = false,
    enabled: Boolean = true,
) {
    val foreground = if (destructive) MMColor.danger500 else MMColor.textPrimary
    DropdownMenuItem(
        text = {
            Text(
                text,
                style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                color = foreground,
            )
        },
        onClick = onClick,
        modifier = Modifier.heightIn(min = 48.dp),
        enabled = enabled,
        leadingIcon = icon?.let { name ->
            { MMIcon(name, null, Modifier.size(18.dp), foreground) }
        },
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp),
    )
}
@Composable fun MMChoiceChip(
    selected: Boolean,
    onClick: () -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    compact: Boolean = false,
    icon: String? = null,
) {
    val background = if (selected) MMColor.ink900 else MMColor.white
    val foreground = if (selected) MMColor.paper else if (enabled) MMColor.textPrimary else MMColor.textDisabled
    Surface(
        onClick = onClick,
        modifier = modifier.heightIn(min = if (compact) 32.dp else 40.dp),
        enabled = enabled,
        shape = CircleShape,
        color = background,
        border = if (selected) null else BorderStroke(1.5.dp, MMColor.ink900.copy(alpha = 0.12f)),
    ) {
        Row(Modifier.padding(horizontal = if (compact) 12.dp else 16.dp, vertical = if (compact) 4.dp else 9.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
            if (icon != null) MMIcon(icon, null, Modifier.size(14.dp), foreground)
            Text(label, style = if (compact) MaterialTheme.typography.bodySmall else MaterialTheme.typography.labelLarge,
                fontWeight = if (compact) FontWeight.SemiBold else null, color = foreground, maxLines = 1)
        }
    }
}
@Composable fun MMCard(
    modifier: Modifier = Modifier,
    color: Color = MMColor.surfaceCard,
    contentPadding: PaddingValues = PaddingValues(MMSpacing.space6),
    spacing: Dp = MMSpacing.space5,
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(modifier.fillMaxWidth(), shape = RoundedCornerShape(MMRadius.radiusLg), color = color, shadowElevation = 2.dp) {
        Column(Modifier.padding(contentPadding), verticalArrangement = Arrangement.spacedBy(spacing), content = content)
    }
}
@Composable fun MMInput(value: String, onChange: (String) -> Unit, label: String, modifier: Modifier = Modifier, singleLine: Boolean = true) {
    OutlinedTextField(value, onChange, modifier.fillMaxWidth(), label = { Text(label) }, singleLine = singleLine, shape = RoundedCornerShape(MMRadius.radiusMd))
}

/** iOS MMTextField treatment used by creation flows: placeholder, white fill and a compact 50dp frame. */
@Composable fun MMFormInput(
    value: String,
    onChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    singleLine: Boolean = true,
    rows: Int = 3,
    accessibilityLabel: String? = null,
    compact: Boolean = false,
    iconLeft: String? = null,
) {
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(MMRadius.radiusMd)
    val foreground = if (enabled) MMColor.textPrimary else MMColor.textDisabled
    val border = if (focused) MMColor.borderFocus else MMColor.ink900.copy(alpha = .12f)
    val textStyle = if (compact) MaterialTheme.typography.bodyLarge.copy(fontSize = 16.sp, lineHeight = 20.sp) else MaterialTheme.typography.bodyLarge
    val lineHeight = if (compact) 20 else 24
    val verticalPadding = if (compact) 11 else 14
    BasicTextField(
        value = value,
        onValueChange = onChange,
        modifier = modifier.fillMaxWidth()
            .defaultMinSize(minHeight = if (singleLine) 50.dp else (rows * lineHeight + 2 * verticalPadding).dp)
            .background(MMColor.surfaceInput, shape)
            .border(1.5.dp, border, shape)
            .onFocusChanged { focused = it.isFocused }
            .then(if (accessibilityLabel == null) Modifier else Modifier.semantics { contentDescription = accessibilityLabel }),
        enabled = enabled,
        singleLine = singleLine,
        minLines = if (singleLine) 1 else rows,
        maxLines = if (singleLine) 1 else rows,
        textStyle = textStyle.copy(color = foreground),
        cursorBrush = SolidColor(MMColor.accent),
        decorationBox = { field ->
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = if (singleLine) 0.dp else verticalPadding.dp),
                verticalAlignment = if (singleLine) Alignment.CenterVertically else Alignment.Top,
            ) {
                if (iconLeft != null) {
                    MMIcon(iconLeft, null, Modifier.size(18.dp), MMColor.textTertiary)
                    Spacer(Modifier.width(10.dp))
                }
                Box(Modifier.weight(1f), contentAlignment = if (singleLine) Alignment.CenterStart else Alignment.TopStart) {
                    if (value.isEmpty()) Text(placeholder, style = textStyle, color = if (compact) MMColor.ink900.copy(alpha = .35f) else MMColor.textTertiary)
                    field()
                }
            }
        },
    )
}
@Composable fun MMEmpty(title: String, body: String, icon: String = "swords", action: String? = null, onAction: () -> Unit = {}) {
    Column(
        Modifier.fillMaxWidth().padding(horizontal = MMSpacing.space8, vertical = MMSpacing.space9),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(MMSpacing.space5),
    ) {
        Box(Modifier.size(64.dp).background(MMColor.surfaceSunken, CircleShape), contentAlignment = Alignment.Center) {
            MMIcon(icon, null, Modifier.size(32.dp), tint = MMColor.textSecondary)
        }
        Text(title, style = MaterialTheme.typography.titleLarge, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        Text(body, color = MMColor.textSecondary, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        if (action != null) MMButton(action, onAction, primary = false)
    }
}
@Composable fun MMAvatar(name: String, modifier: Modifier = Modifier) {
    Box(modifier.size(44.dp).clip(CircleShape).background(MMColor.mint100), contentAlignment = Alignment.Center) {
        Text(name.split(' ').mapNotNull { it.firstOrNull()?.toString() }.take(2).joinToString(""), style = MaterialTheme.typography.titleMedium, color = MMColor.mint700)
    }
}

fun MMBeltColor(rank: String): Color = when (rank.lowercase()) {
        "blue" -> MMColor.beltBlue
        "purple" -> MMColor.beltPurple
        "brown" -> MMColor.beltBrown
        "black" -> MMColor.beltBlack
        "coral" -> MMColor.beltCoral
        "red" -> MMColor.beltRed
        "grey" -> MMColor.beltGrey
        "yellow" -> MMColor.beltYellow
        "orange" -> MMColor.beltOrange
        "green" -> MMColor.beltGreen
        else -> MMColor.beltWhite
}

@Composable fun MMBelt(rank: String, stripes: Int, modifier: Modifier = Modifier, showLabel: Boolean = true) {
    val belt = MMBeltColor(rank)
    val bar = if (rank.lowercase() in setOf("black", "coral", "red")) MMColor.beltBarRed else MMColor.beltBarBlack
    Column(modifier, verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
        Row(
            Modifier.width(120.dp).height(12.dp).clip(RoundedCornerShape(3.dp))
                .border(1.dp, MMColor.ink900.copy(alpha = 0.12f), RoundedCornerShape(3.dp)),
        ) {
            Box(Modifier.weight(1f).fillMaxHeight().background(belt))
            Row(
                Modifier.width(34.dp).fillMaxHeight().background(bar).padding(horizontal = 3.dp),
                horizontalArrangement = Arrangement.spacedBy(2.dp, Alignment.End),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                repeat(stripes.coerceIn(0, 4)) { Box(Modifier.width(2.dp).fillMaxHeight().background(MMColor.beltStripe)) }
            }
        }
        if (showLabel) Text(
            "${rank.replaceFirstChar { it.uppercase() }} belt · $stripes ${if (stripes == 1) "stripe" else "stripes"}",
            style = MaterialTheme.typography.bodySmall,
            color = MMColor.textSecondary,
        )
    }
}
@Composable fun MMStreak(weeks: List<Boolean>, current: Int, best: Int) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(if (current > 0) "$current weeks together" else "Pick it back up · best $best weeks", style = MaterialTheme.typography.titleMedium)
        Row(Modifier.semantics { contentDescription = "Weekly friendship streak: $current weeks, best $best" }, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            weeks.forEach { done ->
                Box(Modifier.weight(1f).height(22.dp).clip(RoundedCornerShape(6.dp)).background(if (done) MMColor.mint500 else MMColor.paper3), contentAlignment = Alignment.Center) {
                    if (done) Box(Modifier.width(4.dp).height(16.dp).background(MMColor.white))
                }
            }
        }
    }
}
