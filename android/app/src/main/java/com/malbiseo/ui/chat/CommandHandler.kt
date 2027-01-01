package com.malbiseo.ui.chat

import android.content.Context
import com.malbiseo.data.UserData
import com.malbiseo.data.Memo
import com.malbiseo.data.Schedule
import com.malbiseo.data.Goal
import com.malbiseo.data.GoalLog
import com.malbiseo.ui.goal.GoalLogic
import com.malbiseo.ui.goal.GoalRecorder
import com.malbiseo.reminder.ReminderScheduler
import com.malbiseo.ui.Routes
import com.malbiseo.ui.common.endMillis
import com.malbiseo.ui.common.formatTime
import com.malbiseo.ui.common.startMillis
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

data class ChatMessage(val text: String, val fromUser: Boolean)

sealed interface CommandResult {
    data class Reply(val text: String) : CommandResult
    data class Navigate(val route: String, val text: String) : CommandResult
}

/** 기존 Flask handle_command() 를 옮기고 확장한 것 (iPhone AssistantView 와 같은 규칙) */
class CommandHandler(private val data: UserData, context: Context) {
    private val appContext = context.applicationContext

    /** 일정 추가 대화 상태: 제목을 묻는 중이거나, 저장할지 확인하는 중 */
    private var askingTitleFor: LocalDateTime? = null
    private var pendingSchedule: Schedule? = null
    /** "무엇을 메모할까요?" 다음 말을 메모로 저장 */
    private var awaitingMemo = false
    /** 말로 지우기: 몇 번째를 지울지 고르는 중 / 지울지 확인하는 중 */
    private var pendingDelete: DeleteTarget? = null

    private data class DeleteTarget(
        val memo: Boolean,
        val ids: List<Long>,
        val labels: List<String>,
        val choosing: Boolean,
    )

    /** 비서가 되물어서 대답을 기다리는 중인지 ("말비서" 없이 바로 듣는다) */
    val expectsAnswer: Boolean
        get() = askingTitleFor != null || pendingSchedule != null || awaitingMemo || pendingDelete != null

    /** 지금 보여줄 빠른 답 버튼 (null 이면 기본 명령) */
    val chips: List<String>?
        get() {
            pendingDelete?.let { d ->
                return if (d.choosing) (1..minOf(d.ids.size, 6)).map { "${it}번" } + listOf("전체", "취소")
                else listOf("네", "아니요")
            }
            return if (pendingSchedule != null) listOf("네", "아니요") else null
        }

    /**
     * [saveIntent]: 말 끝에 "저장"이라고 한 경우. 일정은 확인 없이 바로 저장하고,
     * 메모는 묻기·지우기로 보지 않고 저장으로 본다.
     */
    suspend fun handle(input: String, saveIntent: Boolean = false): CommandResult {
        val r = handleInner(input.trim(), saveIntent)
        // "… 저장"으로 끝난 일정 추가는 되묻지 않고 바로 저장
        if (saveIntent) pendingSchedule?.let { p ->
            pendingSchedule = null
            return save(p)
        }
        return r
    }

