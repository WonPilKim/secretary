package com.malbiseo.data

// Firestore 저장소 (예전 Room DAO 자리). 각 저장소는 로그인한 사용자 한 명의 데이터만 다룬다.
//
// - 쓰기(insert/update/delete)는 기다리지 않는다: Firestore 가 로컬 캐시에 먼저 반영하고
//   목록 화면이 즉시 갱신되며, 인터넷이 연결되면 서버로 올라간다. (오프라인에서도 동작)
// - 읽기는 실시간 리스너(Flow)로 받아서 다른 폰에서 바꾼 내용도 바로 반영된다.

import android.util.Log
import com.google.android.gms.tasks.Task
import com.google.firebase.firestore.Blob
import com.google.firebase.firestore.CollectionReference
import com.google.firebase.firestore.DocumentReference
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.Query
import com.malbiseo.ReviewPrompt
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.tasks.await
import kotlin.random.Random

private const val TAG = "MalbiseoData"

/** 시간 기반 고유 id (다른 폰과 겹치지 않도록 난수 섞음) */
fun newId(): Long = System.currentTimeMillis() * 1000 + Random.nextInt(1000)

private fun Task<*>.logFailure(what: String) = addOnFailureListener { Log.w(TAG, "$what 실패", it) }

private fun <T> Query.listFlow(map: (DocumentSnapshot) -> T?): Flow<List<T>> = callbackFlow {
    val reg = addSnapshotListener { snap, err ->
        if (err != null) {
            Log.w(TAG, "목록 불러오기 실패", err)
            trySend(emptyList())
        } else {
            trySend(snap?.documents?.mapNotNull(map) ?: emptyList())
        }
    }
    awaitClose { reg.remove() }
}

private fun <T> DocumentReference.docFlow(map: (DocumentSnapshot) -> T?): Flow<T?> = callbackFlow {
    val reg = addSnapshotListener { snap, err ->
        if (err != null) {
            Log.w(TAG, "문서 불러오기 실패", err)
            trySend(null)
        } else {
            trySend(snap?.let(map))
        }
    }
    awaitClose { reg.remove() }
}

private fun DocumentSnapshot.longId(): Long? = if (exists()) id.toLongOrNull() else null

// ───────── 메모 ─────────
class MemoRepository(private val col: CollectionReference, private val files: CollectionReference) {
    private fun from(d: DocumentSnapshot): Memo? {
        val id = d.longId() ?: return null
        val atts = (d.get("attachments") as? List<*>).orEmpty().mapNotNull { a ->
            val m = a as? Map<*, *> ?: return@mapNotNull null
            val aid = m["id"] as? String ?: return@mapNotNull null
            MemoAttachment(id = aid, type = m["type"] as? String ?: "photo", sec = (m["sec"] as? Number)?.toInt() ?: 0)
        }
        return Memo(
            id = id,
            text = d.getString("text").orEmpty(),
            createdAt = d.getLong("createdAt") ?: 0L,
            updatedAt = d.getLong("updatedAt"),
            attachments = atts,
            remindAt = d.getLong("remindAt")?.takeIf { it > 0 },
        )
    }
    private fun Memo.toMap(): Map<String, Any?> {
        val m = mutableMapOf<String, Any?>("text" to text, "createdAt" to createdAt, "updatedAt" to updatedAt, "remindAt" to remindAt)
        if (attachments.isNotEmpty()) {
            m["attachments"] = attachments.map { mapOf("id" to it.id, "type" to it.type, "sec" to it.sec.toLong()) }
        }
        return m
    }

    /** 첨부 파일 올리기 (메모 저장 전에) */
    private fun putFiles(memoId: Long, list: List<NewMemoFile>) {
        list.forEach { f ->
            files.document(f.id).set(
                mapOf(
                    "memoId" to memoId.toString(),
                    "type" to f.type,
                    "mime" to f.mime,
                    "data" to Blob.fromBytes(f.data),
                    "sec" to f.sec.toLong(),
                    "createdAt" to System.currentTimeMillis(),
                ),
            ).logFailure("첨부 저장")
        }
    }

