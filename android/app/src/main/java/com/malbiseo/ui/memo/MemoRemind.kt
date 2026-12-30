package com.malbiseo.ui.memo

import android.app.DatePickerDialog
import android.app.TimePickerDialog
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.malbiseo.data.Memo
import com.malbiseo.reminder.MemoReminder
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

private fun LocalDateTime.ms() = atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()

/** 빠른 시간 버튼: 30분 뒤 · 오늘 저녁 8시(지나면 빠짐) · 내일 아침 7시 */
fun memoQuickTimes(now: LocalDateTime = LocalDateTime.now()): List<Pair<String, Long>> {
    val out = mutableListOf("30분 뒤" to now.plusMinutes(30).withSecond(0).withNano(0).ms())
    val eve = LocalDate.now().atTime(20, 0)
    if (eve.isAfter(now.plusMinutes(30))) out += "오늘 저녁 8시" to eve.ms()
    out += "내일 아침 7시" to LocalDate.now().plusDays(1).atTime(7, 0).ms()
    return out
}

/** 메모 쓰기 화면의 🔔 알림 칸: 켜고 끄기, 빠른 버튼, 날짜·시간 직접 고르기 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MemoRemindEditor(remindAt: Long?, onChange: (Long?) -> Unit) {
    val context = LocalContext.current
    val on = remindAt != null
    val quick = memoQuickTimes()

    fun pick() {
        val base = Instant.ofEpochMilli(remindAt ?: quick.last().second).atZone(ZoneId.systemDefault()).toLocalDateTime()
        DatePickerDialog(context, { _, y, m, d ->
            TimePickerDialog(context, { _, h, min ->
                onChange(LocalDateTime.of(LocalDate.of(y, m + 1, d), LocalTime.of(h, min)).ms())
            }, base.hour, base.minute, false).show()
        }, base.year, base.monthValue - 1, base.dayOfMonth).apply {
            datePicker.minDate = System.currentTimeMillis() - 1000
        }.show()
    }

    Text("알림", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
    Spacer(Modifier.height(6.dp))
    OutlinedCard(
        shape = RoundedCornerShape(16.dp),
        border = BorderStroke(if (on) 2.dp else 1.dp, if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("🔔 알림 받기", fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                Switch(checked = on, onCheckedChange = { onChange(if (it) quick.last().second else null) })
            }
            if (on) {
                Spacer(Modifier.height(8.dp))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    quick.forEach { (label, at) ->
                        FilterChip(selected = remindAt == at, onClick = { onChange(at) }, label = { Text(label) })
                    }
                    FilterChip(selected = false, onClick = { pick() }, label = { Text("직접 선택") })
                }
                Spacer(Modifier.height(8.dp))
                val past = (remindAt ?: 0) <= System.currentTimeMillis()
                Surface(
                    color = MaterialTheme.colorScheme.primaryContainer,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth().clickable { pick() },
                ) {
                    Row(Modifier.padding(horizontal = 12.dp, vertical = 10.dp)) {
                        Text(
                            MemoReminder.label(remindAt!!) + if (past) " (지난 시간)" else "",
                            fontWeight = FontWeight.Bold,
                            color = if (past) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onPrimaryContainer,
                            modifier = Modifier.weight(1f),
                        )
                        Text("변경 ›", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
    }
}

/** 메모 카드의 🔔 시간 표시 (지난 알림은 흐리게 "알림 완료") */
@Composable
fun MemoBell(at: Long) {
    val done = at <= System.currentTimeMillis()
    Text(
        if (done) "✓ 알림 완료 · ${MemoReminder.label(at)}" else "🔔 ${MemoReminder.label(at)}",
        style = MaterialTheme.typography.labelMedium,
        fontWeight = FontWeight.Bold,
        color = if (done) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.primary,
        modifier = Modifier
            .background(
                if (done) MaterialTheme.colorScheme.surfaceVariant else MaterialTheme.colorScheme.primaryContainer,
                RoundedCornerShape(50),
            )
            .padding(horizontal = 9.dp, vertical = 4.dp),
    )
}

/** 메모 목록 맨 위: 다가오는 알림 묶음 */
@Composable
fun UpcomingMemoReminders(list: List<Memo>, onOpen: (Long) -> Unit) {
    Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(16.dp), modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(12.dp)) {
            Text("🔔 다가오는 알림 ${list.size}개", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onPrimaryContainer)
            list.take(5).forEach { m ->
                Spacer(Modifier.height(6.dp))
                Surface(
                    color = MaterialTheme.colorScheme.surface,
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth().clickable { onOpen(m.id) },
                ) {
                    Row(Modifier.padding(horizontal = 11.dp, vertical = 9.dp)) {
                        Text(
                            MemoReminder.split(m.text).first,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            modifier = Modifier.weight(1f),
                        )
                        Text(MemoReminder.label(m.remindAt ?: 0), color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
    }
}