    private suspend fun handleInner(cmd: String, saveIntent: Boolean): CommandResult {
        // ── 말로 지우기 이어가기: "2번", "전체", "네" ──
        pendingDelete?.let { d ->
            pendingDelete = null
            if (NO.containsMatchIn(cmd)) return CommandResult.Reply("지우지 않았어요.")
            if (d.choosing) {
                if (ALL.containsMatchIn(cmd)) return doDelete(d, d.ids.indices.toList())
                val nums = pickNumbers(cmd).filter { it in 1..d.ids.size }
                if (nums.isNotEmpty()) return doDelete(d, nums.map { it - 1 })
                if (cmd.length <= 10) {
                    pendingDelete = d
                    return CommandResult.Reply("몇 번째인지 못 알아들었어요. \"1번\"처럼 번호를 말하거나 \"전체\", \"취소\"라고 말씀해 주세요.")
                }
            } else if (cmd.length <= 15 &&
                (YES.containsMatchIn(cmd) || ALL.containsMatchIn(cmd) || Regex("^\\s*(지워|삭제)").containsMatchIn(cmd))
            ) {
                return doDelete(d, d.ids.indices.toList())
            }
            // 그 밖의 말은 새 명령으로 처리
        }

        // ── 일정 추가 대화 이어가기 ──
        askingTitleFor?.let { at ->
            askingTitleFor = null
            if (NO.containsMatchIn(cmd)) return CommandResult.Reply("일정 추가를 취소했어요.")
            val title = cmd.trim().trimEnd('.', '!', '?').ifEmpty { "일정" }
            return confirm(Schedule(title = title, startAt = at.toMillis()), timeGuessed = false)
        }
        if (awaitingMemo) {
            awaitingMemo = false
            if (NO.containsMatchIn(cmd)) return CommandResult.Reply("메모를 취소했어요.")
            // "무엇을 메모할까요?" 다음에 "메모 내용 알려줘"처럼 물으면 저장하지 않고 답한다
            if (!saveIntent) memoQuery(cmd)?.let { return answerMemos(it) }
            return saveMemo(cmd)
        }
        pendingSchedule?.let { p ->
            pendingSchedule = null
            when {
                YES.containsMatchIn(cmd) && cmd.length <= 15 -> return save(p)
                NO.containsMatchIn(cmd) && cmd.length <= 15 -> return CommandResult.Reply("일정 추가를 취소했어요.")
                // 그 밖의 말은 새 명령으로 처리
            }
        }

        // ── 메모 알림: "내일 아침 7시에 우산 챙기라고 알려줘", "30분 뒤에 빨래 꺼내라고 알려줘", "알림 뭐 있어?" ──
        if (!saveIntent) {
            if (MemoRemindParser.isListQuery(cmd)) return listMemoReminders()
            MemoRemindParser.parse(cmd)?.let { return saveRemind(it) }
        }

        // ── 말로 지우기: "오늘 일정 삭제", "내일 3시 치과 일정 지워줘", "어제 메모 삭제" ──
        if (!saveIntent) startDelete(cmd)?.let { return it }

        // ── 메모 묻기: "메모 내용 알려줘", "최근 메모 읽어줘", "우유 들어간 메모 찾아줘" ──
        if (!saveIntent) memoQuery(cmd)?.let { return answerMemos(it) }

        // ── 메모: "메모 우유 사기" / "우유 사기 메모해 줘" → 바로 저장, "메모" → 무엇을 메모할지 묻기 ──
        memoContent(cmd)?.let { content ->
            if (content in listOf("화면", "목록", "보여 줘", "보여줘")) {
                return CommandResult.Navigate(Routes.MEMOS, "메모 화면으로 이동할게요.")
            }
            if (content.isEmpty()) {
                awaitingMemo = true
                return CommandResult.Reply("무엇을 메모할까요? 말씀해 주세요.")
            }
            return saveMemo(content)
        }

        // ── 아침 브리핑: "오늘 브리핑", "브리핑 해줘", "좋은 아침" ──
        if (!saveIntent && ("브리핑" in cmd || cmd.replace(" ", "").startsWith("좋은아침"))) {
            return CommandResult.Reply(com.malbiseo.briefing.Briefing.build(appContext, data).speech)
        }

        // ── 회의 할 일: "방금 회의 할 일 뭐야?" ──
        if (!saveIntent && "회의" in cmd && MEETING_TODO.containsMatchIn(cmd)) return meetingTodos()

        // ── 목표: "오늘 5만 원 저축했어", "운동했어", "몸무게 72키로", "목표 어때" ──
        if (!saveIntent) goalCommand(cmd)?.let { return it }

        // ── 일정 추가: "내일 오후 3시 치과 일정 추가" (메모 명령 다음, "회의 일정 추가"를 위해 회의보다 먼저) ──
        ScheduleParser.parseAddRequest(cmd)?.let { r -> return startAdd(r) }

        if ("회의" in cmd) {
            return if ("시작" in cmd || "녹음" in cmd || "기록" in cmd) {
                CommandResult.Navigate(Routes.MEETING_RECORD, "회의 기록을 시작할게요.")
            } else {
                CommandResult.Navigate(Routes.MEETINGS, "회의록 목록으로 이동할게요.")
            }
        }

        if ("일정" in cmd || "스케줄" in cmd) {
            val day = when {
                "오늘" in cmd -> LocalDate.now()
                "내일" in cmd -> LocalDate.now().plusDays(1)
                else -> null
            } ?: return CommandResult.Navigate(Routes.SCHEDULE, "일정 화면으로 이동할게요.")

            val label = if (day == LocalDate.now()) "오늘" else "내일"
            val list = data.schedules.listBetween(day.startMillis(), day.endMillis())
            return CommandResult.Reply(
                if (list.isEmpty()) "$label 일정은 없어요."
                else "$label 일정 ${list.size}개:\n" + list.joinToString("\n") {
                    "• ${formatTime(it.startAt)} ${it.title}" + if (it.done) " (완료)" else ""
                }
            )
        }

        if ("안녕" in cmd) return CommandResult.Reply("안녕하세요! 무엇을 도와드릴까요?")

        if ("시간" in cmd || "몇 시" in cmd) {
            val now = LocalDateTime.now().format(DateTimeFormatter.ofPattern("a h시 m분", Locale.KOREA))
            return CommandResult.Reply("현재 시간은 $now 입니다.")
        }

        if ("날짜" in cmd || "며칠" in cmd || "무슨 요일" in cmd) {
            val today = LocalDate.now().format(DateTimeFormatter.ofPattern("yyyy년 M월 d일 EEEE", Locale.KOREA))
            return CommandResult.Reply("오늘은 $today 입니다.")
        }

        return CommandResult.Reply(HELP)
    }

    // ───────── 일정 추가 ─────────