    /** 첨부 파일 내용 */
    suspend fun file(id: String): ByteArray? = files.document(id).get().await().getBlob("data")?.toBytes()

    /** 빈 문자열이면 전체, 아니면 내용 검색 */
    fun search(q: String): Flow<List<Memo>> =
        col.orderBy("createdAt", Query.Direction.DESCENDING).listFlow(::from)
            .map { list -> if (q.isBlank()) list else list.filter { it.text.contains(q, ignoreCase = true) } }

    suspend fun get(id: Long): Memo? = from(col.document(id.toString()).get().await())

    /** 전체 메모 (최근 등록 순) — 말로 묻기·지우기용 */
    suspend fun list(): List<Memo> =
        col.orderBy("createdAt", Query.Direction.DESCENDING).get().await().documents.mapNotNull(::from)

    fun insert(memo: Memo, newFiles: List<NewMemoFile> = emptyList()): Long {
        val id = if (memo.id == 0L) newId() else memo.id
        putFiles(id, newFiles)
        val all = memo.attachments + newFiles.map { MemoAttachment(it.id, it.type, it.sec) }
        col.document(id.toString()).set(memo.copy(attachments = all).toMap()).logFailure("메모 저장")
        ReviewPrompt.recordSuccess()
        return id
    }
    /** 수정: 빠진 첨부는 지우고 새 첨부는 올린다 */
    fun update(memo: Memo, newFiles: List<NewMemoFile> = emptyList(), removed: List<String> = emptyList()) {
        putFiles(memo.id, newFiles)
        removed.forEach { files.document(it).delete().logFailure("첨부 삭제") }
        val all = memo.attachments + newFiles.map { MemoAttachment(it.id, it.type, it.sec) }
        col.document(memo.id.toString()).set(memo.copy(attachments = all).toMap()).logFailure("메모 수정")
    }
    fun delete(memo: Memo) {
        memo.attachments.forEach { files.document(it.id).delete().logFailure("첨부 삭제") }
        col.document(memo.id.toString()).delete().logFailure("메모 삭제")
    }
}

// ───────── 회의록 ─────────
class MeetingRepository(private val col: CollectionReference) {
    private fun from(d: DocumentSnapshot): Meeting? {
        val id = d.longId() ?: return null
        return Meeting(
            id = id,
            title = d.getString("title").orEmpty(),
            transcript = d.getString("transcript").orEmpty(),
            summary = d.getString("summary"),
            durationSec = (d.getLong("durationSec") ?: 0L).toInt(),
            createdAt = d.getLong("createdAt") ?: 0L,
            actions = (d.get("actions") as? List<*>)?.mapNotNull { a ->
                val m = a as? Map<*, *> ?: return@mapNotNull null
                MeetingAction(
                    id = m["id"] as? String ?: "",
                    kind = m["kind"] as? String ?: "memo",
                    title = m["title"] as? String ?: "",
                    at = (m["at"] as? Number)?.toLong() ?: 0L,
                    quote = m["quote"] as? String ?: "",
                    status = m["status"] as? String ?: "new",
                )
            },
        )
    }
    private fun MeetingAction.toMap() = mapOf(
        "id" to id, "kind" to kind, "title" to title, "at" to at, "quote" to quote, "status" to status,
    )
    private fun Meeting.toMap(): Map<String, Any?> {
        val m = mutableMapOf<String, Any?>(
            "title" to title, "transcript" to transcript, "summary" to summary,
            "durationSec" to durationSec, "createdAt" to createdAt,
        )
        actions?.let { list -> m["actions"] = list.map { it.toMap() } }
        return m
    }

