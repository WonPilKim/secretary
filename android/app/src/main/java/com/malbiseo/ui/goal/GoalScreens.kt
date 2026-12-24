package com.malbiseo.ui.goal

import android.app.DatePickerDialog
import android.app.TimePickerDialog
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.malbiseo.data.Goal
import com.malbiseo.data.GoalEntry
import com.malbiseo.data.GoalLog
import com.malbiseo.reminder.GoalReminder
import com.malbiseo.ui.auth.LocalUserData
import com.malbiseo.ui.common.AppCard
import com.malbiseo.ui.common.ConfirmDialog
import com.malbiseo.ui.common.EmptyState
import com.malbiseo.ui.common.Pill
import com.malbiseo.ui.common.ScreenHeader
import com.malbiseo.ui.common.formatDate
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.util.Locale

// ───────────────────────── 목록 ─────────────────────────

@Composable
fun GoalListScreen(onOpen: (Long) -> Unit, onAdd: () -> Unit, onEdit: (Long) -> Unit) {
    val context = LocalContext.current
    val repo = LocalUserData.current.goals
    val scope = rememberCoroutineScope()
    var goalToDelete by remember { mutableStateOf<Goal?>(null) }
    val goals by remember { repo.all() }.collectAsState(initial = null)
    val logs by remember { repo.allLogs() }.collectAsState(initial = emptyList())
    var recordFor by remember { mutableStateOf<Goal?>(null) }

    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize()) {
            ScreenHeader("목표", subtitle = "매일 조금씩, 꾸준히")
            val list = goals
            when {
                list == null -> Unit
                list.isEmpty() -> EmptyState(
                    Icons.Filled.Flag,
                    "아직 목표가 없어요",
                    "아래 + 버튼으로 목표를 만들어 보세요.\n예: 2년 안에 1억 모으기, 체중 65kg, 매일 운동하기",
                )
                else -> LazyColumn(
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 96.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    items(list, key = { it.id }) { g ->
                        val p = GoalLogic.progress(g, logs)
                        val todayLog = logs.firstOrNull { it.goalId == g.id && it.date == GoalLogic.today() }
                        GoalCard(
                            goal = g,
                            progress = p,
                            logs = logs,
                            onClick = { onOpen(g.id) },
                            onEdit = { onEdit(g.id) },
                            onDelete = { goalToDelete = g },
                            onQuick = {
                                if (g.isHabit) GoalRecorder.setHabit(context, repo, g, todayLog, done = !p.loggedToday)
                                else recordFor = g
                            },
                        )
                    }
                    item {
                        Text(
                            "🎤 비서에게 \"오늘 5만 원 저축했어\", \"병원비로 3만 원 뺐어\", \"운동했어\", \"몸무게 72키로\"처럼 말해도 기록돼요.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(4.dp),
                        )
                    }
                }
            }
        }
        FloatingActionButton(
            onClick = onAdd,
            modifier = Modifier.align(Alignment.BottomEnd).padding(20.dp),
        ) { Icon(Icons.Filled.Add, contentDescription = "목표 추가") }
    }

    goalToDelete?.let { g ->
        ConfirmDialog(
            title = "목표 삭제",
            text = "\"${g.title}\" 목표와 지금까지의 기록을 모두 지울까요?",
            onConfirm = {
                goalToDelete = null
                scope.launch {
                    GoalReminder.cancel(context, g.id)
                    repo.delete(g)
                }
            },
            onDismiss = { goalToDelete = null },
        )
    }

    recordFor?.takeIf { GoalLogic.isLedger(it) }?.let { g ->
        EntryDialog(
            goal = g,
            outgoing = false,
            onDismiss = { recordFor = null },
            onSave = { date, amount, note ->
                val existing = logs.firstOrNull { it.goalId == g.id && it.date == date }
                GoalRecorder.addEntry(context, repo, g, existing, date, amount, note)
                recordFor = null
            },
        )
    }

    recordFor?.takeIf { !GoalLogic.isLedger(it) }?.let { g ->
        val todayLog = logs.firstOrNull { it.goalId == g.id && it.date == GoalLogic.today() }
        NumberRecordDialog(
            goal = g,
            todayLog = todayLog,
            onDismiss = { recordFor = null },
            onSave = { v, note ->
                GoalRecorder.recordNumber(context, repo, g, todayLog, v, note)
                recordFor = null
            },
        )
    }
}