    private fun startAdd(r: ScheduleParser.Result): CommandResult {
        val now = LocalDateTime.now()
        if (!r.hasWhen && r.title == null) {
            return CommandResult.Reply(
                "어떤 일정을 언제로 추가할까요?\n예: \"내일 오후 3시 치과 일정 추가\", \"금요일 10시 반 주간 회의 잡아줘\""
            )
        }
        if (!r.hasWhen) {
            return CommandResult.Reply("\"${r.title}\" 일정을 언제로 할까요?\n예: \"내일 오후 3시 ${r.title} 일정 추가\"")
        }
        // 날짜만 있으면 오전 9시, 시간만 있으면 오늘(이미 지났으면 내일)
        val timeGuessed = r.time == null
        val time = r.time ?: LocalTime.of(9, 0)
        var date = r.date ?: now.toLocalDate()
        if (r.date == null && !LocalDateTime.of(date, time).isAfter(now)) date = date.plusDays(1)
        val at = LocalDateTime.of(date, time)

        if (r.title == null) {
            askingTitleFor = at
            return CommandResult.Reply("${describe(at)}에 무슨 일정인가요?")
        }
        return confirm(Schedule(title = r.title, startAt = at.toMillis()), timeGuessed)
    }

    private fun confirm(s: Schedule, timeGuessed: Boolean): CommandResult {
        pendingSchedule = s
        val guess = if (timeGuessed) "\n(시간을 말씀하지 않아 오전 9시로 정했어요)" else ""
        val past = if (s.startAt <= System.currentTimeMillis()) "\n(이미 지난 시간이에요)" else ""
        return CommandResult.Reply("${describe(s.startAt.toLocalDateTime())}, \"${s.title}\"$guess$past\n이대로 일정에 추가할까요? \"네\" 또는 \"아니요\"로 답해 주세요.")
    }

    private fun save(p: Schedule): CommandResult {
        val saved = p.copy(id = data.schedules.insert(p))
        ReminderScheduler.schedule(appContext, saved)
        val remind = if (saved.startAt - saved.remindBeforeMin * 60_000L > System.currentTimeMillis())
            " ${saved.remindBeforeMin}분 전에 알려 드릴게요." else ""
        val eve = if (ReminderScheduler.dayBeforeEnabled(appContext) &&
            saved.startAt.toLocalDateTime().toLocalDate().isAfter(LocalDate.now())
        ) " 전날 아침 8시에도 알려 드려요." else ""
        return CommandResult.Reply(
            "일정에 추가했어요.$remind$eve\n일정 화면에서 휴대폰 캘린더에 넣거나 카카오톡으로 공유할 수 있어요."
        )
    }

    // ───────── 목표 ─────────