    /** 찾은 할 일 목록만 저장 */
    fun setActions(id: Long, list: List<MeetingAction>) {
        col.document(id.toString()).update("actions", list.map { it.toMap() }).logFailure("할 일 저장")
    }

    fun all(): Flow<List<Meeting>> = col.orderBy("createdAt", Query.Direction.DESCENDING).listFlow(::from)

    /** 최근 회의록 몇 개 (아침 브리핑의 남은 할 일) */
    suspend fun recent(n: Long): List<Meeting> =
        col.orderBy("createdAt", Query.Direction.DESCENDING).limit(n).get().await().documents.mapNotNull(::from)

    /** 가장 최근 회의록 (말로 "방금 회의 할 일 뭐야?") */
    suspend fun latest(): Meeting? =
        col.orderBy("createdAt", Query.Direction.DESCENDING).limit(1).get().await().documents.firstNotNullOfOrNull(::from)
    fun observe(id: Long): Flow<Meeting?> = col.document(id.toString()).docFlow(::from)

    fun insert(meeting: Meeting): Long {
        val id = if (meeting.id == 0L) newId() else meeting.id
        col.document(id.toString()).set(meeting.toMap()).logFailure("회의록 저장")
        ReviewPrompt.recordSuccess()
        return id
    }
    fun update(meeting: Meeting) { col.document(meeting.id.toString()).set(meeting.toMap()).logFailure("회의록 수정") }
    fun delete(meeting: Meeting) { col.document(meeting.id.toString()).delete().logFailure("회의록 삭제") }
}

// ───────── 일정 ─────────
class ScheduleRepository(private val col: CollectionReference) {
    private fun from(d: DocumentSnapshot): Schedule? {
        val id = d.longId() ?: return null
        return Schedule(
            id = id,
            title = d.getString("title").orEmpty(),
            note = d.getString("note").orEmpty(),
            startAt = d.getLong("startAt") ?: 0L,
            remindBeforeMin = (d.getLong("remindBeforeMin") ?: 10L).toInt(),
            done = d.getBoolean("done") ?: false,
        )
    }
    private fun Schedule.toMap() = mapOf(
        "title" to title, "note" to note, "startAt" to startAt,
        "remindBeforeMin" to remindBeforeMin, "done" to done,
    )
    private fun range(from: Long, to: Long) =
        col.whereGreaterThanOrEqualTo("startAt", from).whereLessThan("startAt", to).orderBy("startAt")

    fun between(from: Long, to: Long): Flow<List<Schedule>> = range(from, to).listFlow(::from)
    suspend fun listBetween(from: Long, to: Long): List<Schedule> =
        range(from, to).get().await().documents.mapNotNull(::from)

    /** 알림 재예약용: 앞으로 남은 미완료 일정 */
    suspend fun upcoming(now: Long): List<Schedule> =
        col.whereGreaterThan("startAt", now).get().await().documents.mapNotNull(::from).filter { !it.done }

    suspend fun get(id: Long): Schedule? = from(col.document(id.toString()).get().await())

    fun insert(schedule: Schedule): Long {
        val id = if (schedule.id == 0L) newId() else schedule.id
        col.document(id.toString()).set(schedule.copy(id = id).toMap()).logFailure("일정 저장")
        ReviewPrompt.recordSuccess()
        return id
    }
    fun update(schedule: Schedule) { col.document(schedule.id.toString()).set(schedule.toMap()).logFailure("일정 수정") }
    fun delete(schedule: Schedule) { col.document(schedule.id.toString()).delete().logFailure("일정 삭제") }
}