@Composable
private fun GoalCard(
    goal: Goal,
    progress: GoalLogic.Progress,
    logs: List<GoalLog>,
    onClick: () -> Unit,
    onEdit: () -> Unit,
    onDelete: () -> Unit,
    onQuick: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    var menu by remember { mutableStateOf(false) }
    AppCard(modifier = Modifier.fillMaxWidth(), onClick = onClick) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(goal.title, style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f), maxLines = 2)
                GoalLogic.dDay(goal)?.let { Pill(it) }
                Box {
                    IconButton(onClick = { menu = true }, modifier = Modifier.size(36.dp)) {
                        Icon(Icons.Filled.MoreVert, contentDescription = "목표 메뉴", tint = colors.onSurfaceVariant)
                    }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        DropdownMenuItem(
                            text = { Text("수정") },
                            leadingIcon = { Icon(Icons.Filled.Edit, contentDescription = null) },
                            onClick = { menu = false; onEdit() },
                        )
                        DropdownMenuItem(
                            text = { Text("삭제", color = colors.error) },
                            leadingIcon = { Icon(Icons.Filled.Delete, contentDescription = null, tint = colors.error) },
                            onClick = { menu = false; onDelete() },
                        )
                    }
                }
            }
            if (!goal.isHabit || goal.target > 0) ProgressBar(progress.ratio)
            if (goal.isHabit) WeekDots(goal, logs)
            Text(GoalLogic.summary(goal, progress), style = MaterialTheme.typography.bodyMedium, color = colors.onSurfaceVariant)
            val pace = GoalLogic.pace(goal, progress)
            if (pace != null) {
                Text("💡 $pace", style = MaterialTheme.typography.bodySmall, color = colors.primary)
            } else if (GoalLogic.needsDeadline(goal)) {
                Text("기한을 정하면 하루에 얼마씩 하면 되는지 알려 드려요 (⋮ → 수정)",
                    style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (progress.loggedToday) "✓ 오늘 기록했어요" else "오늘 아직 기록 안 했어요",
                    style = MaterialTheme.typography.labelLarge,
                    color = if (progress.loggedToday) colors.primary else colors.onSurfaceVariant,
                    modifier = Modifier.weight(1f),
                )
                FilledTonalButton(onClick = onQuick) {
                    Text(
                        when {
                            !goal.isHabit -> "기록"
                            progress.loggedToday -> "체크 취소"
                            else -> "오늘 했어요"
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun ProgressBar(ratio: Double) {
    LinearProgressIndicator(
        progress = { ratio.toFloat() },
        modifier = Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(50)),
        trackColor = MaterialTheme.colorScheme.surfaceVariant,
    )
}

/** 매일 체크 목표: 최근 7일 동그라미 (한 날은 채움) */
@Composable
private fun WeekDots(goal: Goal, logs: List<GoalLog>, days: Int = 7) {
    val done = logs.filter { it.goalId == goal.id && it.done }.map { it.date }.toSet()
    val today = LocalDate.now()
    val colors = MaterialTheme.colorScheme
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (i in days - 1 downTo 0) {
            val d = today.minusDays(i.toLong())
            val on = d.toString() in done
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Box(
                    Modifier.size(26.dp).clip(CircleShape)
                        .background(if (on) colors.primary else colors.surfaceVariant)
                        .semantics { contentDescription = "${formatDate(d)} ${if (on) "했어요" else "안 했어요"}" },
                    contentAlignment = Alignment.Center,
                ) {
                    if (on) Icon(Icons.Filled.Check, contentDescription = null, tint = colors.onPrimary, modifier = Modifier.size(16.dp))
                }
                Text(
                    d.format(DateTimeFormatter.ofPattern("E", Locale.KOREA)),
                    fontSize = 10.sp,
                    color = if (d == today) colors.primary else colors.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
private fun NumberRecordDialog(goal: Goal, todayLog: GoalLog?, onDismiss: () -> Unit, onSave: (Double, String) -> Unit) {
    var text by remember { mutableStateOf("") }
    var note by remember { mutableStateOf(todayLog?.note.orEmpty()) }
    var error by remember { mutableStateOf<String?>(null) }
    val parsed = GoalLogic.parseNumber(text)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(goal.title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                todayLog?.value?.let {
                    Text(
                        (if (goal.cumulative) "오늘 지금까지 +" else "오늘 기록: ") + GoalLogic.amount(it, goal.unit),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.primary,
                    )
                }
                AmountField(
                    text = text,
                    onText = { text = it; error = null },
                    label = numberLabel(goal),
                    unit = goal.unit,
                    placeholder = if (goal.unit == "원") "예: 50,000" else "예: 72.5",
                    error = error,
                )
                OutlinedTextField(
                    value = note,
                    onValueChange = { note = it },
                    label = { Text("한 줄 메모 (선택)") },
                    singleLine = true,
                )
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val v = parsed
                if (v == null) error = "숫자를 입력해 주세요." else onSave(v, note.trim())
            }) { Text("기록") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("취소") } },
    )
}

private fun numberLabel(goal: Goal): String = GoalLogic.todayLabel(goal)

/**
 * 숫자 입력칸: 원이면 천 단위 쉼표를 자동으로 넣고, 단위는 칸 오른쪽 끝에 붙인다.
 * 아래에 "= 3천2백5십만 원"처럼 한글로 읽은 값을 보여 준다.
 */
@Composable
private fun AmountField(
    text: String,
    onText: (String) -> Unit,
    label: String,
    unit: String,
    placeholder: String,
    modifier: Modifier = Modifier,
    error: String? = null,
) {
    val money = unit == "원"
    val parsed = GoalLogic.parseNumber(text)
    OutlinedTextField(
        value = TextFieldValue(text, TextRange(text.length)),
        onValueChange = { onText(if (money) GoalLogic.formatInput(it.text) else it.text) },
        label = { Text(label) },
        placeholder = { Text(placeholder) },
        suffix = { if (unit.isNotEmpty()) Text(unit) },
        singleLine = true,
        isError = error != null,
        supportingText = { Text(error ?: parsed?.let { "= ${GoalLogic.preview(it, unit)}" }.orEmpty()) },
        keyboardOptions = KeyboardOptions(keyboardType = if (money) KeyboardType.Number else KeyboardType.Decimal),
        modifier = modifier,
    )
}

// ───────────────────────── 상세 ─────────────────────────

@Composable
fun GoalDetailScreen(id: Long, onEdit: () -> Unit, onBack: () -> Unit) {
    val context = LocalContext.current
    val repo = LocalUserData.current.goals
    val scope = rememberCoroutineScope()
    var askDeleteGoal by remember { mutableStateOf(false) }
    val goal by remember(id) { repo.observe(id) }.collectAsState(initial = null)
    val allLogs by remember { repo.allLogs() }.collectAsState(initial = emptyList())
    var toDelete by remember { mutableStateOf<GoalLog?>(null) }
    var showPlan by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var entryOut by remember { mutableStateOf<Boolean?>(null) }
    var entryToDelete by remember { mutableStateOf<Pair<GoalLog, Int>?>(null) }
    var entryToEdit by remember { mutableStateOf<Pair<GoalLog, Int>?>(null) }

    val g = goal
    Column(Modifier.fillMaxSize().imePadding()) {
        ScreenHeader(g?.title ?: "목표", onBack = onBack) {
            // 수정 · 자세한 계획 · 삭제는 ⋯ 메뉴 하나에
            if (g != null) Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, contentDescription = "목표 메뉴") }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    DropdownMenuItem(
                        text = { Text("목표 수정") },
                        leadingIcon = { Icon(Icons.Filled.Edit, contentDescription = null) },
                        onClick = { menu = false; onEdit() },
                    )
                    if (!g.isHabit) DropdownMenuItem(
                        text = { Text("자세한 계획 보기") },
                        leadingIcon = { Icon(Icons.Filled.AutoAwesome, contentDescription = null) },
                        onClick = { menu = false; showPlan = true },
                    )
                    HorizontalDivider()
                    DropdownMenuItem(
                        text = { Text("목표 삭제", color = MINUS) },
                        leadingIcon = { Icon(Icons.Filled.Delete, contentDescription = null, tint = MINUS) },
                        onClick = { menu = false; askDeleteGoal = true },
                    )
                }
            }
        }
        if (g == null) return@Column
        val logs = allLogs.filter { it.goalId == g.id }.sortedByDescending { it.date }
        val p = GoalLogic.progress(g, allLogs)
        val todayLog = logs.firstOrNull { it.date == GoalLogic.today() }

        val ledger = GoalLogic.isLedger(g)
        if (ledger) {
            // 위: 핵심 숫자 · 아래: 은행 내역식 가계부 (요약/가계부 탭을 하나로) · 입금·출금 버튼은 아래 고정
            Box(Modifier.weight(1f)) {
                LedgerList(
                    g, logs,
                    header = { LedgerHero(g, allLogs, todayLog) },
                    onEdit = { log, i -> entryToEdit = log to i },
                    onDelete = { log, i -> entryToDelete = log to i },
                )
            }
            Row(
                Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.background)
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Button(onClick = { entryOut = false }, modifier = Modifier.weight(1f).height(50.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = PLUS)) { Text("+ ${GoalLogic.inLabel(g.unit)}", fontWeight = FontWeight.Bold) }
                OutlinedButton(onClick = { entryOut = true }, modifier = Modifier.weight(1f).height(50.dp)) {
                    Text("− ${GoalLogic.outLabel(g.unit)}", color = MINUS, fontWeight = FontWeight.Bold)
                }
            }
        } else Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            // 진행 상황
            AppCard(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    val big = if (g.isHabit && g.target <= 0) "🔥 ${p.streak}일 연속" else "${(p.ratio * 100).toInt()}%"
                    Text(big, fontSize = 34.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                    if (!g.isHabit || g.target > 0) ProgressBar(p.ratio)
                    GoalLogic.dailyBase(g)?.let { base ->
                        KeyValue("하루 기준", GoalLogic.amount(base, g.unit))
                        KeyValue("오늘까지 계획 (${GoalLogic.dayNumber(g)}일째)", GoalLogic.amount(GoalLogic.planned(g) ?: 0.0, g.unit))
                        KeyValue(if (g.unit == "원") "실제 모은 돈" else "실제 기록", GoalLogic.amount(p.current, g.unit),
                            MaterialTheme.colorScheme.primary)
                        GoalLogic.planText(g, p)?.let { Badge(it, good = !it.contains("뒤처져")) }
                    }
                    Text(GoalLogic.summary(g, p), style = MaterialTheme.typography.bodyMedium)
                    GoalLogic.remaining(g, p)?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.primary) }
                    GoalLogic.pace(g, p)?.let {
                        Text("💡 $it", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.primary)
                    }
                    val end = if (g.endEpochDay >= 0) "${formatDate(LocalDate.ofEpochDay(g.endEpochDay))}까지 · ${GoalLogic.dDay(g)}" else "기한 없음"
                    val remind = if (g.remindOn) " · 매일 ${timeLabel(g.remindMinute)} 알림" else ""
                    Text(end + remind, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }

            // 오늘 기록
            AppCard(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("오늘 기록", style = MaterialTheme.typography.titleMedium)
                    if (g.isHabit) HabitToday(todayLog, onSet = { done, note ->
                        GoalRecorder.setHabit(context, repo, g, todayLog, done, note)
                    })
                    else if (ledger) LedgerToday(g, todayLog, onIn = { entryOut = false }, onOut = { entryOut = true },
                        onEdit = { i -> todayLog?.let { entryToEdit = it to i } })
                    else NumberToday(g, todayLog, onSave = { v, note ->
                        GoalRecorder.recordNumber(context, repo, g, todayLog, v, note)
                    })
                }
            }

            if (g.isHabit) {
                Text("최근 4주", style = MaterialTheme.typography.titleMedium)
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    // 4줄 × 7일 (맨 아래 줄이 이번 주)
                    for (week in 3 downTo 0) WeekRow(g, allLogs, endDaysAgo = week * 7)
                }
            }

            if (!ledger) Text("기록", style = MaterialTheme.typography.titleMedium)
            if (!ledger && logs.isEmpty()) {
                Text("아직 기록이 없어요.", color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (!ledger) logs.take(60).forEach { log ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(formatDate(LocalDate.parse(log.date)), style = MaterialTheme.typography.labelLarge)
                        val v = when {
                            g.isHabit -> if (log.done) "✓ 했어요" else "안 했어요"
                            log.value == null -> ""
                            g.cumulative -> "+" + GoalLogic.amount(log.value, g.unit)
                            else -> GoalLogic.amount(log.value, g.unit)
                        }
                        Text(
                            listOf(v, log.note).filter { it.isNotBlank() }.joinToString(" · "),
                            style = MaterialTheme.typography.bodyMedium,
                        )
                    }
                    IconButton(onClick = { toDelete = log }) {
                        Icon(Icons.Filled.Delete, contentDescription = "${formatDate(LocalDate.parse(log.date))} 기록 삭제",
                            tint = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                HorizontalDivider()
            }
            Spacer(Modifier.height(24.dp))
        }
    }

    if (showPlan && g != null) {
        val p = GoalLogic.progress(g, allLogs)
        AlertDialog(
            onDismissRequest = { showPlan = false },
            title = { Text("자세한 계획") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    KeyValue("진행률", "${(p.ratio * 100).toInt()}%")
                    KeyValue(if (g.unit == "원") "모은 돈" else "지금까지", GoalLogic.amount(p.current, g.unit))
                    KeyValue("목표", GoalLogic.amount(g.target, g.unit))
                    GoalLogic.remaining(g, p)?.let { Text(it, style = MaterialTheme.typography.bodyMedium) }
                    GoalLogic.dailyBase(g)?.let { base ->
                        HorizontalDivider()
                        KeyValue("하루 기준", GoalLogic.amount(base, g.unit))
                        KeyValue("한 달 기준 (30일)", GoalLogic.amount(base * 30, g.unit))
                        KeyValue("오늘까지 계획 (${GoalLogic.dayNumber(g)}일째)", GoalLogic.amount(GoalLogic.planned(g) ?: 0.0, g.unit))
                        GoalLogic.planText(g, p)?.let { Text(it, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold) }
                        GoalLogic.pace(g, p)?.let { Text("💡 $it", style = MaterialTheme.typography.bodyMedium) }
                    }
                    HorizontalDivider()
                    KeyValue("시작", formatDate(LocalDate.ofEpochDay(GoalLogic.startDay(g))))
                    KeyValue("기한", if (g.endEpochDay >= 0) "${formatDate(LocalDate.ofEpochDay(g.endEpochDay))} · ${GoalLogic.dDay(g)}" else "기한 없음")
                    KeyValue("매일 알림", if (g.remindOn) timeLabel(g.remindMinute) else "끔")
                }
            },
            confirmButton = { TextButton(onClick = { showPlan = false }) { Text("닫기") } },
        )
    }

    if (askDeleteGoal && g != null) {
        ConfirmDialog(
            title = "목표 삭제",
            text = "이 목표와 지금까지의 기록을 모두 지울까요?",
            onConfirm = {
                askDeleteGoal = false
                scope.launch {
                    GoalReminder.cancel(context, g.id)
                    repo.delete(g)
                    onBack()
                }
            },
            onDismiss = { askDeleteGoal = false },
        )
    }

    val out = entryOut
    if (out != null && g != null) {
        EntryDialog(
            goal = g,
            outgoing = out,
            onDismiss = { entryOut = null },
            onSave = { date, amount, note ->
                val existing = allLogs.firstOrNull { it.goalId == g.id && it.date == date }
                GoalRecorder.addEntry(context, repo, g, existing, date, amount, note)
                entryOut = null
            },
        )
    }

    val edit = entryToEdit
    if (edit != null && g != null) {
        val (log, i) = edit
        val e = log.items.getOrNull(i)
        if (e == null) {
            entryToEdit = null
        } else {
            EntryDialog(
                goal = g,
                outgoing = e.amount < 0,
                initial = e,
                initialDate = LocalDate.parse(log.date),
                onDismiss = { entryToEdit = null },
                onDelete = { entryToEdit = null; entryToDelete = log to i },
                onSave = { date, amount, note ->
                    val target = allLogs.firstOrNull { it.goalId == g.id && it.date == date }
                    GoalRecorder.updateEntry(context, repo, g, log, i, target, date, amount, note)
                    entryToEdit = null
                },
            )
        }
    }

    val del = entryToDelete
    if (del != null && g != null) {
        val (log, i) = del
        val e = log.items.getOrNull(i)
        ConfirmDialog(
            title = "내역 삭제",
            text = "${formatDate(LocalDate.parse(log.date))} " +
                listOfNotNull(e?.note?.takeIf { it.isNotBlank() }, e?.let { GoalLogic.signed(it.amount, g.unit) }).joinToString(" ") +
                " 내역을 지울까요?",
            onConfirm = { GoalRecorder.removeEntry(context, repo, g, log, i); entryToDelete = null },
            onDismiss = { entryToDelete = null },
        )
    }

    val target = toDelete
    if (target != null && g != null) {
        ConfirmDialog(
            title = "기록 삭제",
            text = "${formatDate(LocalDate.parse(target.date))} 기록을 지울까요?",
            onConfirm = { GoalRecorder.delete(context, repo, g, target); toDelete = null },
            onDismiss = { toDelete = null },
        )
    }
}

