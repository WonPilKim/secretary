package com.malbiseo.ui.goal

import android.content.Context
import com.malbiseo.data.Goal
import com.malbiseo.data.GoalEntry
import com.malbiseo.data.GoalLog
import com.malbiseo.data.GoalRepository
import com.malbiseo.reminder.GoalReminder
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import kotlin.math.abs
import kotlin.math.roundToLong

/** 목표 진행 상황 계산과 숫자 표시 (iPhone GoalLogic 과 같은 규칙) */
object GoalLogic {
    fun today(): String = LocalDate.now().toString()

    data class Progress(
        /** 0.0 ~ 1.0 */
        val ratio: Double,
        /** 숫자 목표: 지금 값 (저축 합계 또는 최근 체중). 매일 체크: 한 날 수 */
        val current: Double,
        /** 매일 체크: 오늘까지 이어서 한 날 수 */
        val streak: Int,
        val loggedToday: Boolean,
    )

    /** 상세 페이지 칸용 숫자 (단위 없이): 136,700 / 3.5 */
    fun plainAmount(v: Double): String {
        val a = abs(v)
        val body = if (a == Math.floor(a)) formatInput(a.toLong().toString()) else "%.1f".format(a)
        return (if (v < 0) "−" else "") + body
    }

    /** 단위 없이 부호 붙인 숫자: +150,000 / −42,000 */
    fun signedPlain(v: Double): String = (if (v > 0) "+" else if (v < 0) "−" else "±") + plainAmount(abs(v))

    /** 큰 숫자 표시: 원이면 −149,510원, 나머지는 amount 그대로 */
    fun total(v: Double, unit: String): String = if (unit == "원") plainAmount(v) + "원" else amount(v, unit)

    // ── 은행 내역식 가계부 ──

    /** 새 내역 시각: 오늘이면 지금, 지난 날짜면 그날 지금 시각 (날짜별 정렬이 맞도록) */
    fun entryTime(date: String): Long =
        if (date == today()) System.currentTimeMillis() else moveTime(System.currentTimeMillis(), date)

    /** 시각(시:분:초)은 그대로 두고 날짜만 바꾼다 */
    fun moveTime(at: Long, date: String): Long {
        val zone = java.time.ZoneId.systemDefault()
        val time = java.time.Instant.ofEpochMilli(at).atZone(zone).toLocalTime()
        return LocalDate.parse(date).atTime(time).atZone(zone).toInstant().toEpochMilli()
    }

    /** 은행 내역 한 줄: balance 는 이 내역까지 반영한 잔액 */
    data class LedgerRow(val log: GoalLog, val index: Int, val entry: GoalEntry, val balance: Double) {
        val key: String get() = "${log.date}#$index#${entry.at}"
        /** 그날 적은 내역이면 시각 (지난 날짜를 나중에 적었으면 null) */
        val timeText: String?
            get() {
                val t = java.time.Instant.ofEpochMilli(entry.at).atZone(java.time.ZoneId.systemDefault())
                return if (t.toLocalDate().toString() == log.date) "%02d:%02d".format(t.hour, t.minute) else null
            }
    }

    /** 오래된 것부터 잔액을 쌓고, 최신이 위로 오게 돌려준다 */
    fun statement(goal: Goal, logs: List<GoalLog>): List<LedgerRow> {
        val flat = logs.filter { it.goalId == goal.id }
            .flatMap { log -> log.items.mapIndexed { i, e -> Triple(log, i, e) } }
            .sortedWith(compareBy({ it.first.date }, { it.third.at }))
        var bal = 0.0
        return flat.map { (log, i, e) -> bal += e.amount; LedgerRow(log, i, e, bal) }.reversed()
    }