    private suspend fun goalCommand(cmd: String): CommandResult? {
        if (listOf("일정", "스케줄", "메모", "회의", "약속").any { it in cmd }) return null
        val compact = cmd.replace(" ", "")
        val mentionsGoal = "목표" in cmd
        if (mentionsGoal && GOAL_ADD.containsMatchIn(cmd)) {
            return CommandResult.Navigate(Routes.goalEdit(0L), "목표 만들기 화면을 열게요.")
        }
        val goals = runCatching { data.goals.list() }.getOrDefault(emptyList())
        if (mentionsGoal && (GOAL_ASK.containsMatchIn(cmd) || compact == "목표")) {
            if (goals.isEmpty()) return CommandResult.Navigate(Routes.GOALS, "아직 목표가 없어요. 목표 화면에서 만들어 보세요.")
            val sb = StringBuilder("목표 ${goals.size}개 진행 상황이에요.")
            goals.forEach { g ->
                val p = GoalLogic.progress(g, data.goals.listLogs(g.id))
                val today = if (p.loggedToday) " ✓" else " (오늘 기록 전)"
                sb.append("\n• ${g.title}: ${GoalLogic.summary(g, p)}$today")
                GoalLogic.planText(g, p)?.let { sb.append("\n   $it") }
            }
            return CommandResult.Reply(sb.toString())
        }
        if (goals.isEmpty()) return if (mentionsGoal) CommandResult.Navigate(Routes.GOALS, "목표 화면으로 이동할게요.") else null

        val num = GoalLogic.parseNumber(cmd)
        val notDone = NOT_DONE.containsMatchIn(cmd)
        val candidates = goals.mapNotNull { g ->
            val score = goalScore(g, cmd, compact, num)
            val ok = if (g.isHabit) score >= 2 && (DONE_WORD.containsMatchIn(cmd) || notDone)
            else num != null && score > 0 && !notDone
            if (ok) g to score else null
        }.sortedByDescending { it.second }
        if (candidates.isEmpty()) return if (mentionsGoal) CommandResult.Navigate(Routes.GOALS, "목표 화면으로 이동할게요.") else null
        if (candidates.size > 1 && candidates[0].second == candidates[1].second) {
            return CommandResult.Reply(
                "어느 목표에 기록할까요? 목표 이름을 넣어서 다시 말씀해 주세요.\n" +
                    candidates.take(4).joinToString("\n") { "• ${it.first.title}" }
            )
        }
        val g = candidates[0].first
        if (g.isHabit && notDone) return CommandResult.Reply("괜찮아요! \"${g.title}\" 내일은 꼭 해 봐요 💪")

        val todayKey = GoalLogic.today()
        val before = data.goals.listLogs(g.id)
        val existing = before.firstOrNull { it.date == todayKey }
        // "병원비로 3만 원 뺐어" → 출금 −3만 원, 메모 "병원비"
        val withdraw = GoalLogic.isLedger(g) && WITHDRAW_WORD.containsMatchIn(cmd)
        val entryNote = if (GoalLogic.isLedger(g)) ENTRY_NOTE.find(cmd)?.groupValues?.get(1)?.trim()?.take(20).orEmpty() else ""
        val log = if (g.isHabit) {
            GoalRecorder.setHabit(appContext, data.goals, g, existing, done = true)
            GoalLog(g.id, todayKey, null, done = true, note = existing?.note.orEmpty())
        } else if (GoalLogic.isLedger(g)) {
            val amount = (num ?: 0.0) * if (withdraw) -1 else 1
            GoalRecorder.addEntry(appContext, data.goals, g, existing, todayKey, amount, entryNote)
        } else {
            GoalRecorder.recordNumber(appContext, data.goals, g, existing, num ?: 0.0)
        }
        val p = GoalLogic.progress(g, before.filter { it.date != todayKey } + log)
        val tail = GoalLogic.remaining(g, p)?.let { "\n$it" }.orEmpty() +
            GoalLogic.pace(g, p)?.let { "\n💡 $it" }.orEmpty()
        return CommandResult.Reply(
            when {
                g.isHabit -> "\"${g.title}\" 오늘 완료! 🔥 ${p.streak}일 연속이에요.$tail"
                g.cumulative -> {
                    val sum = log.items.sumOf { it.amount }
                    val what = if (withdraw) {
                        "−${GoalLogic.amount(num ?: 0.0, g.unit)} ${GoalLogic.outLabel(g.unit)}" +
                            (if (entryNote.isNotBlank()) "($entryNote)" else "") + "으로 적었어요."
                    } else {
                        "+${GoalLogic.amount(num ?: 0.0, g.unit)} ${GoalLogic.inLabel(g.unit)}했어요."
                    }
                    val today = "오늘 합계 ${GoalLogic.signed(sum, g.unit)}" +
                        GoalLogic.dayCompare(g, sum)?.let { " · $it" }.orEmpty()
                    val plan = GoalLogic.planText(g, p)?.let { "\n$it" }.orEmpty()
                    "\"${g.title}\"에 $what\n$today\n지금까지 ${GoalLogic.summary(g, p)}$plan$tail"
                }
                else -> "\"${g.title}\" 오늘 ${GoalLogic.amount(log.value ?: 0.0, g.unit)} 기록했어요.$tail"
            }
        )
    }

    /** 말이 이 목표 이야기인지 점수 (0 이면 아님) */
    private fun goalScore(g: Goal, cmd: String, compact: String, num: Double?): Int {
        var score = 0
        goalKeywords(g.title).forEach { if (it in compact) score += 2 }
        when (g.unit) {
            "원" -> {
                if (MONEY_WORD.containsMatchIn(cmd) || (WITHDRAW_WORD.containsMatchIn(cmd) && !WEIGHT_WORD.containsMatchIn(cmd))) score += 2
                if (num != null && Regex("\\d\\s*(억|만|천|백)?\\s*원").containsMatchIn(cmd)) score += 1
            }
            "kg" -> if (WEIGHT_WORD.containsMatchIn(cmd)) score += 2
            "" -> Unit
            else -> if (num != null && g.unit in compact) score += 1
        }
        return score
    }

    /** 목표 제목에서 찾을 말: "매일 운동하기" → [운동], "2년 안에 1억 모으기" → [모으] */
    private fun goalKeywords(title: String): List<String> =
        title.split(' ').mapNotNull { raw ->
            var w = raw.trim(',', '.', '!', '?', '"', '\'')
            if (w.any { it.isDigit() } || w in GOAL_NOISE) return@mapNotNull null
            w = stripParticle(w, GOAL_NOISE)
            for (suf in listOf("하기", "기")) if (w.endsWith(suf) && w.length > suf.length + 1) { w = w.dropLast(suf.length); break }
            if (w.length >= 2 && w !in GOAL_NOISE) w else null
        }

    // ───────── 메모 ─────────

    /** 메모 명령이면 내용(없으면 ""), 아니면 null */
    private fun memoContent(cmd: String): String? {
        val t = cmd.trim()
        if (t.startsWith("메모")) {
            return t.removePrefix("메모").trimStart(' ', ':', ',')
                .replace(MEMO_FILLER, "")
                .trim(' ', ':', ',', '.')
        }
        MEMO_SUFFIX.find(t)?.let { return it.groupValues[1].trim(' ', ',', '.') }
        return null
    }

    private fun saveMemo(raw: String): CommandResult {
        val content = raw.trim(' ', ',', '.')
        if (content.isEmpty()) return CommandResult.Reply("메모할 내용을 듣지 못했어요.")
        data.memos.insert(Memo(text = content))
        return CommandResult.Reply("메모했어요: \"$content\"")
    }

