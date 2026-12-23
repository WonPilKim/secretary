package com.malbiseo.ui.schedule

import com.malbiseo.ui.auth.LocalUserData
import android.app.DatePickerDialog
import android.app.TimePickerDialog
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.EditCalendar
import androidx.compose.material.icons.filled.EventAvailable
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import com.malbiseo.ui.chat.CommandHandler
import com.malbiseo.ui.chat.ScheduleParser
import kotlinx.coroutines.delay
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.malbiseo.app
import com.malbiseo.data.Goal
import com.malbiseo.data.GoalLog
import com.malbiseo.data.Schedule
import com.malbiseo.reminder.ReminderScheduler
import com.malbiseo.speech.rememberSpeechController
import com.malbiseo.speech.rememberWithMicPermission
import com.malbiseo.ui.common.AppCard
import com.malbiseo.ui.goal.GoalDayRow
import com.malbiseo.ui.goal.GoalLogic
import com.malbiseo.ui.goal.GoalMonthSummary
import com.malbiseo.ui.common.ConfirmDialog
import com.malbiseo.ui.common.EmptyState
import com.malbiseo.ui.common.ScreenHeader
import com.malbiseo.ui.common.endMillis
import com.malbiseo.ui.common.formatAmPm
import com.malbiseo.ui.common.formatClock
import com.malbiseo.ui.common.formatDate
import com.malbiseo.ui.common.formatTime
import com.malbiseo.ui.common.startMillis
import com.malbiseo.ui.common.toLocalDate
import com.malbiseo.ui.theme.SaturdayColor
import com.malbiseo.ui.theme.SundayColor
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.YearMonth
import java.time.ZoneId

private val remindOptions = listOf(-1 to "알림 없음", 0 to "정각", 5 to "5분 전", 10 to "10분 전", 30 to "30분 전", 60 to "1시간 전", 1440 to "하루 전")
private fun remindLabel(min: Int) = remindOptions.firstOrNull { it.first == min }?.second ?: "${min}분 전"

private fun YearMonth.key() = year * 12 + monthValue - 1
private fun monthOf(key: Int): YearMonth = YearMonth.of(key / 12, key % 12 + 1)

// ───────────────────────── 캘린더 + 선택한 날의 일정 ─────────────────────────