@Composable
private fun KeyValue(key: String, value: String, valueColor: androidx.compose.ui.graphics.Color = androidx.compose.ui.graphics.Color.Unspecified) {
    Row(Modifier.fillMaxWidth()) {
        Text(key, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
        Text(value, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = valueColor)
    }
}

@Composable
private fun Badge(text: String, good: Boolean) {
    val colors = MaterialTheme.colorScheme
    Text(
        text,
        modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp))
            .background(if (good) colors.primaryContainer else colors.errorContainer)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        style = MaterialTheme.typography.bodyMedium,
        fontWeight = FontWeight.Bold,
        color = if (good) colors.onPrimaryContainer else colors.onErrorContainer,
    )
}

private val PLUS = androidx.compose.ui.graphics.Color(0xFF2563EB)
private val MINUS = androidx.compose.ui.graphics.Color(0xFFE11D48)

private fun signColor(v: Double) = when {
    v > 0 -> PLUS
    v < 0 -> MINUS
    else -> androidx.compose.ui.graphics.Color.Unspecified
}

/** 오늘 카드 (가계부 목표): 오늘 기준 · 오늘 합계 · 비교 · [+ 입금] [− 출금] */
@Composable
private fun LedgerToday(goal: Goal, todayLog: GoalLog?, onIn: () -> Unit, onOut: () -> Unit, onEdit: (Int) -> Unit = {}) {
    val sum = todayLog?.items?.sumOf { it.amount } ?: 0.0
    GoalLogic.dailyBase(goal)?.let { KeyValue("오늘 기준", GoalLogic.amount(it, goal.unit)) }
    KeyValue("오늘 합계", if (todayLog == null) "아직 없어요" else GoalLogic.signed(sum, goal.unit), signColor(sum))
    if (todayLog != null || GoalLogic.dailyBase(goal) != null) {
        GoalLogic.dayCompare(goal, sum)?.let { Badge(it, good = !it.contains("부족") && !it.contains("남았")) }
    }
    todayLog?.items?.forEachIndexed { i, e ->
        // 누르면 고치기
        Row(Modifier.fillMaxWidth().clickable { onEdit(i) }.padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(e.note.ifBlank { if (e.amount >= 0) GoalLogic.inLabel(goal.unit) else GoalLogic.outLabel(goal.unit) },
                style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(1f))
            Text(GoalLogic.signed(e.amount, goal.unit), style = MaterialTheme.typography.bodySmall, color = signColor(e.amount))
            Icon(Icons.Filled.Edit, contentDescription = "내역 수정",
                tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(start = 6.dp).size(14.dp))
        }
    }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Button(onClick = onIn, modifier = Modifier.weight(1f)) { Text("+ ${GoalLogic.inLabel(goal.unit)}") }
        OutlinedButton(onClick = onOut, modifier = Modifier.weight(1f)) {
            Text("− ${GoalLogic.outLabel(goal.unit)}", color = MINUS)
        }
    }
}

