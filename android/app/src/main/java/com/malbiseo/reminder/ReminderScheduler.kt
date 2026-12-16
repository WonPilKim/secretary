package com.malbiseo.reminder

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import com.malbiseo.data.Schedule
import java.time.Instant
import java.time.ZoneId

object ReminderScheduler {
    const val CHANNEL_ID = "schedule_reminders"
    const val EXTRA_ID = "schedule_id"
    const val EXTRA_TITLE = "title"
    const val EXTRA_NOTE = "note"
    const val EXTRA_START = "start_at"
    /** 전날 아침 알림인지 */
    const val EXTRA_EVE = "eve"

    /** 전날 아침 몇 시에 알릴지 */
    const val DAY_BEFORE_HOUR = 8
    private const val PREFS = "reminder_prefs"
    private const val KEY_DAY_BEFORE = "day_before_alert"

    /** 내일 일정이 있으면 전날 아침 8시에 미리 알릴지 (기본: 켬). 알람 예약에서 바로 읽도록 SharedPreferences 에 둔다 */
    fun dayBeforeEnabled(context: Context): Boolean =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_DAY_BEFORE, true)

    fun setDayBeforeEnabled(context: Context, on: Boolean) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY_DAY_BEFORE, on).apply()
    }

    /** 앞으로 남은 일정 알림을 모두 다시 예약 (설정을 바꿨을 때, 앱을 열었을 때) */
    fun rescheduleAll(context: Context, list: List<Schedule>) = list.forEach { schedule(context, it) }

    fun createChannel(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "일정 알림", NotificationManager.IMPORTANCE_HIGH)
        )
    }

    /** 일정 id(Long)를 알림/요청 코드용 Int 로 */
    fun codeOf(id: Long): Int = (id xor (id ushr 32)).toInt()
    /** 전날 아침 알림용 코드 (일정 알림과 겹치지 않게) */
    fun eveCodeOf(id: Long): Int = codeOf(id) xor 0x5EED_0001

    /** 일정 알림 예약 (기존 예약은 덮어씀) */
    fun schedule(context: Context, s: Schedule) {
        cancel(context, s.id)
        if (s.done) return
        val now = System.currentTimeMillis()
        // 일정마다 고른 알림 (정각 ~ 하루 전)
        if (s.remindBeforeMin >= 0) {
            val at = s.startAt - s.remindBeforeMin * 60_000L
            if (at > now) set(context, codeOf(s.id), at, intentFor(context, s, eve = false))
        }
        // 전날 아침 8시 알림 ("하루 전" 알림을 고른 일정은 겹치므로 생략)
        if (dayBeforeEnabled(context) && s.remindBeforeMin != 1440) {
            val day = Instant.ofEpochMilli(s.startAt).atZone(ZoneId.systemDefault()).toLocalDate()
            val eve = day.minusDays(1).atTime(DAY_BEFORE_HOUR, 0)
                .atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
            if (eve > now) set(context, eveCodeOf(s.id), eve, intentFor(context, s, eve = true))
        }
    }

    private fun intentFor(context: Context, s: Schedule, eve: Boolean) =
        Intent(context, ReminderReceiver::class.java)
            .setAction(if (eve) "com.malbiseo.EVE" else "com.malbiseo.REMIND")
            .putExtra(EXTRA_ID, s.id)
            .putExtra(EXTRA_TITLE, s.title)
            .putExtra(EXTRA_NOTE, s.note)
            .putExtra(EXTRA_START, s.startAt)
            .putExtra(EXTRA_EVE, eve)

    private fun set(context: Context, code: Int, at: Long, intent: Intent) {
        val pi = PendingIntent.getBroadcast(
            context, code, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // 정확 알람 권한 없이 쓸 수 있는 방식 (절전 모드에서 몇 분 늦을 수 있음)
        context.getSystemService(AlarmManager::class.java)
            .setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
    }

    fun cancel(context: Context, id: Long) {
        cancelOne(context, codeOf(id), "com.malbiseo.REMIND")
        cancelOne(context, codeOf(id), null)            // 예전 버전에서 action 없이 예약한 알림
        cancelOne(context, eveCodeOf(id), "com.malbiseo.EVE")
    }

    private fun cancelOne(context: Context, code: Int, action: String?) {
        val intent = Intent(context, ReminderReceiver::class.java).apply { if (action != null) setAction(action) }
        val pi = PendingIntent.getBroadcast(
            context, code, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE,
        ) ?: return
        context.getSystemService(AlarmManager::class.java).cancel(pi)
        pi.cancel()
    }
}