    fun progress(goal: Goal, logs: List<GoalLog>): Progress {
        val mine = logs.filter { it.goalId == goal.id }
        val todayKey = today()
        if (goal.isHabit) {
            val doneDays = mine.filter { it.done }.map { it.date }.toSet()
            val ratio = if (goal.target > 0) doneDays.size / goal.target else 0.0
            return Progress(ratio.coerceIn(0.0, 1.0), doneDays.size.toDouble(), streak(doneDays), todayKey in doneDays)
        }
        val withValue = mine.filter { it.value != null }
        val loggedToday = withValue.any { it.date == todayKey }
        if (goal.cumulative) {
            val total = withValue.sumOf { it.value ?: 0.0 }
            val ratio = if (goal.target > 0) total / goal.target else 0.0
            return Progress(ratio.coerceIn(0.0, 1.0), total, 0, loggedToday)
        }
        val latest = withValue.maxByOrNull { it.date }?.value ?: goal.startValue
        val span = goal.target - goal.startValue
        val ratio = if (span == 0.0) (if (latest == goal.target) 1.0 else 0.0) else (latest - goal.startValue) / span
        return Progress(ratio.coerceIn(0.0, 1.0), latest, 0, loggedToday)
    }

    /** 오늘(오늘 안 했으면 어제)부터 거꾸로 이어서 한 날 수 */
    fun streak(doneDays: Set<String>): Int {
        var d = LocalDate.now()
        if (d.toString() !in doneDays) d = d.minusDays(1)
        var n = 0
        while (d.toString() in doneDays) { n++; d = d.minusDays(1) }
        return n
    }

    /** "D-123", "오늘 마감", "기한 지남", 기한 없으면 null */
    fun dDay(goal: Goal): String? {
        if (goal.endEpochDay < 0) return null
        val left = ChronoUnit.DAYS.between(LocalDate.now(), LocalDate.ofEpochDay(goal.endEpochDay))
        return when {
            left > 0 -> "D-$left"
            left == 0L -> "오늘 마감"
            else -> "기한 지남"
        }
    }

    /** 한 줄 요약: "3,200만 / 1억 원 · 32%", "72.5kg (목표 65kg) · 40%", "🔥 3일 연속 · 총 12일" */
    fun summary(goal: Goal, p: Progress): String {
        val pct = (p.ratio * 100).toInt()
        if (goal.isHabit) {
            val total = if (goal.target > 0) "총 ${p.current.toInt()} / ${goal.target.toInt()}일 · $pct%" else "총 ${p.current.toInt()}일"
            return if (p.streak > 0) "🔥 ${p.streak}일 연속 · $total" else total
        }
        return if (goal.cumulative) {
            "${amount(p.current, goal.unit, withUnit = false)} / ${amount(goal.target, goal.unit)} · $pct%"
        } else {
            "${amount(p.current, goal.unit)} (목표 ${amount(goal.target, goal.unit)}) · $pct%"
        }
    }

    /** 남은 양 안내: "목표까지 6,800만 원 남았어요" */
    fun remaining(goal: Goal, p: Progress): String? {
        if (p.ratio >= 1.0 && (!goal.isHabit || goal.target > 0)) return "목표 달성! 🎉"
        if (goal.isHabit) return null
        val left = if (goal.cumulative) goal.target - p.current else abs(goal.target - p.current)
        return "목표까지 ${amount(left, goal.unit)} 남았어요"
    }

    /** 숫자 표시. 원은 "1억 2,500만 원"처럼, 나머지는 소수점 한 자리까지 */
    fun amount(v: Double, unit: String, withUnit: Boolean = true): String {
        val u = if (withUnit && unit.isNotEmpty()) unit else ""
        if (unit == "원") {
            val n = v.roundToLong()
            val sign = if (n < 0) "-" else ""
            val a = abs(n)
            val eok = a / 100_000_000
            val man = (a % 100_000_000) / 10_000
            val rest = a % 10_000
            val parts = mutableListOf<String>()
            if (eok > 0) parts += "%,d억".format(eok)
            if (man > 0) parts += "%,d만".format(man)
            if (rest > 0 || parts.isEmpty()) parts += "%,d".format(rest)
            val text = sign + parts.joinToString(" ")
            return if (u.isEmpty()) text else "$text 원"
        }
        val text = if (v == Math.floor(v)) "%,d".format(v.toLong()) else "%,.1f".format(v)
        return text + u
    }

