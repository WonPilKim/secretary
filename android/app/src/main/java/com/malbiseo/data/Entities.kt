package com.malbiseo.data

/*
 * 앱에서 쓰는 데이터 모델.
 * 저장은 Firestore 의 users/{uid}/memos|meetings|schedules/{id} 문서로 한다 (Repositories 참고).
 * id 는 기기에서 만드는 Long 값이고 문서 id 로 그대로 쓴다.
 */

/** 로그인한 사용자. id 는 Firebase Auth uid */
data class User(
    val id: String,
    val name: String,
    val loginId: String,
)

data class Memo(
    val id: Long = 0,
    val text: String,
    val createdAt: Long = System.currentTimeMillis(),
    val updatedAt: Long? = null,
    /** 사진·음성 첨부 목록 (파일은 users/{uid}/memoFiles/{id} 에 따로 저장) */
    val attachments: List<MemoAttachment> = emptyList(),
    /** 메모 알림 시각 (밀리초). null 이면 알림 없음. 한 번만 울린다 */
    val remindAt: Long? = null,
)

/** 메모 첨부. type 은 "photo" 또는 "audio", sec 는 음성 길이(초) */
data class MemoAttachment(
    val id: String,
    val type: String,
    val sec: Int = 0,
)

/** 저장하기 전의 첨부 파일 */
data class NewMemoFile(
    val id: String,
    val type: String,
    val mime: String,
    val data: ByteArray,
    val sec: Int = 0,
)

data class Meeting(
    val id: Long = 0,
    val title: String,
    val transcript: String,
    val summary: String? = null,
    val durationSec: Int = 0,
    val createdAt: Long = System.currentTimeMillis(),
    /** 회의에서 찾은 할 일·다음 일정. null 이면 아직 찾지 않음 */
    val actions: List<MeetingAction>? = null,
)

/**
 * 회의에서 찾은 할 일 하나.
 * kind: "schedule"(일정) · "remind"(메모 알림) · "memo"(메모), at: 시각(ms, 없으면 0),
 * quote: 근거가 된 회의 속 말, status: "new" · "added"(추가함) · "removed"(뺌)
 */
data class MeetingAction(
    val id: String = "",
    val kind: String,
    val title: String,
    val at: Long = 0L,
    val quote: String = "",
    val status: String = "new",
)

data class Schedule(
    val id: Long = 0,
    val title: String,
    val note: String = "",
    /** 시작 시각 (epoch millis) */
    val startAt: Long,
    /** 몇 분 전에 알릴지. -1 이면 알림 없음 */
    val remindBeforeMin: Int = 10,
    val done: Boolean = false,
)

/**
 * 목표. kind 가 [Goal.NUMBER] 면 숫자 목표 (1억 모으기, 체중 65kg), [Goal.HABIT] 면 매일 체크 (운동하기).
 * 기록은 [GoalLog] 로 날짜마다 하나씩 저장한다.
 */
data class Goal(
    val id: Long = 0,
    val title: String,
    val kind: String = NUMBER,
    /** 숫자 목표의 단위 ("원", "kg", "km" …) */
    val unit: String = "",
    /** 숫자 목표: 목표 값. 매일 체크: 목표 일수 (0 이면 정하지 않음) */
    val target: Double = 0.0,
    /** 현재 값 방식(체중 등)의 시작 값 */
    val startValue: Double = 0.0,
    /** true: 기록을 더해 간다 (저축). false: 그날 값으로 바뀐다 (체중) */
    val cumulative: Boolean = true,
    /** 마감일 epochDay. -1 이면 기한 없음 */
    val endEpochDay: Long = -1,
    val remindOn: Boolean = true,
    /** 매일 알림 시각 (분 단위, 21:00 = 1260) */
    val remindMinute: Int = 21 * 60,
    val createdAt: Long = System.currentTimeMillis(),
) {
    val isHabit get() = kind == HABIT

    companion object {
        const val NUMBER = "number"
        const val HABIT = "habit"
    }
}

/** 목표의 하루 기록. 문서 id 는 "{goalId}_{yyyy-MM-dd}" */
data class GoalLog(
    val goalId: Long,
    /** yyyy-MM-dd */
    val date: String,
    /** 숫자 목표의 값 (저축: 그날 넣은 금액, 체중: 그날 값) */
    val value: Double? = null,
    /** 매일 체크: 했는지 */
    val done: Boolean = false,
    val note: String = "",
    val updatedAt: Long = System.currentTimeMillis(),
    /** 쌓아가기 목표의 가계부: 그날 입금(+)·출금(−) 내역. [value] 는 이 합계 */
    val entries: List<GoalEntry> = emptyList(),
) {
    val docId get() = "${goalId}_$date"

    /** 가계부 내역. 예전 기록(내역 없이 합계만 있던 것)은 입금 1건으로 본다 */
    val items: List<GoalEntry>
        get() = entries.ifEmpty {
            val v = value
            if (v != null && v != 0.0) listOf(GoalEntry(v, note, updatedAt)) else emptyList()
        }
}

/** 가계부 한 줄: amount 가 + 면 입금, − 면 출금 */
data class GoalEntry(
    val amount: Double,
    val note: String = "",
    val at: Long = System.currentTimeMillis(),
)