    // ───────── 회의 할 일 ─────────

    private suspend fun meetingTodos(): CommandResult {
        val m = data.meetings.latest() ?: return CommandResult.Reply("아직 회의록이 없어요. \"회의 시작\"이라고 말하면 기록을 시작해요.")
        val list = m.actions ?: com.malbiseo.ai.MeetingActions.extract(m.transcript, m.createdAt).also { data.meetings.setActions(m.id, it) }
        val shown = list.filter { it.status != "removed" }
        val name = m.title.ifBlank { "최근 회의" }
        if (shown.isEmpty()) return CommandResult.Reply("\"$name\"에서 할 일이나 다음 일정을 찾지 못했어요.")
        val left = shown.count { it.status != "added" }
        val lines = shown.joinToString("\n") { a ->
            val w = if (a.at > 0) " (${com.malbiseo.reminder.MemoReminder.label(a.at)})" else ""
            "• ${a.title}$w" + if (a.status == "added") " ✓" else ""
        }
        val tail = if (left > 0) "\n회의록 화면에서 버튼 한 번으로 일정·알림·메모에 넣을 수 있어요." else "\n모두 추가했어요."
        return CommandResult.Navigate(Routes.meeting(m.id), "\"$name\"에서 할 일 ${shown.size}개를 찾았어요.\n$lines$tail")
    }

    // ───────── 메모 알림 ─────────

    private fun saveRemind(r: MemoRemindParser.Result): CommandResult {
        val at = r.at ?: return CommandResult.Reply(
            "언제 알려 드릴까요?\n예: \"내일 아침 7시에 ${r.content} 알려줘\", \"30분 뒤에 알려줘\""
        )
        if (at <= System.currentTimeMillis()) {
            return CommandResult.Reply("${describe(at.toLocalDateTime())}은 이미 지난 시간이에요. 다시 말씀해 주세요.")
        }
        val memo = Memo(text = r.content, remindAt = at)
        val saved = memo.copy(id = data.memos.insert(memo))
        com.malbiseo.reminder.MemoReminder.schedule(appContext, saved)
        val guess = if (r.timeGuessed) "\n(시간을 말씀하지 않아 오전 9시로 정했어요)" else ""
        return CommandResult.Reply(
            "\"${r.content}\" 메모를 저장했어요. ${com.malbiseo.reminder.MemoReminder.label(at)}에 알려 드릴게요.$guess"
        )
    }

    private suspend fun listMemoReminders(): CommandResult {
        val now = System.currentTimeMillis()
        val list = data.memos.list().filter { (it.remindAt ?: 0) > now }.sortedBy { it.remindAt }
        if (list.isEmpty()) return CommandResult.Reply("남은 메모 알림이 없어요.\n\"내일 아침 7시에 우산 챙기라고 알려줘\"처럼 말해 보세요.")
        return CommandResult.Reply(
            "메모 알림 ${list.size}개가 남았어요.\n" + list.take(5).joinToString("\n") {
                "• ${com.malbiseo.reminder.MemoReminder.split(it.text).first} (${com.malbiseo.reminder.MemoReminder.label(it.remindAt ?: 0)})"
            }
        )
    }

    private data class MemoQuery(val keyword: String, val lastOnly: Boolean, val todayOnly: Boolean)

    /** 끝이 묻는 말이면 메모 조회 */
    private fun memoQuery(cmd: String): MemoQuery? {
        val t = cmd.trim()
        if ("메모" !in t) return null
        val m = MEMO_ASK.find(t) ?: return null
        var last = false
        var today = false
        val keep = mutableListOf<String>()
        for (raw in t.substring(0, m.range.first).split(' ')) {
            var w = raw.trim(',', '.', '?', '!', '"', '\'')
            if ("마지막" in w || w.startsWith("가장")) last = true
            if (w.startsWith("오늘")) today = true
            if (w in MEMO_NOISE) continue
            w = stripParticle(w, MEMO_NOISE)
            if (w.isEmpty() || w in MEMO_NOISE || w.startsWith("메모")) continue
            keep += w
        }
        return MemoQuery(keep.joinToString(" "), last, today)
    }

    private suspend fun answerMemos(q: MemoQuery): CommandResult {
        var list = data.memos.list()
        if (q.todayOnly) list = list.filter { it.createdAt.toLocalDateTime().toLocalDate() == LocalDate.now() }
        if (q.keyword.isNotEmpty()) list = list.filter { has(it.text, q.keyword) }
        val scope = if (q.todayOnly) "오늘 " else ""
        if (list.isEmpty()) {
            return CommandResult.Reply(
                if (q.keyword.isEmpty()) "${scope}저장된 메모가 없어요." else "\"${q.keyword}\"이(가) 들어간 ${scope}메모가 없어요."
            )
        }
        if (q.lastOnly) {
            val m = list.first()
            return CommandResult.Reply("가장 최근 메모예요. (${dateOf(m.createdAt)})\n${m.text}")
        }
        val shown = list.take(5)
        val sb = StringBuilder(
            if (q.keyword.isEmpty()) "${scope}메모가 ${list.size}개 있어요." else "\"${q.keyword}\" 메모가 ${list.size}개 있어요."
        )
        if (list.size > shown.size) sb.append(" 최근 ${shown.size}개를 알려 드릴게요.")
        shown.forEach { sb.append("\n• ${it.text} (${dateOf(it.createdAt)})") }
        return CommandResult.Reply(sb.toString())
    }