/** 상세 페이지 위쪽: 모은 돈 · 진행 막대 · D-day / 하루 기준 · 오늘 · 계획 대비 / 💡 한 줄 */
@Composable
private fun LedgerHero(goal: Goal, allLogs: List<GoalLog>, todayLog: GoalLog?) {
    val p = GoalLogic.progress(goal, allLogs)
    val white = androidx.compose.ui.graphics.Color.White
    val base = GoalLogic.dailyBase(goal)
    val todaySum = todayLog?.items?.sumOf { it.amount } ?: 0.0
    val diff = GoalLogic.planned(goal)?.let { p.current - it }
    val colors = MaterialTheme.colorScheme
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp))
                .background(androidx.compose.ui.graphics.Brush.linearGradient(
                    listOf(androidx.compose.ui.graphics.Color(0xFF5B54F0), androidx.compose.ui.graphics.Color(0xFF4338CA))))
                .padding(16.dp),
        ) {
            Text(if (goal.unit == "원") "지금까지 모은 돈" else "지금까지 쌓은 기록", color = white.copy(alpha = 0.85f), fontSize = 12.sp)
            Text(GoalLogic.total(p.current, goal.unit), color = white, fontSize = 30.sp, fontWeight = FontWeight.ExtraBold, maxLines = 1)
            Box(Modifier.padding(top = 6.dp).fillMaxWidth().height(8.dp).clip(RoundedCornerShape(4.dp)).background(white.copy(alpha = 0.25f))) {
                Box(Modifier.fillMaxWidth(p.ratio.toFloat().coerceIn(0f, 1f)).height(8.dp).clip(RoundedCornerShape(4.dp))
                    .background(androidx.compose.ui.graphics.Color(0xFFFCD34D)))
            }
            Row(Modifier.padding(top = 7.dp)) {
                Text("${(p.ratio * 100).toInt()}% · 목표 ${GoalLogic.amount(goal.target, goal.unit)}", color = white, fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                val dday = if (goal.endEpochDay >= 0) {
                    val end = LocalDate.ofEpochDay(goal.endEpochDay)
                    "${GoalLogic.dDay(goal)} · ${end.year}.${end.monthValue}.${end.dayOfMonth}"
                } else "기한 없음"
                Text(dday, color = white, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            HeroStat("하루 기준", base?.let { GoalLogic.plainAmount(it) } ?: "—", colors.onSurface, Modifier.weight(1f))
            HeroStat("오늘", if (todayLog == null) "—" else GoalLogic.signedPlain(todaySum),
                if (todayLog == null) colors.onSurfaceVariant else signColor(todaySum), Modifier.weight(1f))
            HeroStat("계획 대비", diff?.let { GoalLogic.signedPlain(it) } ?: "—",
                diff?.let { signColor(it) } ?: colors.onSurfaceVariant, Modifier.weight(1f))
        }
        val pace = GoalLogic.pace(goal, p)
        if (pace != null) {
            Text(
                "💡 $pace",
                style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = colors.onPrimaryContainer,
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(colors.primaryContainer)
                    .padding(horizontal = 12.dp, vertical = 9.dp),
            )
        } else if (goal.endEpochDay < 0) {
            Text("💡 기한을 정하면 하루에 얼마씩 해야 하는지 알려 드려요 (⋮ › 목표 수정)",
                style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
        }
    }
}

@Composable
private fun HeroStat(key: String, value: String, color: androidx.compose.ui.graphics.Color, modifier: Modifier) {
    AppCard(modifier) {
        Column(Modifier.padding(horizontal = 10.dp, vertical = 9.dp)) {
            Text(key, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(value, fontSize = 14.sp, fontWeight = FontWeight.ExtraBold, color = if (color == androidx.compose.ui.graphics.Color.Unspecified) MaterialTheme.colorScheme.onSurface else color, maxLines = 1)
        }
    }
}

/** 가계부 탭: 은행 입출금 내역처럼. 잔액 카드 · 입금/출금 버튼 · 걸러 보기 · 날짜별 묶음 · 줄마다 잔액 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun LedgerList(
    goal: Goal,
    logs: List<GoalLog>,
    header: @Composable () -> Unit,
    onEdit: (GoalLog, Int) -> Unit,
    onDelete: (GoalLog, Int) -> Unit,
) {
    var kind by remember { mutableStateOf(0) } // 0 전체 · 1 입금 · 2 출금
    var month by remember { mutableStateOf(java.time.YearMonth.now()) }
    val all = GoalLogic.statement(goal, logs)
    val inMonth = all.filter { java.time.YearMonth.from(LocalDate.parse(it.log.date)) == month }
    val shown = inMonth.filter { kind == 0 || (if (kind == 1) it.entry.amount >= 0 else it.entry.amount < 0) }
    val thisMonth = month == java.time.YearMonth.now()
    val days = shown.groupBy { it.log.date }.toSortedMap(compareByDescending { it })
    val colors = MaterialTheme.colorScheme

    LazyColumn(
        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 32.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        item { header() }
        item { Text("가계부", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 4.dp)) }
        item {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterChip(selected = kind == 0, onClick = { kind = 0 }, label = { Text("전체") })
                FilterChip(selected = kind == 1, onClick = { kind = 1 }, label = { Text(GoalLogic.inLabel(goal.unit)) })
                FilterChip(selected = kind == 2, onClick = { kind = 2 }, label = { Text(GoalLogic.outLabel(goal.unit)) })
                Spacer(Modifier.weight(1f))
                TextButton(onClick = { month = month.minusMonths(1) }, contentPadding = PaddingValues(4.dp)) { Text("‹") }
                Text("${month.year}.${month.monthValue}", fontWeight = FontWeight.Bold, fontSize = 13.sp)
                TextButton(onClick = { month = month.plusMonths(1) }, enabled = !thisMonth, contentPadding = PaddingValues(4.dp)) { Text("›") }
            }
        }
        if (kind != 0 && shown.isNotEmpty()) item {
            val sum = shown.sumOf { it.entry.amount }
            Row(Modifier.padding(horizontal = 4.dp)) {
                Text("${if (kind == 1) GoalLogic.inLabel(goal.unit) else GoalLogic.outLabel(goal.unit)} 내역만 · ${shown.size}건", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                Text("합계 ${GoalLogic.signed(sum, goal.unit)}", fontSize = 13.sp, fontWeight = FontWeight.ExtraBold, color = signColor(sum))
            }
        }
        if (shown.isEmpty()) item {
            Text(
                when {
                    all.isEmpty() -> "아직 기록이 없어요. 위의 버튼으로 첫 기록을 남겨 보세요."
                    kind == 0 -> "이 달에는 기록이 없어요."
                    else -> "이 달에는 ${if (kind == 1) GoalLogic.inLabel(goal.unit) else GoalLogic.outLabel(goal.unit)} 내역이 없어요."
                },
                color = colors.onSurfaceVariant,
                modifier = Modifier.fillMaxWidth().padding(vertical = 20.dp),
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            )
        }
        days.forEach { (date, rows) ->
            item(key = date) {
                val d = LocalDate.parse(date)
                val net = rows.sumOf { it.entry.amount }
                AppCard(Modifier.fillMaxWidth()) {
                    Column {
                        Row(Modifier.padding(horizontal = 14.dp, vertical = 8.dp)) {
                            Text(
                                "${formatDate(d)} (${d.format(DateTimeFormatter.ofPattern("E", Locale.KOREA))})" +
                                    if (d == LocalDate.now()) " · 오늘" else "",
                                fontSize = 12.sp, fontWeight = FontWeight.Bold, color = colors.onSurfaceVariant,
                                modifier = Modifier.weight(1f),
                            )
                            Text(GoalLogic.signed(net, goal.unit), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = signColor(net))
                        }
                        rows.forEach { r ->
                            HorizontalDivider()
                            val plus = r.entry.amount >= 0
                            val label = if (plus) GoalLogic.inLabel(goal.unit) else GoalLogic.outLabel(goal.unit)
                            Row(
                                Modifier.fillMaxWidth()
                                    .combinedClickable(
                                        onClick = { onEdit(r.log, r.index) },
                                        onLongClick = { onDelete(r.log, r.index) },
                                        onClickLabel = "고치기",
                                        onLongClickLabel = "삭제",
                                    )
                                    .padding(horizontal = 14.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(r.timeText.orEmpty(), fontSize = 11.sp, color = colors.onSurfaceVariant, modifier = Modifier.width(40.dp))
                                Column(Modifier.weight(1f)) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Text(
                                            label, fontSize = 10.sp, fontWeight = FontWeight.ExtraBold,
                                            color = if (plus) PLUS else MINUS,
                                            modifier = Modifier.clip(RoundedCornerShape(4.dp))
                                                .background((if (plus) PLUS else MINUS).copy(alpha = 0.12f))
                                                .padding(horizontal = 5.dp, vertical = 1.dp),
                                        )
                                        Spacer(Modifier.width(5.dp))
                                        Text(r.entry.note.ifBlank { label }, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
                                    }
                                    Text("잔액 ${GoalLogic.total(r.balance, goal.unit)}", fontSize = 11.sp, color = colors.onSurfaceVariant)
                                }
                                Text(GoalLogic.signed(r.entry.amount, goal.unit), fontWeight = FontWeight.ExtraBold, color = signColor(r.entry.amount))
                            }
                        }
                    }
                }
            }
        }
        if (shown.isNotEmpty()) item {
            Text(
                "줄을 누르면 고칠 수 있고, 길게 누르면 삭제할 수 있어요.",
                fontSize = 11.sp, color = colors.onSurfaceVariant,
                modifier = Modifier.fillMaxWidth(), textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            )
        }
    }
}

/** 입금·출금 적기: 금액, 빠른 금액 버튼, 메모, 날짜 (지난 날짜도) */
@Composable
private fun EntryDialog(
    goal: Goal,
    outgoing: Boolean,
    onDismiss: () -> Unit,
    initial: GoalEntry? = null,
    initialDate: LocalDate? = null,
    onDelete: (() -> Unit)? = null,
    onSave: (String, Double, String) -> Unit,
) {
    val context = LocalContext.current
    val money = goal.unit == "원"
    var out by remember { mutableStateOf(outgoing) }
    var text by remember {
        mutableStateOf(
            initial?.let { e ->
                val a = kotlin.math.abs(e.amount)
                if (money) GoalLogic.formatInput(a.toLong().toString()) else plain(a)
            }.orEmpty(),
        )
    }
    var note by remember { mutableStateOf(initial?.note.orEmpty()) }
    var date by remember { mutableStateOf(initialDate ?: LocalDate.now()) }
    var error by remember { mutableStateOf<String?>(null) }
    fun addQuick(v: Double) {
        val cur = GoalLogic.parseNumber(text) ?: 0.0
        text = if (money) GoalLogic.formatInput((cur + v).toLong().toString()) else plain(cur + v)
        error = null
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (initial != null) "내역 고치기" else goal.title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(selected = !out, onClick = { out = false }, label = { Text("+ ${GoalLogic.inLabel(goal.unit)}") })
                    FilterChip(selected = out, onClick = { out = true }, label = { Text("− ${GoalLogic.outLabel(goal.unit)}") })
                }
                AmountField(
                    text = text,
                    onText = { text = it; error = null },
                    label = if (out) "얼마를 ${if (money) "빼셨어요" else "빼시겠어요"}?" else GoalLogic.todayLabel(goal),
                    unit = goal.unit,
                    placeholder = if (money) "예: 50,000" else "예: 5",
                    error = error,
                )
                if (money) {
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        AssistChip(onClick = { addQuick(10_000.0) }, label = { Text("+1만") })
                        AssistChip(onClick = { addQuick(50_000.0) }, label = { Text("+5만") })
                        AssistChip(onClick = { addQuick(100_000.0) }, label = { Text("+10만") })
                        GoalLogic.dailyBase(goal)?.let { base ->
                            AssistChip(onClick = { text = GoalLogic.formatInput(base.toLong().toString()); error = null }, label = { Text("기준액") })
                        }
                    }
                }
                OutlinedTextField(
                    value = note,
                    onValueChange = { note = it.take(30) },
                    label = { Text("메모 (선택)") },
                    placeholder = { Text(if (out) "예: 병원비" else "예: 월급 일부") },
                    singleLine = true,
                )
                TextButton(onClick = {
                    DatePickerDialog(context, { _, y, m, d -> date = LocalDate.of(y, m + 1, d) }, date.year, date.monthValue - 1, date.dayOfMonth)
                        .apply { datePicker.maxDate = System.currentTimeMillis() }
                        .show()
                }) {
                    Text("날짜: ${formatDate(date)} (${date.format(DateTimeFormatter.ofPattern("E", Locale.KOREA))})" +
                        if (date == LocalDate.now()) " · 오늘" else "")
                }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val v = GoalLogic.parseNumber(text)
                if (v == null || v <= 0) error = "금액을 입력해 주세요."
                else onSave(date.toString(), if (out) -v else v, note.trim())
            }) {
                val kind = if (out) GoalLogic.outLabel(goal.unit) else GoalLogic.inLabel(goal.unit)
                Text(if (initial != null) "$kind · 수정 완료" else "$kind 기록")
            }
        },
        dismissButton = {
            Row {
                if (onDelete != null) TextButton(onClick = onDelete) { Text("삭제", color = MINUS) }
                TextButton(onClick = onDismiss) { Text("취소") }
            }
        },
    )
}

