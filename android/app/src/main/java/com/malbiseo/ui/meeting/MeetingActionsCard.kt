package com.malbiseo.ui.meeting

import android.app.DatePickerDialog
import android.app.TimePickerDialog
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.malbiseo.data.Meeting
import com.malbiseo.data.MeetingAction
import com.malbiseo.data.Memo
import com.malbiseo.data.Schedule
import com.malbiseo.data.UserData
import com.malbiseo.reminder.MemoReminder
import com.malbiseo.reminder.ReminderScheduler
import com.malbiseo.ui.common.formatDate
import com.malbiseo.ui.common.formatTime
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

private fun icon(kind: String) = when (kind) { "schedule" -> "📅"; "remind" -> "🔔"; else -> "📝" }

private fun whenText(a: MeetingAction): String = when {
    a.at <= 0 -> ""
    a.kind == "remind" -> {
        val d = Instant.ofEpochMilli(a.at).atZone(ZoneId.systemDefault()).toLocalDate()
        "${formatDate(d)}까지 · 그날 ${formatTime(a.at)} 알림"
    }
    else -> MemoReminder.label(a.at)
}

private fun buttonLabel(kind: String) = when (kind) { "schedule" -> "일정에 추가"; "remind" -> "메모 알림 걸기"; else -> "메모로 저장" }

private fun doneLabel(a: MeetingAction) = when (a.kind) {
    "schedule" -> "✓ 일정에 추가됨 · ${MemoReminder.label(a.at)}"
    "remind" -> "✓ 알림 · ${MemoReminder.label(a.at)}"
    else -> "✓ 메모에 저장됨"
}

/** 회의록 상세의 "✨ 찾은 할 일" 카드: 항목마다 [일정에 추가]/[메모 알림 걸기]/[메모로 저장] · [빼기] */
@Composable
fun MeetingActionsCard(m: Meeting, data: UserData, onRefind: () -> Unit) {
    val context = LocalContext.current
    val list = m.actions.orEmpty()
    val shown = list.filter { it.status != "removed" }
    var confirm by remember { mutableStateOf<MeetingAction?>(null) }

    fun save(updated: MeetingAction) {
        data.meetings.setActions(m.id, list.map { if (it.id == updated.id) updated else it })
    }

    OutlinedCard(
        shape = RoundedCornerShape(18.dp),
        border = BorderStroke(1.5.dp, MaterialTheme.colorScheme.primary.copy(alpha = 0.35f)),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "✨ 회의에서 찾은 할 일" + if (shown.isNotEmpty()) " ${shown.size}개" else "",
                    fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary, modifier = Modifier.weight(1f),
                )
                TextButton(onClick = onRefind) { Text("다시 찾기") }
            }
            Text(
                if (shown.isEmpty()) "회의 내용에서 할 일이나 다음 일정을 찾지 못했어요. 녹취록을 고친 뒤 다시 찾아 보세요."
                else "회의 내용에서 찾았어요. 맞는 것만 추가하세요.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            shown.forEach { a ->
                Spacer(Modifier.height(8.dp))
                Surface(color = MaterialTheme.colorScheme.surface, shape = RoundedCornerShape(12.dp), modifier = Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(11.dp)) {
                        Text("${icon(a.kind)} ${a.title}", fontWeight = FontWeight.Bold)
                        if (a.status != "added") {
                            whenText(a).takeIf { it.isNotEmpty() }?.let {
                                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            if (a.quote.isNotBlank()) {
                                Text(
                                    "\"${a.quote}\"", style = MaterialTheme.typography.bodySmall, fontStyle = FontStyle.Italic,
                                    color = MaterialTheme.colorScheme.outline, maxLines = 2,
                                )
                            }
                        }
                        Spacer(Modifier.height(6.dp))
                        if (a.status == "added") {
                            Text(doneLabel(a), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                        } else {
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Button(onClick = { confirm = a }) { Text(buttonLabel(a.kind)) }
                                AssistChip(onClick = { save(a.copy(status = "removed")) }, label = { Text("빼기") })
                            }
                        }
                    }
                }
            }
        }
    }

    confirm?.let { a ->
        ActionConfirmDialog(
            action = a,
            onDismiss = { confirm = null },
            onConfirm = { title, at ->
                confirm = null
                val note = "${m.title.ifBlank { "회의" }}에서" + if (a.quote.isNotBlank()) " · \"${a.quote}\"" else ""
                when (a.kind) {
                    "schedule" -> {
                        val s = Schedule(title = title, note = note.take(200), startAt = at)
                        ReminderScheduler.schedule(context, s.copy(id = data.schedules.insert(s)))
                    }
                    "remind" -> {
                        val memo = Memo(text = "$title\n($note)", remindAt = at)
                        MemoReminder.schedule(context, memo.copy(id = data.memos.insert(memo)))
                    }
                    else -> data.memos.insert(Memo(text = "$title\n($note)"))
                }
                save(a.copy(title = title, at = if (a.kind == "memo") 0L else at, status = "added"))
            },
        )
    }
}

/** 추가 전 확인: 제목·날짜·시간을 고칠 수 있다 */
@Composable
private fun ActionConfirmDialog(action: MeetingAction, onDismiss: () -> Unit, onConfirm: (String, Long) -> Unit) {
    val context = LocalContext.current
    var title by remember { mutableStateOf(action.title) }
    var at by remember {
        mutableStateOf(
            if (action.at > 0) action.at
            else LocalDate.now().plusDays(1).atTime(9, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli(),
        )
    }
    val needsTime = action.kind != "memo"

    fun pick() {
        val base = Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).toLocalDateTime()
        DatePickerDialog(context, { _, y, mo, d ->
            TimePickerDialog(context, { _, h, min ->
                at = LocalDateTime.of(LocalDate.of(y, mo + 1, d), LocalTime.of(h, min)).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
            }, base.hour, base.minute, false).show()
        }, base.year, base.monthValue - 1, base.dayOfMonth).show()
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(when (action.kind) { "schedule" -> "일정에 추가할까요?"; "remind" -> "메모 알림을 걸까요?"; else -> "메모로 저장할까요?" }) },
        text = {
            Column {
                Text("회의에서 찾은 내용이에요. 틀린 곳은 고쳐 주세요.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(10.dp))
                OutlinedTextField(value = title, onValueChange = { title = it }, label = { Text("제목") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                if (needsTime) {
                    Spacer(Modifier.height(10.dp))
                    Surface(
                        color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth().clickable { pick() },
                    ) {
                        Row(Modifier.padding(horizontal = 12.dp, vertical = 12.dp)) {
                            Text(
                                (if (action.kind == "schedule") "날짜 · 시간  " else "알림  ") + MemoReminder.label(at),
                                fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f),
                            )
                            Text("변경 ›", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold)
                        }
                    }
                    if (action.kind == "schedule") {
                        Text("10분 전에 알려 드려요.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 6.dp))
                    }
                }
            }
        },
        confirmButton = {
            TextButton(
                onClick = { onConfirm(title.trim().ifEmpty { action.title }, at) },
                enabled = !needsTime || at > System.currentTimeMillis(),
            ) { Text(when (action.kind) { "schedule" -> "일정에 추가"; "remind" -> "알림 걸기"; else -> "저장" }) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("취소") } },
    )
}
