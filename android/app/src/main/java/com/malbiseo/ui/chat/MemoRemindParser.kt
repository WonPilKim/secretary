package com.malbiseo.ui.chat

import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

/**
 * 말로 메모 알림: "내일 아침 7시에 우산 챙기라고 알려줘", "30분 뒤에 빨래 꺼내라고 알려줘".
 * iPhone MemoRemindParser 와 같은 규칙. 내용은 "우산 챙기기"처럼 바꿔 메모로 저장한다.
 */
object MemoRemindParser {
    data class Result(val content: String, val at: Long?, val timeGuessed: Boolean)

    private val VERB = Regex("(알려\\s*(?:줘|주세요|줄래|줘요|달라|주라)|알림\\s*(?:줘|해\\s*줘|설정\\s*해?\\s*줘|맞춰\\s*줘)|리마인드\\s*해?\\s*줘)")
    private val QUOTE = Regex("(라고|라구)(?=\\s|$)")
    private val REL = Regex("(\\d{1,3}|한|두|세|네|다섯|여섯|일곱|여덟|아홉|열|십|이십|삼십|사십|오십)\\s*(분|시간)\\s*(반)?\\s*(?:뒤|후|있다가)(?:에)?")
    private val OTHER = Regex("(일정|스케줄|목표|회의|약속|미팅)")
    private val LIST = Regex("(뭐|무슨|목록|있어|있나|남은|남았|보여|몇\\s*개|확인)")
    private val koNum = mapOf(
        "한" to 1, "두" to 2, "세" to 3, "네" to 4, "다섯" to 5, "여섯" to 6, "일곱" to 7, "여덟" to 8, "아홉" to 9,
        "열" to 10, "십" to 10, "이십" to 20, "삼십" to 30, "사십" to 40, "오십" to 50,
    )
    private val noise = setOf("꼭", "좀", "나한테", "저한테", "나에게", "저에게", "말비서", "말비서야", "잊지", "말고", "않게", "까먹지", "알림", "메모")

    /** "알림 뭐 있어?", "남은 알림 보여줘" */
    fun isListQuery(cmd: String): Boolean =
        "알림" in cmd && LIST.containsMatchIn(cmd) && !QUOTE.containsMatchIn(cmd) &&
            !OTHER.containsMatchIn(cmd) && !REL.containsMatchIn(cmd)

    /** 메모 알림 요청이면 결과, 아니면 null */
    fun parse(cmd: String, now: LocalDateTime = LocalDateTime.now()): Result? {
        val v = VERB.find(cmd) ?: return null
        var head = cmd.substring(0, v.range.first)
        val quoted = QUOTE.containsMatchIn(head)
        val rel = REL.find(head)
        if (rel != null) head = head.removeRange(rel.range)
        val p = ScheduleParser.parse(head, now)
        if (!quoted && rel == null) {
            // "오늘 일정 알려줘", "메모 내용 알려줘" 같은 묻기는 빼고, 시간을 말한 경우만
            if (OTHER.containsMatchIn(cmd) || "메모" in cmd || p.time == null) return null
        }
        val content = clean(p.title.orEmpty()).ifEmpty { "알림" }

        var guessed = false
        val at: LocalDateTime? = when {
            rel != null -> {
                val n = rel.groupValues[1].let { it.toIntOrNull() ?: koNum[it] ?: 0 }
                val min = if (rel.groupValues[2] == "시간") n * 60 + (if (rel.groupValues[3].isNotEmpty()) 30 else 0) else n
                now.plusMinutes(min.toLong()).withSecond(0).withNano(0)
            }
            p.time != null -> {
                var t = LocalDateTime.of(p.date ?: now.toLocalDate(), p.time)
                if (p.date == null && !t.isAfter(now)) t = t.plusDays(1)
                t
            }
            p.date != null -> { guessed = true; LocalDateTime.of(p.date, LocalTime.of(9, 0)) }
            else -> null
        }
        return Result(content, at?.atZone(ZoneId.systemDefault())?.toInstant()?.toEpochMilli(), guessed)
    }

    /** "우산 챙기라고" → "우산 챙기기", "약 먹으라고" → "약 먹기" */
    fun clean(raw: String): String {
        val words = raw.replace(Regex("[.!?~,]+"), " ").split(" ").map { it.trim() }
            .filter { it.isNotEmpty() && it !in noise && it != "라고" }.toMutableList()
        if (words.isNotEmpty()) {
            val w = words.last()
            words[words.lastIndex] = when {
                w.endsWith("으라고") && w.length > 3 -> w.dropLast(3) + "기"
                (w.endsWith("라고") || w.endsWith("라구")) && w.length > 2 -> w.dropLast(2) + "기"
                w.endsWith("자고") && w.length > 2 -> w.dropLast(1)
                w.endsWith("다고") && w.length > 2 -> w.dropLast(1)
                else -> w
            }
        }
        return words.joinToString(" ").trim()
    }
}