@Composable
private fun WeekRow(goal: Goal, logs: List<GoalLog>, endDaysAgo: Int) {
    val done = logs.filter { it.goalId == goal.id && it.done }.map { it.date }.toSet()
    val today = LocalDate.now()
    val colors = MaterialTheme.colorScheme
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (i in endDaysAgo + 6 downTo endDaysAgo) {
            val d = today.minusDays(i.toLong())
            val on = d.toString() in done
            Box(
                Modifier.size(34.dp).clip(RoundedCornerShape(8.dp))
                    .background(if (on) colors.primary else colors.surfaceVariant)
                    .semantics { contentDescription = "${formatDate(d)} ${if (on) "했어요" else "안 했어요"}" },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    "${d.dayOfMonth}",
                    fontSize = 11.sp,
                    color = if (on) colors.onPrimary else colors.onSurfaceVariant,
                    fontWeight = if (d == today) FontWeight.Bold else FontWeight.Normal,
                )
            }
        }
    }
}

@Composable
private fun HabitToday(todayLog: GoalLog?, onSet: (Boolean, String) -> Unit) {
    val done = todayLog?.done == true
    var note by remember(todayLog?.note) { mutableStateOf(todayLog?.note.orEmpty()) }
    Button(onClick = { onSet(!done, note.trim()) }, modifier = Modifier.fillMaxWidth()) {
        Icon(Icons.Filled.Check, contentDescription = null)
        Spacer(Modifier.width(6.dp))
        Text(if (done) "오늘 했어요 ✓ (누르면 취소)" else "오늘 했어요")
    }
    OutlinedTextField(
        value = note,
        onValueChange = { note = it },
        label = { Text("한 줄 메모 (선택)") },
        singleLine = true,
        modifier = Modifier.fillMaxWidth(),
        trailingIcon = {
            if (note.trim() != todayLog?.note.orEmpty()) TextButton(onClick = { onSet(done, note.trim()) }) { Text("저장") }
        },
    )
}