    // ───────── 말로 지우기 (일정은 그날 일정, 메모는 등록일 기준) ─────────

    private suspend fun startDelete(cmd: String): CommandResult? {
        if (!DELETE.containsMatchIn(cmd)) return null
        val isMemo = "메모" in cmd
        val isSchedule = listOf("일정", "스케줄", "약속", "미팅", "예약").any { it in cmd }
        if (!isMemo && !isSchedule) return null
        val all = ALL.containsMatchIn(cmd)
        val r = ScheduleParser.parse(cmd)
        val kw = deleteKeyword(r.title.orEmpty())
        val today = LocalDate.now()

        if (isMemo) {
            // 메모는 등록한 날짜 기준. 날짜도 찾을 말도 없으면 오늘 등록한 메모
            val last = "마지막" in cmd || "방금" in cmd
            var day = memoDay(cmd, r.date)
            if (day == null && kw.isEmpty() && !last) day = today
            var list = data.memos.list()
            if (day != null) list = list.filter { it.createdAt.toLocalDateTime().toLocalDate() == day }
            if (kw.isNotEmpty()) list = list.filter { has(it.text, kw) }
            list = if (last) list.take(1) else list.sortedBy { it.createdAt }
            val labels = list.map { m ->
                val text = if (m.text.length > 30) m.text.take(30) + "…" else m.text
                val at = if (day == null) "${dateOf(m.createdAt)} ${formatTime(m.createdAt)}" else formatTime(m.createdAt)
                "\"$text\" ($at)"
            }
            return offerDelete(true, list.map { it.id }, labels, day?.let { DAY_FMT.format(it) }.orEmpty(), all)
        }

        // 일정: 말한 날(없으면 오늘)의 일정. 시간·제목을 말하면 그것만
        val day = r.date ?: today
        var list = data.schedules.listBetween(day.startMillis(), day.endMillis()).sortedBy { it.startAt }
        r.time?.let { t ->
            list = list.filter {
                val lt = it.startAt.toLocalDateTime().toLocalTime()
                lt.hour == t.hour && (t.minute == 0 || lt.minute == t.minute)
            }
        }
        var whenText = DAY_FMT.format(day)
        if (kw.isNotEmpty()) {
            list = list.filter { has(it.title, kw) }
            // 날짜를 안 말했으면 앞으로의 일정에서 찾는다 ("치과 일정 취소해 줘")
            if (list.isEmpty() && r.date == null) {
                list = data.schedules.upcoming(today.startMillis())
                    .filter { has(it.title, kw) }.sortedBy { it.startAt }
                whenText = ""
            }
        }
        val labels = list.map { s ->
            (if (whenText.isEmpty()) "${dateOf(s.startAt)} " else "") + "${formatTime(s.startAt)} ${s.title}"
        }
        return offerDelete(false, list.map { it.id }, labels, whenText, all)
    }

    private fun offerDelete(memo: Boolean, ids: List<Long>, labels: List<String>, whenText: String, all: Boolean): CommandResult {
        val noun = if (memo) "메모" else "일정"
        val subj = if (memo) "메모가" else "일정이"
        val obj = if (memo) "메모를" else "일정을"
        val head = if (whenText.isEmpty()) "" else "$whenText "
        if (ids.isEmpty()) {
            return CommandResult.Reply(
                if (whenText.isEmpty()) "지울 ${noun}를 찾지 못했어요." else "${whenText}에는 지울 $subj 없어요."
            )
        }
        if (ids.size == 1) {
            pendingDelete = DeleteTarget(memo, ids, labels, choosing = false)
            return CommandResult.Reply("$head${labels[0]} $obj 지울까요?")
        }
        if (all) {
            pendingDelete = DeleteTarget(memo, ids, labels, choosing = false)
            return CommandResult.Reply("$head$noun ${ids.size}개를 모두 지울까요?")
        }
        pendingDelete = DeleteTarget(memo, ids, labels, choosing = true)
        val sb = StringBuilder("$head$subj ${ids.size}개 있어요.")
        labels.forEachIndexed { i, l -> sb.append("\n${i + 1}. $l") }
        sb.append("\n몇 번째를 지울까요? 다 지우려면 \"전체\"라고 말씀해 주세요.")
        return CommandResult.Reply(sb.toString())
    }

