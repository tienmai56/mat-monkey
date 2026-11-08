package com.tienmai.matmonkey.design

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** Direct port of MMMonkey.draw; the brand Silverback remains the supplied SVG. */
@Composable fun MMMonkey(code: String, size: Dp = 20.dp, extras: String = "") {
    val parts = code.split('.')
    if (parts.size != 3) return
    val mood = parts[0]; val hair = parts[2]
    val fur = when (parts[1]) {
        "ink-900" -> MMColor.ink900; "ink-700" -> MMColor.ink700; "ink-500" -> MMColor.ink500
        "coral-700" -> MMColor.coral700; "sky-700" -> MMColor.sky700; "plum-700" -> MMColor.plum700; "mint-700" -> MMColor.mint700
        else -> return
    }
    Canvas(Modifier.size(size)) {
        scale(this.size.width/200f, this.size.height/200f, Offset.Zero) {
            fun circle(x: Float, y: Float, r: Float, face: Boolean = false) = drawCircle(if (face) MMColor.white else fur, r, Offset(x,y))
            fun line(x1: Float, y1: Float, x2: Float, y2: Float) = drawLine(fur, Offset(x1,y1), Offset(x2,y2), 7f, StrokeCap.Round)
            fun curve(x: Float, y: Float, cx: Float, cy: Float, ex: Float, ey: Float) { drawPath(Path().apply { moveTo(x,y); quadraticTo(cx,cy,ex,ey) }, fur, style = Stroke(7f, cap = StrokeCap.Round)) }
            when (hair) {
                "tuft" -> drawPath(Path().apply { moveTo(94f,44f); cubicTo(96f,26f,114f,16f,132f,23f); cubicTo(118f,25f,110f,32f,110f,44f); close() }, fur)
                "mohawk" -> drawPath(Path().apply { moveTo(82f,46f); lineTo(88f,24f); lineTo(97f,40f); lineTo(102f,18f); lineTo(109f,40f); lineTo(118f,24f); lineTo(122f,46f); close() }, fur)
                "topknot" -> circle(100f,30f,15f)
                "curls" -> { circle(70f,54f,16f); circle(88f,42f,17f); circle(112f,42f,17f); circle(130f,54f,16f) }
            }
            circle(36f,100f,23f); circle(164f,100f,23f); circle(31f,100f,10f,true); circle(169f,100f,10f,true)
            circle(100f,100f,62f); circle(82f,96f,25f,true); circle(118f,96f,25f,true)
            drawOval(MMColor.white, Offset(64f,96f), Size(72f,56f))
            if (hair == "fringe") drawPath(Path().apply { moveTo(56f,82f); quadraticTo(80f,68f,100f,86f); quadraticTo(120f,68f,144f,82f); lineTo(144f,60f); lineTo(56f,60f); close() },fur)
            if (mood !in setOf("grin", "tired")) { val dx = if (mood == "side") 5f else 0f; circle(84f+dx,98f,7f); circle(116f+dx,98f,7f) }
            when (mood) {
                "happy" -> curve(86f,128f,100f,138f,114f,128f)
                "grin" -> { curve(76f,100f,84f,90f,92f,100f); curve(108f,100f,116f,90f,124f,100f); curve(80f,124f,100f,146f,120f,124f) }
                "focused" -> { line(73f,84f,92f,89f); line(127f,84f,108f,89f); line(88f,132f,112f,132f) }
                "tired" -> { line(76f,99f,92f,99f); line(108f,99f,124f,99f); curve(88f,135f,100f,128f,112f,135f) }
                "side" -> line(88f,133f,112f,129f)
                "tapped" -> drawOval(fur, Offset(93f,116f), Size(14f,16f), style = Stroke(7f))
            }
            val gear = extras.split('.')
            val accent = if (parts[1] == "coral-700") MMColor.ink900 else MMColor.coral500
            fun gearLine(x: Float, y: Float, ex: Float, ey: Float, width: Float = 7f) = drawLine(accent, Offset(x, y), Offset(ex, ey), width, StrokeCap.Round)
            fun gearCurve(x: Float, y: Float, cx: Float, cy: Float, ex: Float, ey: Float, width: Float = 7f) = drawPath(Path().apply { moveTo(x, y); quadraticTo(cx, cy, ex, ey) }, accent, style = Stroke(width, cap = StrokeCap.Round))
            fun path(vararg coords: Float) = Path().apply { moveTo(coords[0], coords[1]); for (i in 2 until coords.size step 2) lineTo(coords[i], coords[i + 1]); close() }
            val eyes = gear.getOrNull(1)
            if (eyes == "luchador") {
                val mask = Path().apply {
                    fillType = androidx.compose.ui.graphics.PathFillType.EvenOdd
                    addOval(androidx.compose.ui.geometry.Rect(38f, 38f, 162f, 162f))
                    addOval(androidx.compose.ui.geometry.Rect(65f, 79f, 99f, 113f))
                    addOval(androidx.compose.ui.geometry.Rect(101f, 79f, 135f, 113f))
                    addOval(androidx.compose.ui.geometry.Rect(76f, 112f, 124f, 142f))
                }
                drawPath(mask, accent)
                drawPath(path(100f,44f,108f,61f,100f,76f,92f,61f), MMColor.white)
            }
            when (gear.getOrNull(0)) {
                "earguards" -> {
                    drawArc(accent, 194f, 152f, false, Offset(42f,42f), Size(116f,116f), style = Stroke(9f))
                    drawArc(accent, 18f, 144f, false, Offset(42f,42f), Size(116f,116f), style = Stroke(7f))
                    for (x in listOf(36f,164f)) { drawCircle(accent, 19f, Offset(x,100f)); for (y in listOf(92f,100f,108f)) drawCircle(MMColor.white,3f,Offset(x,y)) }
                }
                "headband" -> { gearLine(150f,60f,174f,48f); gearLine(150f,63f,172f,74f); gearCurve(50f,62f,100f,38f,150f,62f,13f) }
            }
            if (gear.getOrNull(2) == "mouthguard") {
                drawOval(MMColor.white, Offset(72f,114f), Size(56f,28f))
                val grin = Path().apply { moveTo(78f,120f); quadraticTo(100f,152f,122f,120f); close() }
                drawPath(grin, fur); drawPath(grin, fur, style = Stroke(4f))
                drawPath(Path().apply { moveTo(83f,123f); quadraticTo(100f,131f,117f,123f); lineTo(115f,129f); quadraticTo(100f,136f,85f,129f); close() }, accent)
            }
            when (eyes) {
                "specs", "goggles" -> {
                    val color = if (eyes == "specs") fur else accent
                    for (x in listOf(83f,117f)) drawCircle(color, if (eyes == "specs") 15f else 16f, Offset(x,97f), style = Stroke(if (eyes == "specs") 6f else 7f))
                    if (eyes == "goggles") { gearLine(40f,97f,68f,97f,10f); gearLine(132f,97f,160f,97f,10f) }
                    else curve(97f,94f,100f,90f,103f,94f)
                }
                "shades" -> {
                    drawRect(fur, Offset(64f,86f), Size(72f,6f))
                    for (x in listOf(66f,102f)) {
                        drawPath(Path().apply { moveTo(x,88f); lineTo(x+32f,88f); lineTo(x+32f,98f); quadraticTo(x+32f,114f,x+16f,114f); quadraticTo(x,114f,x,98f); close() },fur)
                        drawLine(MMColor.white, Offset(x+6f,98f), Offset(x+13f,92f),3f,StrokeCap.Round)
                    }
                }
                "bandit" -> {
                    drawPath(path(146f,90f,174f,78f,170f,96f),accent); drawPath(path(146f,98f,172f,104f,162f,116f),accent)
                    drawPath(Path().apply {
                        fillType = androidx.compose.ui.graphics.PathFillType.EvenOdd
                        moveTo(52f,86f); quadraticTo(100f,72f,148f,86f); lineTo(150f,106f); quadraticTo(100f,118f,50f,106f); close()
                        for (x in listOf(84f,116f)) addOval(androidx.compose.ui.geometry.Rect(x-11f,87f,x+11f,109f))
                    },accent)
                }
                "sleep" -> {
                    drawPath(Path().apply { moveTo(40f,90f); quadraticTo(100f,70f,160f,90f); lineTo(160f,106f); quadraticTo(100f,120f,40f,106f); close() },accent)
                    for (x in listOf(72f,108f)) drawPath(Path().apply { moveTo(x,98f); quadraticTo(x+10f,106f,x+20f,98f) },MMColor.white,style=Stroke(5f,cap=StrokeCap.Round))
                    drawPath(Path().apply { moveTo(148f,22f); lineTo(162f,22f); lineTo(148f,36f); lineTo(162f,36f) },fur,style=Stroke(5f,cap=StrokeCap.Round))
                }
            }
        }
    }
}