@Composable
private fun NumberToday(goal: Goal, todayLog: GoalLog?, onSave: (Double, String) -> Unit) {
    var text by remember { mutableStateOf("") }
    var note by remember(todayLog?.note) { mutableStateOf(todayLog?.note.orEmpty()) }
    var error by remember { mutableStateOf<String?>(null) }
    val parsed = GoalLogic.parseNumber(text)
    todayLog?.value?.let {
        Text(
            (if (goal.cumulative) "오늘 지금까지 +" else "오늘 기록: ") + GoalLogic.amount(it, goal.unit),
            color = MaterialTheme.colorScheme.primary,
        )
    }
    AmountField(
        text = text,
        onText = { text = it; error = null },
        label = numberLabel(goal),
        unit = goal.unit,
        placeholder = if (goal.unit == "원") "예: 50,000" else "예: 72.5",
        modifier = Modifier.fillMaxWidth(),
        error = error,
    )
    OutlinedTextField(
        value = note,
        onValueChange = { note = it },
        label = { Text("한 줄 메모 (선택)") },
        singleLine = true,
        modifier = Modifier.fillMaxWidth(),
    )
    Button(
        onClick = {
            val v = parsed
            if (v == null) error = "숫자를 입력해 주세요."
            else { onSave(v, note.trim()); text = "" }
        },
        modifier = Modifier.fillMaxWidth(),
    ) { Text("기록하기") }
}

private fun timeLabel(minute: Int): String =
    LocalTime.of(minute / 60, minute % 60).format(DateTimeFormatter.ofPattern("a h:mm", Locale.KOREA))

// ───────────────────────── 추가 / 수정 ─────────────────────────

