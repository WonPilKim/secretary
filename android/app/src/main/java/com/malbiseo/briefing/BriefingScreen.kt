package com.malbiseo.briefing

import android.app.TimePickerDialog
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.malbiseo.app
import com.malbiseo.ui.auth.LocalUserData
import com.malbiseo.ui.common.AppCard
import com.malbiseo.ui.common.ScreenHeader
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

private val Up = Color(0xFFE0313B)
private val Down = Color(0xFF1D63D8)

/** 아침 브리핑 화면: 열면 바로 소리로 읽고, 읽는 내용을 카드로도 보여 준다 */
@Composable
fun BriefingScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val data = LocalUserData.current
    val speaker = context.app().speaker
    var content by remember { mutableStateOf<Briefing.Content?>(null) }

    LaunchedEffect(Unit) {
        val c = Briefing.build(context, data)
        content = c
        speaker.speak(c.speech)
    }
    DisposableEffect(Unit) { onDispose { speaker.stop() } }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader("아침 브리핑", onBack = { speaker.stop(); onBack() })
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            val today = LocalDate.now()
            Column(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp))
                    .background(Brush.linearGradient(listOf(Color(0xFF4F46E5), Color(0xFF7C6CF0))))
                    .padding(16.dp),
            ) {
                Text(
                    "${today.monthValue}월 ${today.dayOfMonth}일 (${today.dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.KOREAN)})",
                    color = Color.White.copy(alpha = 0.9f), style = MaterialTheme.typography.bodyMedium,
                )
                Text("좋은 아침이에요 ☀️", color = Color.White, fontWeight = FontWeight.Black, fontSize = 22.sp)
                Spacer(Modifier.height(10.dp))
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Color.White.copy(alpha = 0.18f))
                        .clickable(enabled = content != null) {
                            if (speaker.speaking) speaker.stop() else content?.let { speaker.speak(it.speech) }
                        }
                        .padding(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(Modifier.size(36.dp).clip(CircleShape).background(Color.White), contentAlignment = Alignment.Center) {
                        Text(if (speaker.speaking) "❚❚" else "▶", color = Color(0xFF4F46E5), fontWeight = FontWeight.Black)
                    }
                    Spacer(Modifier.size(10.dp))
                    Text(
                        when { content == null -> "준비 중"; speaker.speaking -> "읽는 중이에요"; else -> "다시 듣기" },
                        color = Color.White, fontWeight = FontWeight.Bold,
                    )
                }
            }

            val c = content
            if (c == null) {
                Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            } else {
                c.weather?.let { w ->
                    Card("날씨 · ${w.region}") {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                when { w.rainHour != null -> if (w.rainKind == "눈") "🌨️" else "🌧️"; w.sky == "맑음" -> "☀️"; w.sky == "흐림" -> "☁️"; else -> "⛅" },
                                fontSize = 36.sp,
                            )
                            Spacer(Modifier.size(12.dp))
                            Column {
                                Text(
                                    "${w.min?.roundToInt()?.let { "$it°" } ?: "-"} / ${w.max?.roundToInt()?.let { "$it°" } ?: "-"}",
                                    fontWeight = FontWeight.Black, fontSize = 22.sp,
                                )
                                Text(
                                    "${w.sky} · 강수 확률 ${w.pop}%" + (w.rainHour?.let { " · ${it}시쯤 ${w.rainKind}" } ?: ""),
                                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                    }
                } ?: c.weatherNote?.let { Card("날씨") { Note(it) } }

                if (c.indices.isNotEmpty()) {
                    Card("증시 · ${Briefing.dateLabel(c.indices.first().date)} 종가") {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            c.indices.forEach { i ->
                                Surface(
                                    color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f),
                                    shape = RoundedCornerShape(12.dp), modifier = Modifier.weight(1f),
                                ) {
                                    Column(Modifier.padding(10.dp)) {
                                        Text(i.name, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        Text(Briefing.number(i.close), fontWeight = FontWeight.Black, fontSize = 18.sp)
                                        Text(
                                            "${if (i.change >= 0) "▲" else "▼"} ${Briefing.number(abs(i.change))} " +
                                                "(${if (i.change >= 0) "+" else "-"}${String.format(Locale.US, "%.1f", abs(i.rate))}%)",
                                            color = if (i.change >= 0) Up else Down, fontWeight = FontWeight.Bold,
                                            style = MaterialTheme.typography.labelMedium,
                                        )
                                    }
                                }
                            }
                        }
                    }
                } else {
                    c.marketNote?.let { Card("증시") { Note(it) } }
                }

                Card("오늘") {
                    if (c.lines.isEmpty()) Text("오늘은 일정이 없어요.")
                    c.lines.forEach { Text(it, modifier = Modifier.padding(vertical = 2.dp)) }
                }
                Text(
                    "증시: 한국은행 경제통계시스템 (지난 거래일 종가) · 날씨: 기상청 · 투자 조언이 아니에요",
                    style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.outline,
                )
            }
            Spacer(Modifier.height(20.dp))
        }
    }
}