    private suspend fun doDelete(d: DeleteTarget, idx: List<Int>): CommandResult {
        val ids = idx.map { d.ids[it] }
        if (d.memo) {
            val memos = data.memos.list().associateBy { it.id }
            ids.forEach { id ->
                memos[id]?.let {
                    com.malbiseo.reminder.MemoReminder.cancel(appContext, it.id)
                    data.memos.delete(it)
                }
            }
        } else {
            ids.forEach { id ->
                data.schedules.get(id)?.let {
                    data.schedules.delete(it)
                    ReminderScheduler.cancel(appContext, it.id)
                }
            }
        }
        val noun = if (d.memo) "메모" else "일정"
        return CommandResult.Reply(
            if (ids.size == 1) "${d.labels[idx[0]]} ${if (d.memo) "메모를" else "일정을"} 지웠어요."
            else "$noun ${ids.size}개를 지웠어요."
        )
    }

    /** 메모 등록일: "어제", "그저께", "12월 3일", "월요일"(지난) — 말하지 않으면 null */
    private fun memoDay(cmd: String, parsed: LocalDate?): LocalDate? {
        val today = LocalDate.now()
        if ("그저께" in cmd || "그제" in cmd) return today.minusDays(2)
        if ("어제" in cmd) return today.minusDays(1)
        var d = parsed ?: return null
        if (d.isAfter(today)) {   // 메모는 지난 날짜로 본다
            d = when {
                "요일" in cmd -> d.minusDays(7)
                "월" in cmd -> d.minusYears(1)
                else -> d.minusMonths(1)
            }
        }
        return d
    }

    /** 지울 대상을 찾을 말 ("치과 일정 지워줘" → "치과") */
    private fun deleteKeyword(raw: String): String =
        raw.split(' ').mapNotNull { part ->
            var w = part.trim(',', '.', '?', '!', '"', '\'')
            if (w in DELETE_NOISE) return@mapNotNull null
            w = stripParticle(w, DELETE_NOISE)
            if (w.isEmpty() || w in DELETE_NOISE || DELETE.containsMatchIn(w)) null else w
        }.joinToString(" ")

    /** "2번", "두 번째", "1번 3번" → [2], [1, 3] */
    private fun pickNumbers(text: String): List<Int> {
        val out = LinkedHashSet<Int>()
        ORDINAL.findAll(text).forEach { m ->
            val w = m.groupValues[1]
            (w.toIntOrNull() ?: ORD_MAP[w])?.let { out += it }
        }
        if (out.isEmpty()) Regex("\\d{1,2}").findAll(text).forEach { out += it.value.toInt() }
        if (out.isEmpty()) {
            val w = text.trim(' ', '.', '!', '?', '요')
            mapOf("하나" to 1, "둘" to 2, "셋" to 3, "넷" to 4, "다섯" to 5)[w]?.let { out += it }
        }
        return out.toList()
    }

    // ───────── 도우미 ─────────

    /** 조사 떼기: "우유가" → "우유". "포도", "회의"처럼 원래 그렇게 끝나는 짧은 낱말은 그대로 둔다 */
    private fun stripParticle(w: String, noise: Set<String>): String {
        for (p in PARTICLES) if (w.endsWith(p)) {
            val base = w.dropLast(p.length)
            if (base in noise || base.startsWith("메모") || base.length >= 2) return base
        }
        return w
    }

    private fun has(text: String, kw: String) =
        text.replace(" ", "").contains(kw.replace(" ", ""), ignoreCase = true)

    private fun dateOf(ms: Long) = DAY_FMT.format(ms.toLocalDateTime())
    private fun describe(at: LocalDateTime): String = at.format(DESCRIBE_FMT)
    private fun LocalDateTime.toMillis() = atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
    private fun Long.toLocalDateTime() =
        LocalDateTime.ofInstant(Instant.ofEpochMilli(this), ZoneId.systemDefault())

