package com.malbiseo.ui.goal

import android.content.Context
import com.malbiseo.data.Goal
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
    ): GoalLog {
        val v = if (goal.cumulative) (existing?.value ?: 0.0) + input else input
        val log = GoalLog(goal.id, GoalLogic.today(), v, done = true, note = note ?: existing?.note.orEmpty())
        repo.setLog(log)
        GoalReminder.schedule(context, goal, loggedToday = true)
        return log
    }

    /** 매일 체크: 오늘 했어요 / 취소 */
    fun setHabit(context: Context, repo: GoalRepository, goal: Goal, existing: GoalLog?, done: Boolean, note: String? = null) {
        val n = note ?: existing?.note.orEmpty()
        val log = GoalLog(goal.id, GoalLogic.today(), null, done = done, note = n)
        if (!done && n.isBlank()) repo.deleteLog(log) else repo.setLog(log)
        GoalReminder.schedule(context, goal, loggedToday = done)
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