@Composable
private fun Card(title: String, body: @Composable () -> Unit) {
    AppCard(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(13.dp)) {
            Text(title, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Black, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(6.dp))
            body()
        }
    }
}

@Composable
private fun Note(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

/** 설정 화면의 "아침 브리핑" 묶음 */
@Composable
fun BriefingSettings(onListen: () -> Unit) {
    val context = LocalContext.current
    var on by remember { mutableStateOf(Briefing.enabled(context)) }
    var minute by remember { mutableStateOf(Briefing.minute(context)) }
    var region by remember { mutableStateOf(Briefing.regionName(context)) }
    var weather by remember { mutableStateOf(Briefing.weatherOn(context)) }
    var market by remember { mutableStateOf(Briefing.marketOn(context)) }
    var pickRegion by remember { mutableStateOf(false) }

    fun label(m: Int): String {
        val h = m / 60
        return "${if (h < 12) "오전" else "오후"} ${if (h % 12 == 0) 12 else h % 12}:${"%02d".format(m % 60)} · 매일"
    }

    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("아침 브리핑", style = MaterialTheme.typography.titleMedium)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("매일 아침 브리핑")
                Note("정한 시간에 알림이 오고, 누르면 날씨·증시·오늘 일정을 소리로 읽어 드려요.")
            }
            Switch(checked = on, onCheckedChange = {
                on = it
                Briefing.set(context, "on", it)
                Briefing.schedule(context)
            })
        }
        if (on) {
            Row(
                Modifier.fillMaxWidth().clickable {
                    TimePickerDialog(context, { _, h, m ->
                        minute = h * 60 + m
                        Briefing.set(context, "minute", minute)
                        Briefing.schedule(context)
                    }, minute / 60, minute % 60, false).show()
                }.padding(vertical = 10.dp),
            ) {
                Text("시간", Modifier.weight(1f))
                Text(label(minute), color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold)
            }
            Row(Modifier.fillMaxWidth().clickable { pickRegion = true }.padding(vertical = 10.dp)) {
                Text("날씨 지역", Modifier.weight(1f))
                Text("$region ›", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("날씨", Modifier.weight(1f))
                Switch(checked = weather, onCheckedChange = { weather = it; Briefing.set(context, "weather", it) })
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("증시 (코스피·코스닥)", Modifier.weight(1f))
                Switch(checked = market, onCheckedChange = { market = it; Briefing.set(context, "market", it) })
            }
            Note("삼성 \"모드 및 루틴\"에서 \"알람을 해제하면\" → 말비서 열기를 연결하면 알람을 끄고 바로 들을 수 있어요.")
        }
        TextButton(onClick = onListen) { Text("🔊 지금 들어 보기") }
    }

    if (pickRegion) {
        AlertDialog(
            onDismissRequest = { pickRegion = false },
            title = { Text("날씨 지역") },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    Briefing.regions.forEach { r ->
                        Text(
                            r.name + if (r.name == region) "  ✓" else "",
                            fontWeight = if (r.name == region) FontWeight.Bold else FontWeight.Normal,
                            modifier = Modifier.fillMaxWidth().clickable {
                                region = r.name
                                Briefing.set(context, "region", r.name)
                                pickRegion = false
                            }.padding(vertical = 10.dp),
                        )
                    }
                }
            },
            confirmButton = { TextButton(onClick = { pickRegion = false }) { Text("닫기") } },
        )
    }
}
