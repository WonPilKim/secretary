package com.malbiseo.ai

import com.malbiseo.data.MeetingAction
import com.malbiseo.ui.chat.ScheduleParser
import java.time.Instant
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

/**
 * 회의 녹취록에서 할 일·다음 일정 찾기 (기기 안에서 규칙으로, 외부 전송 없음).
 * iPhone MeetingActions.swift 의 규칙 방식과 같다. (iPhone 은 Apple Intelligence 가 되면 AI 로 찾는다)
 * - 날짜와 시각이 있는 약속 → 일정 ("다음 주 화요일 2시에 다시 보시죠")
 * - "금요일까지"처럼 날짜만 있는 마감 → 그날 오전 9시 메모 알림
 * - 날짜 없이 "~할게요/해야 돼요" → 메모
 */
object MeetingActions {
    private val ACTION = Regex("(보내|드릴게|드릴께|드리겠|준비|확인|정리|연락|전화|발주|제출|작성|검토|공유|예약|해야|하기로|할게요|할께요|하겠습니다|챙기|처리|전달|올릴게|올리겠)")
    private val MEET = Regex("(회의|미팅|만나|뵙|뵐|봬|보시죠|보죠|모임|방문|약속|통화)")
    private val DEADLINE = Regex("까지")
    private val END = Regex(
        "\\s*(드릴게요|드릴께요|드리겠습니다|드릴게|할게요|할께요|하겠습니다|하겠어요|해야\\s*(?:해요|돼요|합니다|됩니다|겠어요)|" +
            "하기로\\s*(?:했어요|했습니다|해요|하죠)|합시다|하시죠|하죠|해요|해\\s*주세요|주세요|보시죠|보죠|봬요|뵙죠|뵐게요|거예요|겁니다|" +
            "입니다|이에요|예요|할\\s*예정입니다|할\\s*예정이에요|예정입니다|예정이에요|하면\\s*돼요|하면\\s*됩니다)[.!?~\\s]*$",
    )
    private val fillers = setOf("그럼", "그러면", "네", "음", "어", "아", "저희가", "제가", "저희", "우리가", "우리", "일단", "그리고", "그래서", "혹시", "다시", "좀", "꼭", "그", "이제", "자", "까지", "에", "에는", "쯤", "부터", "경")

    private fun LocalDateTime.ms() = atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()

    fun extract(transcript: String, meetingAt: Long): List<MeetingAction> {
        val base = Instant.ofEpochMilli(meetingAt).atZone(ZoneId.systemDefault()).toLocalDateTime()
        val out = mutableListOf<MeetingAction>()
        transcript.lines()
            .map { it.replace(Regex("^\\s*\\[[^\\]]*\\]\\s*"), "").trim() }
            .flatMap { it.split(Regex("(?<=[.?!])\\s+")) }
            .map { it.trim() }
            .filter { it.length in 4..120 }
            .forEach { line ->
                val p = ScheduleParser.parse(line, base)
                val deadline = DEADLINE.containsMatchIn(line)
                val action = ACTION.containsMatchIn(line)
                val meet = MEET.containsMatchIn(line)
                val t = title(p.title.orEmpty())
                val item: MeetingAction? = when {
                    p.time != null && (p.date != null || meet) && !deadline -> {
                        var at = LocalDateTime.of(p.date ?: base.toLocalDate(), p.time)
                        if (p.date == null && !at.isAfter(base)) at = at.plusDays(1)
                        MeetingAction(kind = "schedule", title = meetTitle(t), at = at.ms(), quote = line)
                    }
                    p.date != null && (deadline || action) -> MeetingAction(
                        kind = "remind", title = t.ifEmpty { "할 일" },
                        at = LocalDateTime.of(p.date, LocalTime.of(9, 0)).ms(), quote = line,
                    )
                    p.date != null && meet -> MeetingAction(
                        kind = "schedule", title = meetTitle(t),
                        at = LocalDateTime.of(p.date, LocalTime.of(9, 0)).ms(), quote = line,
                    )
                    action && t.length >= 2 && line.length <= 80 -> MeetingAction(kind = "memo", title = t, at = 0L, quote = line)
                    else -> null
                }
                if (item != null && out.none { it.kind == item.kind && it.title == item.title }) out += item
            }
        return out.take(8).mapIndexed { i, a -> a.copy(id = "a${i + 1}") }
    }

    /** "거래처랑" → "거래처랑 미팅", 빈 제목 → "후속 미팅" */
    private fun meetTitle(t: String): String = when {
        t.isEmpty() -> "후속 미팅"
        Regex("(랑|와|과|하고)$").containsMatchIn(t) -> "$t 미팅"
        else -> t
    }

    /** "견적서는 보내 드릴게요" → "견적서 보내기", "재고는 발주해야 돼요" → "재고 발주하기" */
    fun title(raw: String): String {
        var s = raw.replace(Regex("[.!?~,]+"), " ").trim()
        var suffix = ""
        END.find(s)?.let { m ->
            val e = m.groupValues[1]
            s = s.substring(0, m.range.first).trim()
            suffix = when {
                e.startsWith("하") || e.startsWith("할") || e.startsWith("해") -> "하기"
                e.startsWith("드") -> "기"
                else -> ""
            }
        }
        val words = s.split(" ").filter { it.isNotEmpty() && it !in fillers }
            .map { if (it.length >= 3 && (it.endsWith("은") || it.endsWith("는"))) it.dropLast(1) else it }
            .toMutableList()
        if (words.isNotEmpty() && suffix.isNotEmpty()) {
            val w = words.last()
            words[words.lastIndex] = when {
                suffix == "기" -> w + "기"
                w.endsWith("하") -> w + "기"
                else -> w + "하기"
            }
        }
        return words.joinToString(" ").take(30).trim()
    }
}