// ───────── 목표 ─────────
class GoalRepository(private val col: CollectionReference, private val logCol: CollectionReference) {
    private fun from(d: DocumentSnapshot): Goal? {
        val id = d.longId() ?: return null
        return Goal(
            id = id,
            title = d.getString("title").orEmpty(),
            kind = d.getString("kind") ?: Goal.NUMBER,
            unit = d.getString("unit").orEmpty(),
            target = d.getDouble("target") ?: 0.0,
            startValue = d.getDouble("startValue") ?: 0.0,
            cumulative = d.getBoolean("cumulative") ?: true,
            endEpochDay = d.getLong("endEpochDay") ?: -1L,
            remindOn = d.getBoolean("remindOn") ?: true,
            remindMinute = (d.getLong("remindMinute") ?: (21L * 60)).toInt(),
            createdAt = d.getLong("createdAt") ?: 0L,
        )
    }
    private fun Goal.toMap() = mapOf(
        "title" to title, "kind" to kind, "unit" to unit, "target" to target, "startValue" to startValue,
        "cumulative" to cumulative, "endEpochDay" to endEpochDay, "remindOn" to remindOn,
        "remindMinute" to remindMinute, "createdAt" to createdAt,
    )
    private fun logFrom(d: DocumentSnapshot): GoalLog? {
        val goalId = d.getLong("goalId") ?: return null
        return GoalLog(
            goalId = goalId,
            date = d.getString("date") ?: return null,
            value = d.getDouble("value"),
            done = d.getBoolean("done") ?: false,
            note = d.getString("note").orEmpty(),
            updatedAt = d.getLong("updatedAt") ?: 0L,
            entries = (d.get("entries") as? List<*>).orEmpty().mapNotNull { e ->
                val m = e as? Map<*, *> ?: return@mapNotNull null
                val amount = (m["amount"] as? Number)?.toDouble() ?: return@mapNotNull null
                GoalEntry(amount, m["note"] as? String ?: "", (m["at"] as? Number)?.toLong() ?: 0L)
            },
        )
    }
    private fun GoalLog.toMap() = mapOf(
        "goalId" to goalId, "date" to date, "value" to value, "done" to done, "note" to note, "updatedAt" to updatedAt,
        "entries" to entries.map { mapOf("amount" to it.amount, "note" to it.note, "at" to it.at) },
    )

    fun all(): Flow<List<Goal>> = col.orderBy("createdAt").listFlow(::from)
    fun observe(id: Long): Flow<Goal?> = col.document(id.toString()).docFlow(::from)
    suspend fun list(): List<Goal> = col.orderBy("createdAt").get().await().documents.mapNotNull(::from)
    suspend fun get(id: Long): Goal? = from(col.document(id.toString()).get().await())

    fun insert(goal: Goal): Long {
        val id = if (goal.id == 0L) newId() else goal.id
        col.document(id.toString()).set(goal.copy(id = id).toMap()).logFailure("목표 저장")
        return id
    }
    fun update(goal: Goal) { col.document(goal.id.toString()).set(goal.toMap()).logFailure("목표 수정") }

    /** 목표와 그 기록을 모두 지운다 */
    suspend fun delete(goal: Goal) {
        col.document(goal.id.toString()).delete().logFailure("목표 삭제")
        runCatching {
            logCol.whereEqualTo("goalId", goal.id).get().await().documents.forEach { it.reference.delete() }
        }.onFailure { Log.w(TAG, "목표 기록 삭제 실패", it) }
    }

    /** 모든 목표의 기록 (목표 목록 화면에서 진행률 계산용) */
    fun allLogs(): Flow<List<GoalLog>> = logCol.listFlow(::logFrom)
    suspend fun listLogs(goalId: Long): List<GoalLog> =
        logCol.whereEqualTo("goalId", goalId).get().await().documents.mapNotNull(::logFrom)
    suspend fun getLog(goalId: Long, date: String): GoalLog? =
        logCol.document("${goalId}_$date").get().await().let { if (it.exists()) logFrom(it) else null }

    fun setLog(log: GoalLog) {
        logCol.document(log.docId).set(log.toMap()).logFailure("목표 기록")
        ReviewPrompt.recordSuccess()
    }
    fun deleteLog(log: GoalLog) { logCol.document(log.docId).delete().logFailure("목표 기록 삭제") }
}
