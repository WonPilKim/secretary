package com.malbiseo.data

import com.google.firebase.firestore.FirebaseFirestore

/**
 * 로그인한 사용자 한 명의 클라우드 데이터 묶음 (예전 Room AppDatabase 자리).
 *
 * Firestore 구조
 *   users/{uid}                       ← 이름, 아이디, 가입일
 *   users/{uid}/memos/{id}
 *   users/{uid}/memoFiles/{id}         ← 메모 첨부 (사진·음성)
 *   users/{uid}/meetings/{id}
 *   users/{uid}/schedules/{id}
 *   users/{uid}/goals/{id}
 *   users/{uid}/goalLogs/{goalId_yyyy-MM-dd}
 */
class UserData(val uid: String) {
    private val root = FirebaseFirestore.getInstance().collection("users").document(uid)

    val memos = MemoRepository(root.collection("memos"), root.collection("memoFiles"))
    val meetings = MeetingRepository(root.collection("meetings"))
    val schedules = ScheduleRepository(root.collection("schedules"))
    val goals = GoalRepository(root.collection("goals"), root.collection("goalLogs"))
}
