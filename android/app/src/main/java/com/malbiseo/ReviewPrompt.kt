package com.malbiseo

import android.app.Activity
import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import com.google.android.play.core.review.ReviewManagerFactory
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * 앱 안 별점 요청 (Google Play 인앱 리뷰).
 *
 * 메모·회의록·일정을 저장할 때마다 [recordSuccess] 로 횟수를 센다.
 * 처음 쓴 지 3일이 지났고 저장을 5번 이상 했으면 요청한다.
 * 요청한 뒤에는 120일을 기다리고, 모두 합쳐 3번까지만 요청한다.
 * 실제로 창을 띄울지는 Google Play 가 정한다 (자주 띄우지 않음).
 */
object ReviewPrompt {
    private const val TAG = "ReviewPrompt"
    private const val MIN_SUCCESS = 5
    private const val MIN_DAYS_SINCE_FIRST = 3L
    private const val DAYS_BETWEEN_ASKS = 120L
    private const val MAX_ASKS = 3
    private const val DAY_MS = 24L * 60 * 60 * 1000

    private var prefs: SharedPreferences? = null
    private val _ask = MutableStateFlow(false)

    /** true 가 되면 화면이 [launch] 를 부른다 */
    val ask: StateFlow<Boolean> = _ask

    fun init(context: Context) {
        val p = context.getSharedPreferences("review_prompt", Context.MODE_PRIVATE)
        if (!p.contains("firstUse")) p.edit().putLong("firstUse", System.currentTimeMillis()).apply()
        prefs = p
    }

    fun recordSuccess() {
        val p = prefs ?: return
        val count = p.getInt("success", 0) + 1
        p.edit().putInt("success", count).apply()
        if (shouldAsk(p, count)) _ask.value = true
    }

    private fun shouldAsk(p: SharedPreferences, count: Int): Boolean {
        val now = System.currentTimeMillis()
        val asks = p.getInt("asks", 0)
        val lastAsk = p.getLong("lastAsk", 0L)
        return count >= MIN_SUCCESS &&
            now - p.getLong("firstUse", now) >= MIN_DAYS_SINCE_FIRST * DAY_MS &&
            asks < MAX_ASKS &&
            (lastAsk == 0L || now - lastAsk >= DAYS_BETWEEN_ASKS * DAY_MS)
    }

    fun launch(activity: Activity) {
        _ask.value = false
        val p = prefs ?: return
        p.edit()
            .putInt("asks", p.getInt("asks", 0) + 1)
            .putLong("lastAsk", System.currentTimeMillis())
            .apply()
        val manager = ReviewManagerFactory.create(activity)
        manager.requestReviewFlow().addOnCompleteListener { req ->
            if (req.isSuccessful) {
                manager.launchReviewFlow(activity, req.result)
            } else {
                Log.w(TAG, "리뷰 요청 실패", req.exception)
            }
        }
    }
}