@Composable
fun GoalEditScreen(id: Long, onDone: () -> Unit, onDeleted: () -> Unit) {
    val context = LocalContext.current
    val repo = LocalUserData.current.goals
    val scope = rememberCoroutineScope()
    val isNew = id == 0L

    var original by remember { mutableStateOf<Goal?>(null) }
    var loaded by rememberSaveable { mutableStateOf(false) }
    var title by rememberSaveable { mutableStateOf("") }
    var habit by rememberSaveable { mutableStateOf(false) }
    var cumulative by rememberSaveable { mutableStateOf(true) }
    var unit by rememberSaveable { mutableStateOf("원") }
    var customUnit by rememberSaveable { mutableStateOf(false) }
    var targetText by rememberSaveable { mutableStateOf("") }
    var startText by rememberSaveable { mutableStateOf("") }
    var endDay by rememberSaveable { mutableLongStateOf(-1L) }
    var remindOn by rememberSaveable { mutableStateOf(true) }
    var remindMinute by rememberSaveable { mutableIntStateOf(21 * 60) }
    var error by remember { mutableStateOf<String?>(null) }
    var askDelete by remember { mutableStateOf(false) }
    // 기록 방식을 바꾸려 할 때 확인 창: "habit" / "number" / "cumulative" / "current"
    var pendingMode by remember { mutableStateOf<String?>(null) }

    fun applyMode(mode: String) {
        when (mode) {
            "habit" -> habit = true
            "number" -> habit = false
            "cumulative" -> cumulative = true
            "current" -> cumulative = false
        }
        targetText = ""
        startText = ""
        if (mode == "habit" || mode == "number") {
            unit = "원"
            customUnit = false
        }
        error = null
    }

    fun askMode(mode: String) {
        val same = when (mode) {
            "habit" -> habit
            "number" -> !habit
            "cumulative" -> cumulative
            else -> !cumulative
        }
        if (same) return
        // 아무것도 안 적었으면 묻지 않고 바로 바꾼다
        if (targetText.isBlank() && startText.isBlank()) applyMode(mode) else pendingMode = mode
    }

    LaunchedEffect(id) {
        if (!isNew && !loaded) {
            repo.get(id)?.let { g ->
                original = g
                title = g.title
                habit = g.isHabit
                cumulative = g.cumulative
                unit = g.unit
                customUnit = g.unit.isNotEmpty() && g.unit !in UNIT_PRESETS
                targetText = if (g.target > 0) GoalLogic.formatInput(plain(g.target)) else ""
                startText = if (!g.cumulative) plain(g.startValue) else ""
                endDay = g.endEpochDay
                remindOn = g.remindOn
                remindMinute = g.remindMinute
            }
        } else if (!isNew) {
            original = repo.get(id)
        }
        loaded = true
    }

    val guess = remember(title) { GoalGuess.from(title) }

    fun applyGuess() {
        habit = guess.habit
        if (!guess.habit) {
            guess.unit?.let { unit = it }
            cumulative = guess.cumulative
            guess.unit?.let { customUnit = it !in UNIT_PRESETS }
            guess.target?.let { targetText = GoalLogic.formatInput(plain(it)) }
        }
        guess.endDay?.let { endDay = it.toEpochDay() }
    }

    fun save() {
        val t = title.trim()
        if (t.isEmpty()) { error = "목표를 적어 주세요."; return }
        val target = GoalLogic.parseNumber(targetText) ?: 0.0
        val start = GoalLogic.parseNumber(startText) ?: 0.0
        if (!habit && target <= 0.0) { error = "목표 값을 숫자로 적어 주세요."; return }
        if (!habit && !cumulative && startText.isBlank()) { error = "지금 값을 적어 주세요. (예: 지금 체중)"; return }
        // 제목에 "2년 안에"처럼 기간이 있는데 기한을 안 정했으면 제목 기간을 쓴다 (새 목표만)
        if (isNew && !habit && endDay < 0) GoalGuess.from(t).endDay?.let { endDay = it.toEpochDay() }
        scope.launch {
            val base = original ?: Goal(title = t)
            val g = base.copy(
                title = t,
                kind = if (habit) Goal.HABIT else Goal.NUMBER,
                unit = if (habit) "" else unit.trim(),
                target = target,
                startValue = if (!habit && !cumulative) start else 0.0,
                cumulative = habit || cumulative,
                endEpochDay = endDay,
                remindOn = remindOn,
                remindMinute = remindMinute,
            )
            val saved = if (original == null) g.copy(id = repo.insert(g)) else g.also { repo.update(it) }
            val logged = runCatching { repo.getLog(saved.id, GoalLogic.today()) }.getOrNull()
                ?.let { it.done || it.value != null } ?: false
            GoalReminder.schedule(context, saved, logged)
            onDone()
        }
    }

    Column(Modifier.fillMaxSize().imePadding()) {
        ScreenHeader(if (isNew) "목표 만들기" else "목표 수정", onBack = onDone) {
        }
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            OutlinedTextField(
                value = title,
                onValueChange = { title = it; error = null },
                label = { Text("목표") },
                placeholder = { Text("예: 2년 안에 1억 모으기") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            if (isNew && guess.useful) {
                AssistChip(
                    onClick = { applyGuess() },
                    label = { Text("자동으로 채우기: ${guess.label()}") },
                    leadingIcon = { Icon(Icons.Filled.AutoAwesome, contentDescription = null, modifier = Modifier.size(18.dp)) },
                )
            }

            Text("기록 방식", style = MaterialTheme.typography.titleSmall)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(selected = !habit, onClick = { askMode("number") }, label = { Text("숫자 목표") })
                FilterChip(selected = habit, onClick = { askMode("habit") }, label = { Text("매일 체크") })
            }

            if (!habit) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(selected = cumulative, onClick = { askMode("cumulative") }, label = { Text("쌓아가기 (저축)") })
                    FilterChip(selected = !cumulative, onClick = { askMode("current") }, label = { Text("현재 값 (체중)") })
                }
                Text(
                    if (cumulative) "매일 넣은 만큼 더해서 목표까지 얼마나 왔는지 보여 줘요."
                    else "매일 그날 값을 적으면, 시작 값에서 목표 값까지 얼마나 왔는지 보여 줘요.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Text("단위", style = MaterialTheme.typography.titleSmall)
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    UNIT_PRESETS.forEach { u ->
                        FilterChip(
                            selected = !customUnit && unit == u,
                            onClick = {
                                unit = u
                                customUnit = false
                                targetText = if (u == "원") GoalLogic.formatInput(targetText) else targetText.replace(",", "")
                            },
                            label = { Text(u) },
                        )
                    }
                    FilterChip(
                        selected = customUnit,
                        onClick = { customUnit = true; unit = ""; targetText = targetText.replace(",", "") },
                        label = { Text("직접 입력") },
                    )
                }
                if (customUnit) {
                    OutlinedTextField(
                        value = unit,
                        onValueChange = { unit = it.take(6).trim() },
                        label = { Text("단위 직접 입력") },
                        placeholder = { Text("예: 보, 권, 시간") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                if (!cumulative) {
                    AmountField(
                        text = startText,
                        onText = { startText = it; error = null },
                        label = GoalLogic.startLabel(unit),
                        unit = unit,
                        placeholder = "예: 75",
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                AmountField(
                    text = targetText,
                    onText = { targetText = it; error = null },
                    label = GoalLogic.targetLabel(unit, cumulative),
                    unit = unit,
                    placeholder = GoalLogic.targetPlaceholder(unit, cumulative),
                    modifier = Modifier.fillMaxWidth(),
                )
                if (!cumulative) {
                    GoalLogic.changeHint(GoalLogic.parseNumber(startText), GoalLogic.parseNumber(targetText), unit)?.let {
                        Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
                    }
                }
            } else {
                OutlinedTextField(
                    value = targetText,
                    onValueChange = { targetText = it },
                    label = { Text("며칠 동안 해 보시겠어요? (선택)") },
                    placeholder = { Text("예: 100") },
                    supportingText = { Text("비워 두면 기간 없이 매일 체크해요") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            Text("기한", style = MaterialTheme.typography.titleSmall)
            if (endDay < 0 && !habit && cumulative) {
                Text("기한을 정하면 하루에 얼마씩 모으면 되는지 알려 드려요.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            val today = LocalDate.now()
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterChip(selected = endDay < 0, onClick = { endDay = -1L }, label = { Text("없음") })
                FilterChip(selected = false, onClick = { endDay = today.plusMonths(6).toEpochDay() }, label = { Text("6개월") })
                FilterChip(selected = false, onClick = { endDay = today.plusYears(1).toEpochDay() }, label = { Text("1년") })
                FilterChip(selected = false, onClick = { endDay = today.plusYears(2).toEpochDay() }, label = { Text("2년") })
            }
            OutlinedButton(onClick = {
                val d = if (endDay >= 0) LocalDate.ofEpochDay(endDay) else today.plusMonths(1)
                DatePickerDialog(
                    context,
                    { _, y, m, day -> endDay = LocalDate.of(y, m + 1, day).toEpochDay() },
                    d.year, d.monthValue - 1, d.dayOfMonth,
                ).show()
            }, modifier = Modifier.fillMaxWidth()) {
                Text(if (endDay >= 0) "${LocalDate.ofEpochDay(endDay).year}년 ${formatDate(LocalDate.ofEpochDay(endDay))}까지" else "날짜 고르기")
            }
            // 기한과 목표 값이 있으면 하루에 얼마씩 해야 하는지 미리 보여 준다 (새 목표 기준)
            val draftTarget = GoalLogic.parseNumber(targetText) ?: 0.0
            if (isNew && !habit && draftTarget > 0 && endDay >= 0) {
                val start = GoalLogic.parseNumber(startText) ?: 0.0
                val draft = Goal(title = title, unit = unit, target = draftTarget, startValue = start, cumulative = cumulative, endEpochDay = endDay)
                GoalLogic.pace(draft, GoalLogic.Progress(0.0, if (cumulative) 0.0 else start, 0, false))?.let {
                    AppCard(Modifier.fillMaxWidth(), containerColor = MaterialTheme.colorScheme.primaryContainer) {
                        Text("💡 $it", modifier = Modifier.padding(14.dp), fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onPrimaryContainer)
                    }
                }
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Notifications, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.width(8.dp))
                Column(Modifier.weight(1f)) {
                    Text("매일 알림", style = MaterialTheme.typography.titleSmall)
                    Text("오늘 기록하지 않았을 때만 알려 드려요.", style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Switch(checked = remindOn, onCheckedChange = { remindOn = it })
            }
            if (remindOn) {
                OutlinedButton(onClick = {
                    TimePickerDialog(
                        context,
                        { _, h, m -> remindMinute = h * 60 + m },
                        remindMinute / 60, remindMinute % 60, false,
                    ).show()
                }, modifier = Modifier.fillMaxWidth()) { Text("매일 ${timeLabel(remindMinute)}") }
            }

            error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            Button(onClick = { save() }, modifier = Modifier.fillMaxWidth()) { Text("저장") }
            Spacer(Modifier.height(24.dp))
        }
    }

    pendingMode?.let { mode ->
        val (from, to) = when (mode) {
            "habit" -> "숫자 목표" to "매일 체크로"
            "number" -> "매일 체크" to "숫자 목표로"
            "cumulative" -> "현재 값" to "쌓아가기로"
            else -> "쌓아가기" to "현재 값으로"
        }
        val cleared = when (mode) {
            "number" -> "지금 적은 목표 일수가"
            "habit" -> "지금 적은 목표 값, 단위, 시작 값이"
            else -> "지금 적은 목표 값과 시작 값이"
        }
        val keep = if (!isNew) "\n지금까지의 기록은 그대로 남아요." else ""
        ConfirmDialog(
            title = "기록 방식을 바꿀까요?",
            text = "${from}에서 $to 바꾸면 $cleared 지워져요.$keep",
            confirmLabel = "바꾸기",
            onConfirm = { applyMode(mode); pendingMode = null },
            onDismiss = { pendingMode = null },
        )
    }

    if (askDelete) {
        ConfirmDialog(
            title = "목표 삭제",
            text = "이 목표와 지금까지의 기록을 모두 지울까요?",
            onConfirm = {
                askDelete = false
                val o = original
                scope.launch {
                    if (o != null) {
                        GoalReminder.cancel(context, o.id)
                        repo.delete(o)
                    }
                    onDeleted()
                }
            },
            onDismiss = { askDelete = false },
        )
    }
}

private val UNIT_PRESETS = listOf("원", "kg", "km", "쪽", "회")

/** 1.0E8 대신 "100000000", 72.5 는 그대로 */
private fun plain(v: Double): String = if (v == Math.floor(v)) v.toLong().toString() else v.toString()


// ───────────────────────── 달력에서 쓰는 목표 부품 ─────────────────────────

/** 목표 종류 표시: 💰 저축, ➕ 쌓아가기, ⚖️ 체중, 📈 현재 값, ✅ 매일 체크 */
fun goalEmoji(g: Goal): String = when {
    g.isHabit -> "✅"
    g.cumulative -> if (g.unit == "원") "💰" else "➕"
    g.unit == "kg" -> "⚖️"
    else -> "📈"
}

/** 달력에서 날짜를 눌렀을 때 그날 목표 기록 한 줄 */
@Composable
fun GoalDayRow(goal: Goal, log: GoalLog, onClick: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    AppCard(Modifier.fillMaxWidth(), onClick = onClick) {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("${goalEmoji(goal)} ${goal.title}", fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f), maxLines = 1)
                when {
                    goal.isHabit -> Text(if (log.done) "했어요" else "안 했어요", fontWeight = FontWeight.Bold,
                        color = if (log.done) androidx.compose.ui.graphics.Color(0xFF16A34A) else colors.onSurfaceVariant)
                    GoalLogic.isLedger(goal) -> {
                        val sum = log.items.sumOf { it.amount }
                        Text(GoalLogic.signed(sum, goal.unit), fontWeight = FontWeight.Bold, color = signColor(sum))
                    }
                    else -> Text(GoalLogic.amount(log.value ?: 0.0, goal.unit), fontWeight = FontWeight.Bold, color = colors.primary)
                }
            }
            val sub = when {
                GoalLogic.isLedger(goal) -> {
                    val sum = log.items.sumOf { it.amount }
                    val parts = log.items.map { e ->
                        (e.note.ifBlank { if (e.amount >= 0) GoalLogic.inLabel(goal.unit) else GoalLogic.outLabel(goal.unit) }) +
                            " " + GoalLogic.signed(e.amount, goal.unit).removeSuffix("원")
                    }
                    (parts + listOfNotNull(GoalLogic.dayCompare(goal, sum))).joinToString(" · ")
                }
                else -> log.note
            }
            if (sub.isNotBlank()) {
                Text(sub, style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
            }
        }
    }
}

/** 달력 [목표] 보기 아래: 저축 목표의 이번 달 입금·출금·기준 */
@Composable
fun GoalMonthSummary(goal: Goal, logs: List<GoalLog>, month: java.time.YearMonth, onClick: () -> Unit) {
    val prefix = "%04d-%02d".format(month.year, month.monthValue)
    val entries = logs.filter { it.goalId == goal.id && it.date.startsWith(prefix) }.flatMap { it.items }
    val plus = entries.filter { it.amount > 0 }.sumOf { it.amount }
    val minus = entries.filter { it.amount < 0 }.sumOf { it.amount }
    AppCard(Modifier.fillMaxWidth(), onClick = onClick) {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text("${goalEmoji(goal)} ${goal.title} · ${month.monthValue}월", fontWeight = FontWeight.Bold, maxLines = 1)
            KeyValue("이번 달 ${GoalLogic.inLabel(goal.unit)}", GoalLogic.signed(plus, goal.unit), PLUS)
            KeyValue("이번 달 ${GoalLogic.outLabel(goal.unit)}", GoalLogic.signed(minus, goal.unit), MINUS)
            GoalLogic.monthBase(goal, month)?.let { KeyValue("이번 달 기준", GoalLogic.amount(it, goal.unit)) }
        }
    }
}