    /** 금액을 한글 단위로: 32,500,000 → "3천2백5십만 원", 100,000,000 → "1억 원" */
    fun koreanMoney(v: Double): String {
        val n = abs(v.roundToLong())
        val eok = n / 100_000_000
        val man = (n % 100_000_000) / 10_000
        val rest = n % 10_000
        val parts = mutableListOf<String>()
        if (eok > 0) parts += (if (eok < 10_000) group4(eok) else "%,d".format(eok)) + "억"
        if (man > 0) parts += group4(man) + "만"
        if (rest > 0) parts += group4(rest)
        if (parts.isEmpty()) parts += "0"
        return (if (v < 0) "-" else "") + parts.joinToString(" ") + " 원"
    }

    /** 0~9999 → "3천2백5십", "5백", "1천" */
    private fun group4(x: Long): String = buildString {
        val th = x / 1000
        val h = (x / 100) % 10
        val t = (x / 10) % 10
        val o = x % 10
        if (th > 0) append("${th}천")
        if (h > 0) append("${h}백")
        if (t > 0) append("${t}십")
        if (o > 0) append(o)
    }

    /** 입력칸 숫자에 천 단위 쉼표 ("32500000" → "32,500,000"). 숫자만 있을 때만 바꾼다 */
    fun formatInput(raw: String): String {
        val digits = raw.replace(",", "")
        if (digits.isEmpty() || !digits.all { it.isDigit() } || digits.length > 15) return raw
        return "%,d".format(digits.toLong())
    }

    /** 입력값 미리보기: 원이면 한글 금액, 아니면 단위 붙인 숫자 */
    fun preview(v: Double, unit: String): String = if (unit == "원") koreanMoney(v) else amount(v, unit)

    /**
     * 기한까지 얼마씩 해야 하는지.
     * 쌓아가기: "남은 731일 동안 하루 13만 6,800 원씩 모으면 돼요 (한 달 약 411만 원)"
     * 현재 값(체중): "남은 180일 동안 일주일에 0.3kg씩 줄이면 돼요"
     */
    // ── 가계부 (쌓아가기 목표) ──

    /** 입금·출금으로 적는 목표인지 */
    fun isLedger(g: Goal): Boolean = !g.isHabit && g.cumulative

    /** 목표를 만든 날 (epochDay) */
    fun startDay(g: Goal): Long =
        if (g.createdAt <= 0L) LocalDate.now().toEpochDay()
        else java.time.Instant.ofEpochMilli(g.createdAt).atZone(java.time.ZoneId.systemDefault()).toLocalDate().toEpochDay()

    private fun totalDays(g: Goal): Long = (g.endEpochDay - startDay(g) + 1).coerceAtLeast(1)

    /** 하루 기준 = 목표 ÷ 기간 (원은 100원 단위로 올림). 기한이 없으면 null */
    fun dailyBase(g: Goal): Double? {
        if (!isLedger(g) || g.endEpochDay < 0 || g.target <= 0) return null
        val raw = g.target / totalDays(g)
        return if (g.unit == "원") kotlin.math.ceil(raw / 100) * 100 else kotlin.math.ceil(raw * 10) / 10
    }

    /** 오늘이 목표 며칠째인지 (1부터) */
    fun dayNumber(g: Goal): Long =
        (LocalDate.now().toEpochDay() - startDay(g) + 1).coerceIn(1, totalDays(g))

    /** 오늘까지 계획한 누적 값 */
    fun planned(g: Goal): Double? = dailyBase(g)?.let { minOf(g.target, it * dayNumber(g)) }

    private fun verb(g: Goal) = if (g.unit == "원") "모았어요" else "했어요"

    /** "👍 계획보다 41만 6,000원 앞서 있어요" */
    fun planText(g: Goal, p: Progress): String? {
        val plan = planned(g) ?: return null
        val diff = p.current - plan
        return when {
            diff > 0 -> "👍 계획보다 ${amount(diff, g.unit)} 앞서 있어요"
            diff < 0 -> "계획보다 ${amount(-diff, g.unit)} 뒤처져 있어요"
            else -> "계획대로 가고 있어요 👍"
        }
    }