    companion object {
        private val YES = Regex("^\\s*(네|넵|예|응|어|그래|좋아|맞아|오케이|ok|okay|저장|추가|확인|ㅇㅇ|ㅇㅋ)(?=$|\\s|[.!~,]|요|해|야|지)", RegexOption.IGNORE_CASE)
        private val NO = Regex("^\\s*(아니|아뇨|노|취소|됐어|안\\s*해|하지\\s*마|ㄴㄴ)(?=$|\\s|[.!~,]|요|야|오|해)")
        private val DESCRIBE_FMT = DateTimeFormatter.ofPattern("M월 d일 (E) a h:mm", Locale.KOREA)
        private val DAY_FMT = DateTimeFormatter.ofPattern("M월 d일 (E)", Locale.KOREA)

        private val DELETE = Regex("(삭제|지워|지우|없애|빼\\s*줘|취소\\s*해)")
        private val ALL = Regex("(전체|전부|모두|몽땅|^\\s*다(?=$|\\s|[.!요])|다\\s*(지워|지우|삭제))")
        private val ORDINAL = Regex("(\\d{1,2}|첫|한|하나|두|둘|세|셋|네|넷|다섯|여섯|일곱|여덟|아홉|열|일|이|삼|사|오|육|칠|팔|구|십)\\s*(?:번\\s*째|번째|번|째)")
        private val ORD_MAP = mapOf(
            "첫" to 1, "한" to 1, "하나" to 1, "일" to 1, "두" to 2, "둘" to 2, "이" to 2, "세" to 3, "셋" to 3, "삼" to 3,
            "네" to 4, "넷" to 4, "사" to 4, "다섯" to 5, "오" to 5, "여섯" to 6, "육" to 6, "일곱" to 7, "칠" to 7,
            "여덟" to 8, "팔" to 8, "아홉" to 9, "구" to 9, "열" to 10, "십" to 10,
        )
        private val DELETE_NOISE = setOf(
            "삭제", "삭제해", "삭제해줘", "삭제하기", "지워", "지워줘", "지우기", "지워요", "없애", "없애줘",
            "빼줘", "취소", "취소해", "취소해줘", "해줘", "줘", "좀", "일정", "스케줄", "약속", "메모", "전체", "전부", "모두", "다", "마지막",
            "방금", "어제", "그제", "그저께", "등록한", "저장한", "쓴", "적은", "거", "것", "있는", "들어간", "관련", "관련된",
        )

        private val MEMO_FILLER = Regex("^(?:\\s*(?:저장|해\\s*줘|해|좀|남겨\\s*줘|해\\s*두기|하기)(?=$|[\\s,:.])[\\s,:.]*)+")
        private val MEMO_SUFFIX = Regex("^(.+?)\\s*(?:이?라고\\s*)?메모(?:\\s*(?:좀|해\\s*줘|해|저장|남겨\\s*줘|해\\s*둬|하기))*\\s*[.!]?$")
        private val MEMO_ASK = Regex("\\s*(알려\\s*줘|알려\\s*줄래|알려\\s*주세요|알려|보여\\s*줘|보여\\s*주세요|보여|읽어\\s*줘|읽어\\s*주세요|읽어|말해\\s*줘|들려\\s*줘|뭐\\s*였지|뭐\\s*였어|뭐\\s*야|뭐가\\s*있어|뭐\\s*있어|뭐|있어|있나|있니|확인\\s*해\\s*줘|확인해|확인|몇\\s*개야|몇\\s*개\\s*있어|몇\\s*개|찾아\\s*줘|찾아|검색\\s*해\\s*줘|검색)\\s*[?.!~]*\\s*$")
        private val MEMO_NOISE = setOf(
            "메모", "메모들", "메모장", "내용", "목록", "전부", "다", "모두", "좀", "최근", "최근에", "요즘",
            "마지막", "마지막으로", "지금까지", "저장한", "저장된", "저장했던", "쓴", "적은", "남긴", "내가", "어떤", "무슨", "뭐",
            "들어간", "있는", "관련", "관련된", "했던", "오늘", "오늘의", "가장", "제일", "한", "그", "거", "것", "는지", "인지", "다시",
        )
        private val PARTICLES = listOf("에서", "중에", "에는", "이랑", "랑", "을", "를", "은", "는", "이", "가", "에", "의", "도", "만", "들")

        private val GOAL_ADD = Regex("(추가|만들|새로|세우|설정)")
        private val GOAL_ASK = Regex("(어때|어떻게|알려|보여|얼마|진행|현황|상황|확인|몇)")
        private val DONE_WORD = Regex("(했어|했다|했음|했습니다|했어요|완료|성공|지켰|끝냈|끝났|달성|체크|했지|함$|다녀왔|갔다\\s*왔)")
        private val NOT_DONE = Regex("(안\\s*했|못\\s*했|실패|안\\s*지켰|못\\s*지켰)")
        private val MONEY_WORD = Regex("(저축|저금|모았|모음|모아|입금|넣었|적금|벌었|아꼈)")
        private val MEETING_TODO = Regex("(할\\s*일|해야\\s*할|액션|할\\s*거|숙제|뭐\\s*하기로)")
        private val WITHDRAW_WORD = Regex("(뺐|뺌|빼서|빼 ?썼|출금|인출|꺼냈|꺼내|찾아 ?썼|지출|썼|쓴|사용했|결제|샀|냈|나갔|소비)")
        /** "병원비로 3만 원 뺐어" 에서 "병원비" */
        private val ENTRY_NOTE = Regex("^\\s*(?:오늘\\s*)?([^\\d\\s]{1,15}?)(?:으로|로)\\s+\\d")
        private val WEIGHT_WORD = Regex("(kg|키로|킬로|체중|몸무게)", RegexOption.IGNORE_CASE)
        private val GOAL_NOISE = setOf("목표", "매일", "하루", "안에", "동안", "까지", "이내", "꾸준히", "나는", "난", "올해", "내년", "되기", "만들기")

        const val HELP = "잘 못 알아들었어요. 다시 말씀해 주세요.\n예: \"메모 우유 사기\", \"내일 3시 치과 일정 추가\", \"오늘 일정\", \"오늘 5만 원 저축했어\""

        /** 말 끝의 마침말 "저장" ("저장해", "저장해 줘" 포함) */
        val SAVE_WORD = Regex("\\s*저장(\\s*해(\\s*줘)?|하기|해요)?\\s*[.!?。]*\\s*$")
    }
}