@Composable
fun ScheduleScreen(onOpen: (id: Long, epochDay: Long) -> Unit, onOpenGoal: (Long) -> Unit = {}) {
    val context = LocalContext.current
    val dao = LocalUserData.current.schedules
    val goalRepo = LocalUserData.current.goals
    val goals by remember { goalRepo.all() }.collectAsState(initial = emptyList())
    val goalLogs by remember { goalRepo.allLogs() }.collectAsState(initial = emptyList())
    // 달력 위 [일정 | 목표] 보기
    var goalView by rememberSaveable { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val today = LocalDate.now()

    var monthKey by rememberSaveable { mutableIntStateOf(YearMonth.from(today).key()) }
    var selectedDay by rememberSaveable { mutableLongStateOf(today.toEpochDay()) }
    val month = monthOf(monthKey)
    val selected = LocalDate.ofEpochDay(selectedDay)

    val monthItems by remember(monthKey) {
        dao.between(month.atDay(1).startMillis(), month.atEndOfMonth().endMillis())
    }.collectAsState(initial = emptyList())
    val itemsByDay = remember(monthItems) { monthItems.sortedBy { it.startAt }.groupBy { it.startAt.toLocalDate() } }
    val dayItems = remember(monthItems, selectedDay) { monthItems.filter { it.startAt.toLocalDate() == selected } }
    val goalById = remember(goals) { goals.associateBy { it.id } }
    // 날짜별 목표 기록 (지운 목표의 기록, 빈 기록은 빼고)
    val goalDays = remember(goals, goalLogs) {
        goalLogs.filter { l -> goalById[l.goalId]?.let { GoalLogic.hasRecord(it, l) } == true }
            .groupBy { LocalDate.parse(it.date) }
    }
    val dayGoals = goalDays[selected].orEmpty().sortedBy { l -> goals.indexOfFirst { it.id == l.goalId } }
    val goalStart = remember(goals) { goals.minOfOrNull { GoalLogic.startDay(it) } }

    fun moveMonth(delta: Int) {
        monthKey += delta
        val m = monthOf(monthKey)
        selectedDay = (if (m == YearMonth.from(today)) today else m.atDay(1)).toEpochDay()
    }
    fun jumpTo(date: LocalDate) {
        monthKey = YearMonth.from(date).key()
        selectedDay = date.toEpochDay()
    }

    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize()) {
            ScreenHeader("일정", subtitle = "${month.year}년") {
                if (selected != today) {
                    TextButton(onClick = { jumpTo(today) }) { Text("오늘") }
                }
            }

            if (goals.isNotEmpty()) {
                Row(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(selected = !goalView, onClick = { goalView = false }, label = { Text("일정") })
                    FilterChip(selected = goalView, onClick = { goalView = true }, label = { Text("목표") })
                }
            }
            AppCard(Modifier.padding(horizontal = 16.dp).fillMaxWidth()) {
                MonthCalendar(
                    goalView = goalView,
                    goalCell = { date -> goalCell(date, goalDays[date].orEmpty(), goalById, today, goalStart) },
                    month = month,
                    selected = selected,
                    today = today,
                    itemsByDay = itemsByDay,
                    onSelect = { selectedDay = it.toEpochDay() },
                    onMove = { moveMonth(it) },
                    onTitleClick = {
                        DatePickerDialog(
                            context,
                            { _, y, m, d -> jumpTo(LocalDate.of(y, m + 1, d)) },
                            selected.year, selected.monthValue - 1, selected.dayOfMonth,
                        ).show()
                    },
                )
            }

            Row(
                Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 10.dp, bottom = 0.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    (if (selected == today) "오늘 · ${formatDate(selected)}" else formatDate(selected)) +
                        (Holidays.of(selected)?.let { " · ${it.second}" } ?: ""),
                    style = MaterialTheme.typography.titleMedium,
                    modifier = Modifier.weight(1f),
                )
                if (!goalView && dayItems.isNotEmpty()) {
                    Text(
                        "${dayItems.count { it.done }}/${dayItems.size} 완료",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    IconButton(onClick = {
                        exportToPhoneCalendar(context, selected.toString(), dayItems)
                    }) { Icon(Icons.Filled.EditCalendar, contentDescription = "이 날 일정 모두 휴대폰 캘린더로") }
                    IconButton(onClick = { shareSchedules(context, selected, dayItems) }) {
                        Icon(Icons.Filled.Share, contentDescription = "이 날 일정 모두 공유")
                    }
                }
            }

            if (goalView) {
                val ledgerGoals = goals.filter { GoalLogic.isLedger(it) && it.unit == "원" }
                LazyColumn(
                    modifier = Modifier.weight(1f),
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 96.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    item {
                        Text("+ 입금 · − 출금 · ✓ 매일 체크 · · 기록 없음", style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    if (dayGoals.isEmpty()) {
                        item { Text("이 날은 목표 기록이 없어요.", color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    }
                    items(dayGoals, key = { "g" + it.docId }) { l ->
                        goalById[l.goalId]?.let { g -> GoalDayRow(g, l, onClick = { onOpenGoal(g.id) }) }
                    }
                    items(ledgerGoals, key = { "m" + it.id }) { g ->
                        GoalMonthSummary(g, goalLogs, month, onClick = { onOpenGoal(g.id) })
                    }
                }
            } else if (dayItems.isEmpty() && dayGoals.isEmpty()) {
                EmptyState(
                    icon = Icons.Filled.EventAvailable,
                    title = "일정이 없어요",
                    subtitle = "＋ 버튼을 눌러 이 날의 일정을 추가하세요",
                    modifier = Modifier.fillMaxWidth().weight(1f),
                )
            } else {
                LazyColumn(
                    modifier = Modifier.weight(1f),
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 96.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    if (dayItems.isEmpty()) {
                        item { Text("일정이 없어요.", color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    }
                    items(dayItems, key = { it.id }) { s ->
                        ScheduleRow(
                            s,
                            onClick = { onOpen(s.id, selectedDay) },
                            onAddToCalendar = { addToPhoneCalendar(context, s.title, s.note, s.startAt) },
                            onShare = { shareSchedule(context, s.title, s.note, s.startAt) },
                            onToggle = { checked ->
                                scope.launch {
                                    val updated = s.copy(done = checked)
                                    dao.update(updated)
                                    ReminderScheduler.schedule(context, updated)
                                }
                            },
                        )
                    }
                    if (dayGoals.isNotEmpty()) {
                        item { Text("🚩 목표 기록", style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(top = 6.dp)) }
                        items(dayGoals, key = { "g" + it.docId }) { l ->
                            goalById[l.goalId]?.let { g -> GoalDayRow(g, l, onClick = { onOpenGoal(g.id) }) }
                        }
                    }
                }
            }
        }
        FloatingActionButton(
            onClick = { onOpen(0L, selectedDay) },
            containerColor = MaterialTheme.colorScheme.primary,
            contentColor = MaterialTheme.colorScheme.onPrimary,
            modifier = Modifier.align(Alignment.BottomEnd).padding(20.dp),
        ) { Icon(Icons.Filled.Add, contentDescription = "일정 추가") }
    }
}

@Composable
private fun MonthCalendar(
    goalView: Boolean,
    goalCell: (LocalDate) -> GoalCell?,
    month: YearMonth,
    selected: LocalDate,
    today: LocalDate,
    itemsByDay: Map<LocalDate, List<Schedule>>,
    onSelect: (LocalDate) -> Unit,
    onMove: (Int) -> Unit,
    onTitleClick: () -> Unit,
) {
    val move by rememberUpdatedState(onMove)
    var drag by remember { mutableFloatStateOf(0f) }

    Column(Modifier.padding(horizontal = 8.dp, vertical = 8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = { onMove(-1) }) {
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowLeft, contentDescription = "이전 달")
            }
            TextButton(onClick = onTitleClick, modifier = Modifier.weight(1f)) {
                Text(
                    "${month.monthValue}월",
                    style = MaterialTheme.typography.titleLarge,
                    color = MaterialTheme.colorScheme.onSurface,
                )
            }
            IconButton(onClick = { onMove(1) }) {
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = "다음 달")
            }
        }

        Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
            listOf("일", "월", "화", "수", "목", "금", "토").forEachIndexed { i, d ->
                Text(
                    d,
                    modifier = Modifier.weight(1f),
                    textAlign = TextAlign.Center,
                    style = MaterialTheme.typography.labelMedium,
                    color = when (i) {
                        0 -> SundayColor
                        6 -> SaturdayColor
                        else -> MaterialTheme.colorScheme.onSurfaceVariant
                    },
                )
            }
        }

        // 좌우로 밀어서 달 이동
        AnimatedContent(
            targetState = month,
            transitionSpec = {
                val dir = if (targetState > initialState) 1 else -1
                (slideInHorizontally { it * dir } + fadeIn()) togetherWith
                    (slideOutHorizontally { -it * dir } + fadeOut())
            },
            label = "month",
            modifier = Modifier.pointerInput(Unit) {
                detectHorizontalDragGestures(
                    onDragEnd = {
                        if (drag > 120f) move(-1) else if (drag < -120f) move(1)
                        drag = 0f
                    },
                    onDragCancel = { drag = 0f },
                ) { _, amount -> drag += amount }
            },
        ) { m ->
            val offset = m.atDay(1).dayOfWeek.value % 7 // 일요일 시작
            val days = m.lengthOfMonth()
            Column {
                for (row in 0 until 6) {
                    Row(Modifier.fillMaxWidth()) {
                        for (col in 0 until 7) {
                            val day = row * 7 + col - offset + 1
                            Box(Modifier.weight(1f).height(66.dp), contentAlignment = Alignment.TopCenter) {
                                if (day in 1..days) {
                                    val date = m.atDay(day)
                                    DayCell(
                                        date = date,
                                        isSelected = date == selected,
                                        isToday = date == today,
                                        items = itemsByDay[date].orEmpty(),
                                        holiday = Holidays.of(date)?.first,
                                        goalView = goalView,
                                        goal = goalCell(date),
                                        onClick = { onSelect(date) },
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DayCell(
    date: LocalDate,
    isSelected: Boolean,
    isToday: Boolean,
    items: List<Schedule>,
    holiday: String?,
    goalView: Boolean,
    goal: GoalCell?,
    onClick: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val dow = date.dayOfWeek.value % 7
    Box(Modifier.fillMaxSize()) {
    // 날짜 아래에 일정 제목을 최대 2개, 더 있으면 "+N"
    Column(
        Modifier
            .fillMaxSize()
            .padding(horizontal = 1.dp, vertical = 2.dp)
            .clip(RoundedCornerShape(10.dp))
            .background(if (isSelected) colors.primaryContainer else Color.Transparent)
            .clickable(onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            Modifier
                .padding(top = 3.dp)
                .size(24.dp)
                .clip(CircleShape)
                .background(if (isSelected) colors.primary else Color.Transparent)
                .then(if (isToday && !isSelected) Modifier.border(1.5.dp, colors.primary, CircleShape) else Modifier),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                "${date.dayOfMonth}",
                style = MaterialTheme.typography.bodySmall,
                fontWeight = if (isSelected || isToday) FontWeight.Bold else FontWeight.Normal,
                color = when {
                    isSelected -> colors.onPrimary
                    dow == 0 || holiday != null -> SundayColor
                    dow == 6 -> SaturdayColor
                    else -> colors.onSurface
                },
            )
        }
        // 공휴일 이름은 빨간 글씨로 먼저, 그만큼 일정 제목은 하나 덜 보여준다
        if (holiday != null) {
            Text(
                holiday,
                modifier = Modifier.padding(top = 2.dp).fillMaxWidth(),
                fontSize = 9.sp,
                lineHeight = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Clip,
                textAlign = TextAlign.Center,
                color = SundayColor,
            )
        }
        if (goalView) {
            goal?.money?.let { v ->
                Text(GoalLogic.compact(v), fontSize = 9.sp, lineHeight = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1,
                    color = if (v < 0) Color(0xFFE11D48) else Color(0xFF2563EB), modifier = Modifier.padding(top = 2.dp))
            }
            if (goal?.checked == true) Text("✓", fontSize = 10.sp, lineHeight = 11.sp, fontWeight = FontWeight.Bold, color = Color(0xFF16A34A))
            if (goal?.other == true && goal.money == null && !goal.checked) {
                Text("•", fontSize = 11.sp, lineHeight = 11.sp, color = colors.primary)
            }
            if (goal?.empty == true) Text("·", fontSize = 11.sp, lineHeight = 11.sp, color = colors.outline)
            return@Column
        }
        val shown = if (holiday != null) 1 else 2
        items.take(shown).forEach { s ->
            Text(
                s.title,
                modifier = Modifier
                    .padding(top = 2.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(3.dp))
                    .background(colors.tertiary.copy(alpha = if (s.done) 0.08f else 0.18f))
                    .padding(horizontal = 2.dp),
                fontSize = 9.sp,
                lineHeight = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Clip,
                textAlign = TextAlign.Center,
                textDecoration = if (s.done) TextDecoration.LineThrough else null,
                color = if (s.done) colors.onSurfaceVariant else colors.onSurface,
            )
        }
        if (items.size > shown) {
            Text(
                "+${items.size - shown}",
                fontSize = 9.sp,
                lineHeight = 11.sp,
                color = colors.onSurfaceVariant,
            )
        }
    }
    // 일정 보기에서는 목표를 기록한 날에 작은 깃발
    if (!goalView && goal?.recorded == true) {
        Text("🚩", fontSize = 8.sp, lineHeight = 9.sp, modifier = Modifier.align(Alignment.TopEnd).padding(top = 2.dp, end = 3.dp))
    }
    }
}

/** 달력 칸에 보일 목표 요약 */
private data class GoalCell(
    /** 저축(원) 목표들의 그날 합계 */
    val money: Double?,
    /** 매일 체크를 한 날 */
    val checked: Boolean,
    /** 그 밖의 기록 (체중 등) */
    val other: Boolean,
    /** 지난날인데 아무 기록이 없음 */
    val empty: Boolean,
) {
    val recorded get() = money != null || checked || other
}

private fun goalCell(date: LocalDate, logs: List<GoalLog>, goals: Map<Long, Goal>, today: LocalDate, start: Long?): GoalCell? {
    if (start == null) return null
    var money: Double? = null
    var checked = false
    var other = false
    logs.forEach { l ->
        val g = goals[l.goalId] ?: return@forEach
        when {
            g.isHabit -> if (l.done) checked = true
            GoalLogic.isLedger(g) && g.unit == "원" -> money = (money ?: 0.0) + l.items.sumOf { it.amount }
            else -> other = true
        }
    }
    val empty = money == null && !checked && !other && !date.isAfter(today) && date.toEpochDay() >= start
    return GoalCell(money, checked, other, empty)
}

@Composable
private fun ScheduleRow(
    s: Schedule,
    onClick: () -> Unit,
    onToggle: (Boolean) -> Unit,
    onAddToCalendar: () -> Unit,
    onShare: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    var menu by remember { mutableStateOf(false) }
    AppCard(onClick = onClick, modifier = Modifier.fillMaxWidth()) {
        Row(
            Modifier.padding(start = 16.dp, top = 14.dp, bottom = 14.dp, end = 6.dp).height(IntrinsicSize.Min),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.width(54.dp)) {
                Text(formatAmPm(s.startAt), style = MaterialTheme.typography.labelSmall, color = colors.onSurfaceVariant)
                Text(
                    formatClock(s.startAt),
                    style = MaterialTheme.typography.titleMedium,
                    color = if (s.done) colors.onSurfaceVariant else colors.onSurface,
                )
            }
            Box(
                Modifier.width(4.dp).fillMaxHeight().clip(RoundedCornerShape(2.dp))
                    .background(if (s.done) colors.outline else colors.primary)
            )
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    s.title,
                    style = MaterialTheme.typography.titleMedium,
                    textDecoration = if (s.done) TextDecoration.LineThrough else null,
                    color = if (s.done) colors.onSurfaceVariant else colors.onSurface,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                val meta = listOfNotNull(
                    if (s.remindBeforeMin >= 0) "🔔 ${remindLabel(s.remindBeforeMin)}" else null,
                    s.note.takeIf { it.isNotBlank() },
                ).joinToString(" · ")
                if (meta.isNotEmpty()) {
                    Text(
                        meta,
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            Checkbox(checked = s.done, onCheckedChange = onToggle)
            Box {
                IconButton(onClick = { menu = true }) {
                    Icon(Icons.Filled.MoreVert, contentDescription = "더보기", tint = colors.onSurfaceVariant)
                }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    DropdownMenuItem(
                        text = { Text("휴대폰 캘린더에 추가") },
                        leadingIcon = { Icon(Icons.Filled.EditCalendar, contentDescription = null) },
                        onClick = { menu = false; onAddToCalendar() },
                    )
                    DropdownMenuItem(
                        text = { Text("공유 (카카오톡 등)") },
                        leadingIcon = { Icon(Icons.Filled.Share, contentDescription = null) },
                        onClick = { menu = false; onShare() },
                    )
                }
            }
        }
    }
}

// ───────────────────────── 추가 / 수정 ─────────────────────────

@Composable
fun ScheduleEditScreen(id: Long, initialEpochDay: Long, onDone: () -> Unit) {
    val context = LocalContext.current
    val dao = LocalUserData.current.schedules
    val scope = rememberCoroutineScope()
    val isNew = id == 0L

    var original by remember { mutableStateOf<Schedule?>(null) }
    var loaded by rememberSaveable { mutableStateOf(false) }
    var title by rememberSaveable { mutableStateOf("") }
    var note by rememberSaveable { mutableStateOf("") }
    var epochDay by rememberSaveable {
        mutableLongStateOf(if (initialEpochDay >= 0) initialEpochDay else LocalDate.now().toEpochDay())
    }
    var minuteOfDay by rememberSaveable {
        mutableIntStateOf(((LocalTime.now().hour + 1) % 24) * 60) // 기본: 다음 정시
    }
    var remind by rememberSaveable { mutableIntStateOf(10) }
    var remindMenu by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var askDelete by remember { mutableStateOf(false) }

    LaunchedEffect(id) {
        if (!isNew) {
            val s = dao.get(id)
            original = s
            if (!loaded && s != null) {
                val dt = LocalDateTime.ofInstant(java.time.Instant.ofEpochMilli(s.startAt), ZoneId.systemDefault())
                title = s.title
                note = s.note
                epochDay = s.startAt.toLocalDate().toEpochDay()
                minuteOfDay = dt.hour * 60 + dt.minute
                remind = s.remindBeforeMin
            }
        }
        loaded = true
    }

    val date = LocalDate.ofEpochDay(epochDay)
    val time = LocalTime.of(minuteOfDay / 60, minuteOfDay % 60)

    fun save() {
        val t = title.trim()
        if (t.isEmpty()) {
            error = "제목을 입력해 주세요."
            return
        }
        val d = LocalDate.ofEpochDay(epochDay)
        val tm = LocalTime.of(minuteOfDay / 60, minuteOfDay % 60)
        val startAt = LocalDateTime.of(d, tm).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        scope.launch {
            val o = original
            val saved = if (o == null) {
                val s = Schedule(title = t, note = note.trim(), startAt = startAt, remindBeforeMin = remind)
                s.copy(id = dao.insert(s))
            } else {
                o.copy(title = t, note = note.trim(), startAt = startAt, remindBeforeMin = remind)
                    .also { dao.update(it) }
            }
            ReminderScheduler.schedule(context, saved)
            onDone()
        }
    }

    /** 말한 내용에서 날짜·시간·제목을 나눠 넣는다. 끝에 "저장"이라고 하면 바로 저장 */
    var voiceNote by remember { mutableStateOf<String?>(null) }
    fun applyVoice(heard: String) {
        var text = heard.trim()
        val saveWord = CommandHandler.SAVE_WORD.containsMatchIn(text)
        if (saveWord) text = text.replace(CommandHandler.SAVE_WORD, "").trim()
        if (text.isNotEmpty()) {
            val r = ScheduleParser.parse(text)
            r.date?.let { epochDay = it.toEpochDay() }
            r.time?.let { minuteOfDay = it.hour * 60 + it.minute }
            val t = r.title?.trim().orEmpty()
            if (t.isNotEmpty()) { title = t; error = null } else if (!r.hasWhen) title = text
            val parts = listOfNotNull(
                r.date?.let { formatDate(it) },
                r.time?.let { formatTime(LocalDateTime.of(LocalDate.now(), it).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()) },
                t.ifEmpty { null }?.let { "\"$it\"" },
            )
            voiceNote = if (r.hasWhen) "말씀하신 대로 넣었어요: " + parts.joinToString(" · ") else null
        }
        if (saveWord) save()
    }

    val speech = rememberSpeechController { heard -> applyVoice(heard) }
    val startMic = rememberWithMicPermission { speech.start() }
    // 말 끝이 "저장"이면 조금 기다렸다가 바로 마친다
    LaunchedEffect(speech.partial) {
        val p = speech.partial
        if (speech.listening && CommandHandler.SAVE_WORD.containsMatchIn(p)) {
            delay(600)
            if (speech.listening && speech.partial == p) speech.stop()
        }
    }

    Column(Modifier.fillMaxSize().imePadding()) {
        ScreenHeader(if (isNew) "일정 추가" else "일정 수정", onBack = onDone) {
            // 스크롤하지 않아도 보이게 위쪽에도 캘린더·공유 버튼
            val headerStart = LocalDateTime.of(date, time).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
            IconButton(onClick = {
                if (title.isBlank()) error = "제목을 입력해 주세요."
                else addToPhoneCalendar(context, title.trim(), note.trim(), headerStart)
            }) { Icon(Icons.Filled.EditCalendar, contentDescription = "휴대폰 캘린더에 추가") }
            IconButton(onClick = {
                if (title.isBlank()) error = "제목을 입력해 주세요."
                else shareSchedule(context, title.trim(), note.trim(), headerStart)
            }) { Icon(Icons.Filled.Share, contentDescription = "공유") }
            if (!isNew) IconButton(onClick = { askDelete = true }) {
                Icon(Icons.Filled.Delete, contentDescription = "삭제")
            }
        }
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            OutlinedTextField(
                value = title,
                onValueChange = { title = it; error = null },
                label = { Text("일정 제목") },
                singleLine = true,
                isError = error != null,
                supportingText = { error?.let { Text(it) } },
                trailingIcon = {
                    IconButton(onClick = { if (speech.listening) speech.stop() else startMic() }) {
                        Icon(
                            if (speech.listening) Icons.Filled.Stop else Icons.Filled.Mic,
                            contentDescription = "음성으로 입력",
                        )
                    }
                },
                modifier = Modifier.fillMaxWidth(),
            )
            if (speech.listening) Text("듣는 중… ${speech.partial}", color = MaterialTheme.colorScheme.primary)
            else voiceNote?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary) }
            if (isNew && !speech.listening && title.isEmpty()) Text(
                "🎤 \"내일 오후 3시 치과 저장\"처럼 말하면 날짜·시간·제목이 한 번에 들어가요.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = {
                    DatePickerDialog(
                        context,
                        { _, y, m, d -> epochDay = LocalDate.of(y, m + 1, d).toEpochDay() },
                        date.year, date.monthValue - 1, date.dayOfMonth,
                    ).show()
                }, modifier = Modifier.weight(1f)) { Text(formatDate(date)) }

                OutlinedButton(onClick = {
                    TimePickerDialog(
                        context,
                        { _, h, min -> minuteOfDay = h * 60 + min },
                        time.hour, time.minute, false,
                    ).show()
                }, modifier = Modifier.weight(1f)) {
                    val ms = LocalDateTime.of(date, time).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
                    Text(formatTime(ms))
                }
            }

            Box {
                OutlinedButton(onClick = { remindMenu = true }, modifier = Modifier.fillMaxWidth()) {
                    Icon(Icons.Filled.Notifications, contentDescription = null)
                    Spacer(Modifier.width(6.dp))
                    Text(remindLabel(remind))
                }
                DropdownMenu(expanded = remindMenu, onDismissRequest = { remindMenu = false }) {
                    remindOptions.forEach { (min, label) ->
                        DropdownMenuItem(text = { Text(label) }, onClick = { remind = min; remindMenu = false })
                    }
                }
            }

            OutlinedTextField(
                value = note,
                onValueChange = { note = it },
                label = { Text("메모 (선택)") },
                modifier = Modifier.fillMaxWidth().height(120.dp),
            )

            Button(
                onClick = { save() },
                modifier = Modifier.fillMaxWidth(),
            ) { Text("저장") }

            // 다른 캘린더·메신저로 보내기 (화면에 입력된 내용 기준)
            val currentStart = LocalDateTime.of(date, time).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(
                    onClick = {
                        if (title.isBlank()) error = "제목을 입력해 주세요."
                        else addToPhoneCalendar(context, title.trim(), note.trim(), currentStart)
                    },
                    modifier = Modifier.weight(1f),
                ) {
                    Icon(Icons.Filled.EditCalendar, contentDescription = null)
                    Spacer(Modifier.width(6.dp))
                    Text("휴대폰 캘린더에 추가")
                }
                OutlinedButton(
                    onClick = {
                        if (title.isBlank()) error = "제목을 입력해 주세요."
                        else shareSchedule(context, title.trim(), note.trim(), currentStart)
                    },
                    modifier = Modifier.weight(1f),
                ) {
                    Icon(Icons.Filled.Share, contentDescription = null)
                    Spacer(Modifier.width(6.dp))
                    Text("공유")
                }
            }
            Text(
                "삼성 캘린더·구글 캘린더에 넣거나, 카카오톡·문자로 일정을 보낼 수 있어요.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(16.dp))
        }
    }

    if (askDelete) {
        ConfirmDialog(
            title = "일정 삭제",
            text = "이 일정을 삭제할까요?",
            onConfirm = {
                askDelete = false
                val o = original
                scope.launch {
                    if (o != null) {
                        ReminderScheduler.cancel(context, o.id)
                        dao.delete(o)
                    }
                    onDone()
                }
            },
            onDismiss = { askDelete = false },
        )
    }
}