    /** 그날 합계를 기준과 비교: "기준보다 1만 3,200원 더 모았어요 🎉" */
    fun dayCompare(g: Goal, sum: Double): String? {
        val base = dailyBase(g) ?: return null
        val diff = sum - base
        return when {
            diff > 0 -> "기준보다 ${amount(diff, g.unit)} 더 ${verb(g)} 🎉"
            diff == 0.0 -> "기준만큼 ${verb(g)} 👍"
            sum > 0 -> "기준까지 ${amount(-diff, g.unit)} 남았어요"
            else -> "기준보다 ${amount(-diff, g.unit)} 부족해요"
        }
    }

    /** 가계부 숫자: +150,000원 / −50,000원 / +3.5km */
    fun signed(v: Double, unit: String): String {
        val sign = when {
            v > 0 -> "+"
            v < 0 -> "−"
            else -> "±"
        }
        val body = if (unit == "원") formatInput(abs(v).roundToLong().toString()) + "원" else amount(abs(v), unit)
        return sign + body
    }

    /** 달력 칸용 짧은 숫자: +15만, −2만, +1.2억, +3,000 */
    fun compact(v: Double): String {
        val sign = if (v < 0) "−" else "+"
        val a = abs(v)
        fun trim(x: Double) = if (x == kotlin.math.floor(x)) x.toLong().toString() else String.format(java.util.Locale.US, "%.1f", x).trimEnd('0').trimEnd('.')
        return sign + when {
            a >= 100_000_000 -> trim(kotlin.math.round(a / 10_000_000) / 10) + "억"
            a >= 10_000 -> trim(kotlin.math.round(a / 1_000) / 10) + "만"
            else -> formatInput(a.roundToLong().toString())
        }
    }

    /** 이번 달 기준 합계 = 하루 기준 × 이번 달 중 목표 기간에 든 날 수 */
    fun monthBase(g: Goal, month: java.time.YearMonth): Double? {
        val base = dailyBase(g) ?: return null
        val from = maxOf(month.atDay(1).toEpochDay(), startDay(g))
        val to = minOf(month.atEndOfMonth().toEpochDay(), g.endEpochDay)
        return if (to < from) 0.0 else base * (to - from + 1)
    }

    /** 이 날 기록이 의미가 있는지 (빈 기록 제외) */
    fun hasRecord(g: Goal, log: GoalLog): Boolean = if (g.isHabit) log.done else log.value != null

    /** 입금·출금 버튼 이름 */
    fun inLabel(unit: String) = if (unit == "원") "입금" else "더하기"
    fun outLabel(unit: String) = if (unit == "원") "출금" else "빼기"

    // ── 단위별 입력 문구 ──

    /** 목표 칸 제목: 원이면 "얼마를 모으시겠어요?", kg면 "목표 체중을 입력하세요" */
    fun targetLabel(unit: String, cumulative: Boolean): String = when {
        !cumulative && unit == "kg" -> "목표 체중은 몇 kg인가요?"
        !cumulative && unit.isEmpty() -> "목표는 얼마인가요?"
        !cumulative -> "목표는 몇 ${unit}인가요?"
        unit == "원" -> "얼마를 모으시겠어요?"
        unit == "km" -> "모두 몇 km를 달리시겠어요?"
        unit == "쪽" -> "모두 몇 쪽을 읽으시겠어요?"
        unit == "회" -> "모두 몇 번 하시겠어요?"
        else -> "목표를 숫자로 입력하세요"
    }

    /** 현재 값 방식: 쌓아가기처럼 단위마다 묻는 말을 다르게 (원은 쓰지 않는다) */
    val cumulativeUnits = listOf("원", "km", "쪽", "회")
    val currentUnits = listOf("kg", "%", "cm", "점")

    fun startLabel(unit: String): String = when (unit) {
        "kg" -> "지금 체중은 몇 kg인가요?"
        "%" -> "지금 몇 %인가요? (예: 체지방률)"
        "cm" -> "지금 몇 cm인가요? (예: 허리둘레)"
        "점" -> "지금 몇 점인가요?"
        "" -> "지금은 얼마인가요?"
        else -> "지금 몇 ${unit}인가요?"
    }

    fun startPlaceholder(unit: String): String = when (unit) {
        "kg" -> "예: 75"
        "%" -> "예: 28"
        "cm" -> "예: 85"
        "점" -> "예: 70"
        else -> "예: 10"
    }

    fun targetPlaceholder(unit: String, cumulative: Boolean): String = when {
        !cumulative && unit == "kg" -> "예: 65"
        !cumulative && unit == "%" -> "예: 20"
        !cumulative && unit == "cm" -> "예: 78"
        !cumulative && unit == "점" -> "예: 90"
        !cumulative -> "예: 20"
        unit == "원" -> "예: 100,000,000"
        unit == "쪽" -> "예: 3,000"
        else -> "예: 100"
    }

    /** 현재 값 방식에서 시작→목표 차이: "10kg 감량 목표예요" */
    fun changeHint(start: Double?, target: Double?, unit: String): String? {
        if (start == null || target == null || start == target) return null
        val diff = amount(kotlin.math.abs(target - start), unit)
        if (unit == "kg") return if (target < start) "$diff 감량 목표예요" else "$diff 증량 목표예요"
        return if (target < start) "$diff 줄이는 목표예요" else "$diff 늘리는 목표예요"
    }

    /** 오늘 기록 칸 제목 */
    fun todayLabel(g: Goal): String = when {
        g.unit == "kg" && !g.cumulative -> "오늘 체중은 얼마예요?"
        !g.cumulative && g.unit.isEmpty() -> "오늘은 얼마인가요?"
        !g.cumulative -> "오늘은 몇 ${g.unit}인가요?"
        g.unit == "원" -> "오늘 얼마를 모으셨어요?"
        g.unit == "km" -> "오늘 몇 km 달리셨어요?"
        g.unit == "쪽" -> "오늘 몇 쪽 읽으셨어요?"
        g.unit == "회" -> "오늘 몇 번 하셨어요?"
        else -> "오늘 기록을 입력하세요"
    }

    /** 숫자 목표인데 기한이 없어서 하루 목표액을 못 보여 줄 때 */
    fun needsDeadline(g: Goal): Boolean = !g.isHabit && g.cumulative && g.endEpochDay < 0 && g.target > 0

    fun pace(goal: Goal, p: Progress): String? {
        if (goal.isHabit || goal.endEpochDay < 0 || p.ratio >= 1.0) return null
        val days = goal.endEpochDay - LocalDate.now().toEpochDay()
        if (days <= 0) return null
        if (goal.cumulative) {
            val left = goal.target - p.current
            if (left <= 0) return null
            var perDay = left / days
            perDay = if (goal.unit == "원") Math.ceil(perDay / 100) * 100 else Math.ceil(perDay * 10) / 10
            val verb = if (goal.unit == "원") "모으면" else "채우면"
            val month = if (goal.unit == "원" && days >= 60) {
                " (한 달 약 ${amount(Math.round(perDay * 30 / 10_000.0) * 10_000.0, "원")})"
            } else ""
            return "남은 ${days}일 동안 하루 ${amount(perDay, goal.unit)}씩 $verb 돼요$month"
        }
        val left = goal.target - p.current
        if (left == 0.0) return null
        val perWeek = Math.ceil(abs(left) / (days / 7.0) * 10) / 10
        val verb = if (left < 0) "줄이면" else "늘리면"
        return if (days >= 14) "남은 ${days}일 동안 일주일에 ${amount(perWeek, goal.unit)}씩 $verb 돼요"
        else "남은 ${days}일 동안 ${amount(abs(left), goal.unit)} $verb 돼요"
    }

    /**
     * 말이나 글에서 숫자 하나를 읽는다: "5만원" → 50000, "1억 2천만" → 120000000, "72.5kg" → 72.5, "50,000" → 50000.
     * 숫자가 없으면 null
     */
    fun parseNumber(text: String): Double? {
        val m = NUMBER_RUN.find(text) ?: return when {
            // 숫자 없이 "만 원", "천 원"이라고 말한 경우
            Regex("(^|\\s)만\\s*원").containsMatchIn(text) -> 10_000.0
            Regex("(^|\\s)천\\s*원").containsMatchIn(text) -> 1_000.0
            else -> null
        }
        var total = 0.0
        var small = 0.0
        TOKEN.findAll(m.value).forEach { t ->
            val num = t.groupValues[1].replace(",", "").toDoubleOrNull() ?: return@forEach
            when (t.groupValues[2]) {
                "억" -> { total += (small + num) * 1e8; small = 0.0 }
                "만" -> { total += (small + num) * 1e4; small = 0.0 }
                "천만" -> { total += (small + num * 1000) * 1e4; small = 0.0 }
                "백만" -> { total += (small + num * 100) * 1e4; small = 0.0 }
                "십만" -> { total += (small + num * 10) * 1e4; small = 0.0 }
                "천" -> small += num * 1000
                "백" -> small += num * 100
                else -> small += num
            }
        }
        return total + small
    }

    private val NUMBER_RUN = Regex("(?:\\d[\\d,]*(?:\\.\\d+)?\\s*(?:천만|백만|십만|억|만|천|백)?\\s*)+")
    private val TOKEN = Regex("(\\d[\\d,]*(?:\\.\\d+)?)\\s*(천만|백만|십만|억|만|천|백)?")
}

/** 오늘 기록 저장 + 알림 다시 예약 (목표 화면과 비서 말 명령이 같이 쓴다) */
object GoalRecorder {
    /** 숫자 기록: 쌓아가기(저축)는 오늘 값에 더하고, 현재 값(체중)은 오늘 값으로 바꾼다 */
    fun recordNumber(
        context: Context, repo: GoalRepository, goal: Goal, existing: GoalLog?, input: Double, note: String? = null,
        date: String = GoalLogic.today(),
    ): GoalLog {
        if (goal.cumulative) return addEntry(context, repo, goal, existing, date, input, note.orEmpty())
        val v = input
        val log = GoalLog(goal.id, date, v, done = true, note = note ?: existing?.note.orEmpty())
        repo.setLog(log)
        if (date == GoalLogic.today()) GoalReminder.schedule(context, goal, loggedToday = true)
        return log
    }

    /** 가계부에 한 줄 더하기 (amount: + 입금, − 출금). date 는 yyyy-MM-dd, 지난 날짜도 된다 */
    fun addEntry(
        context: Context, repo: GoalRepository, goal: Goal, existing: GoalLog?, date: String, amount: Double, note: String,
        at: Long? = null,
    ): GoalLog {
        val entries = existing?.items.orEmpty() + GoalEntry(amount, note.trim(), at ?: GoalLogic.entryTime(date))
        val log = GoalLog(goal.id, date, entries.sumOf { it.amount }, done = true, entries = entries)
        repo.setLog(log)
        if (date == GoalLogic.today()) GoalReminder.schedule(context, goal, loggedToday = true)
        return log
    }

    /** 가계부 한 줄 고치기: 입금↔출금, 금액, 메모, 날짜. 날짜가 바뀌면 그날(target)로 옮긴다 */
    fun updateEntry(
        context: Context, repo: GoalRepository, goal: Goal, log: GoalLog, index: Int,
        target: GoalLog?, date: String, amount: Double, note: String,
    ) {
        val old = log.items.getOrNull(index) ?: return
        if (date == log.date) {
            val entries = log.items.toMutableList().also { it[index] = GoalEntry(amount, note.trim(), old.at) }
            repo.setLog(log.copy(value = entries.sumOf { it.amount }, entries = entries, note = "", updatedAt = System.currentTimeMillis()))
        } else {
            // 시각은 그대로 두고 날짜만 바꿔 옮긴다
            addEntry(context, repo, goal, target, date, amount, note, GoalLogic.moveTime(old.at, date))
            removeEntry(context, repo, goal, log, index)
        }
    }

    /** 가계부 한 줄 지우기. 그날 내역이 다 없어지면 그날 기록도 지운다 */
    fun removeEntry(context: Context, repo: GoalRepository, goal: Goal, log: GoalLog, index: Int) {
        val entries = log.items.filterIndexed { i, _ -> i != index }
        if (entries.isEmpty()) {
            delete(context, repo, goal, log)
        } else {
            repo.setLog(log.copy(value = entries.sumOf { it.amount }, entries = entries, note = "", updatedAt = System.currentTimeMillis()))
        }
    }

    /** 매일 체크: 오늘 했어요 / 취소 */
    fun setHabit(
        context: Context, repo: GoalRepository, goal: Goal, existing: GoalLog?, done: Boolean, note: String? = null,
        date: String = GoalLogic.today(),
    ) {
        val n = note ?: existing?.note.orEmpty()
        val log = GoalLog(goal.id, date, null, done = done, note = n)
        if (!done && n.isBlank()) repo.deleteLog(log) else repo.setLog(log)
        if (date == GoalLogic.today()) GoalReminder.schedule(context, goal, loggedToday = done)
    }

    fun delete(context: Context, repo: GoalRepository, goal: Goal, log: GoalLog) {
        repo.deleteLog(log)
        if (log.date == GoalLogic.today()) GoalReminder.schedule(context, goal, loggedToday = false)
    }
}

/** 목표 제목에서 읽어 낸 값: "2년 안에 1억 모으기" → 숫자 목표 · 1억 원 · 2년 */
data class GoalGuess(
    val habit: Boolean = false,
    val unit: String? = null,
    val target: Double? = null,
    val cumulative: Boolean = true,
    val endDay: LocalDate? = null,
) {
    /** 채울 만한 게 있는지 */
    val useful get() = unit != null || target != null || endDay != null || habit

    fun label(): String = listOfNotNull(
        if (habit) "매일 체크" else null,
        target?.let { "목표 ${GoalLogic.amount(it, unit.orEmpty())}" },
        if (!habit && target == null && unit != null) "단위 $unit" else null,
        if (!habit && !cumulative) "현재 값 방식" else null,
        endDay?.let { "${it.year}년 ${it.monthValue}월 ${it.dayOfMonth}일까지" },
    ).joinToString(" · ")

    companion object {
        private val DURATION = Regex("(\\d+)\\s*(년|개월|달|주|일)\\s*(?:안에|동안|내에|만에|이내|까지)?")
        private val WEIGHT = Regex("(kg|킬로|키로|체중|몸무게|다이어트|감량)", RegexOption.IGNORE_CASE)
        private val MONEY = Regex("(\\d\\s*(억|만|천)|원|저축|저금|모으|모을|모아|적금)")
        private val HABIT = Regex("(매일|하루\\s*\\d|꾸준히|습관|금연|금주|일찍|운동하기|챙기기)")

        fun from(title: String): GoalGuess {
            val today = LocalDate.now()
            var end: LocalDate? = null
            DURATION.find(title)?.let { m ->
                val n = m.groupValues[1].toLong()
                end = when (m.groupValues[2]) {
                    "년" -> today.plusYears(n)
                    "개월", "달" -> today.plusMonths(n)
                    "주" -> today.plusWeeks(n)
                    else -> today.plusDays(n)
                }
            }
            val rest = DURATION.replace(title, " ")
            val num = GoalLogic.parseNumber(rest)
            return when {
                WEIGHT.containsMatchIn(rest) -> {
                    // "5kg 빼기"는 목표 체중이 아니라서 비워 둔다
                    val lose = Regex("(빼|감량|줄)").containsMatchIn(rest)
                    GoalGuess(unit = "kg", target = if (lose) null else num, cumulative = false, endDay = end)
                }
                MONEY.containsMatchIn(rest) -> GoalGuess(unit = "원", target = num, cumulative = true, endDay = end)
                HABIT.containsMatchIn(rest) && num == null -> GoalGuess(habit = true, endDay = end)
                else -> GoalGuess(target = num, endDay = end)
            }
        }
    }
}
