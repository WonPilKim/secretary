package com.malbiseo.reminder

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.auth.FirebaseAuth
import com.malbiseo.MainActivity
import com.malbiseo.R
import com.malbiseo.data.Goal
import com.malbiseo.data.GoalLog
import com.malbiseo.data.UserData
import com.malbiseo.ui.goal.GoalLogic
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

/**
 * 목표 매일 알림. 목표마다 정한 시각에 "오늘 기록했나요?"를 보낸다.
 * 오늘 이미 기록했으면 오늘 알림은 건너뛰고 내일로 예약한다.
 * (매번 다음 한 번만 예약하고, 울리면 그다음 날을 다시 예약한다)
 */
object GoalReminder {
    const val CHANNEL_ID = "goal_reminders"
    private const val ACTION = "com.malbiseo.GOAL"
    private const val EXTRA_ID = "goal_id"
    private const val EXTRA_TITLE = "title"
    private const val EXTRA_HABIT = "habit"
    private const val EXTRA_MINUTE = "minute"
    private const val EXTRA_END = "end_day"

    fun createChannel(context: Context) {
        context.getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel(CHANNEL_ID, "목표 알림", NotificationManager.IMPORTANCE_DEFAULT))
    }

    private fun codeOf(id: Long): Int = ReminderScheduler.codeOf(id) xor 0x60A1_0000

    /** 목표 알림 다시 예약 (기존 예약은 덮어씀) */
    fun schedule(context: Context, goal: Goal, loggedToday: Boolean) =
        scheduleRaw(context, goal.id, goal.title, goal.isHabit, goal.remindMinute, goal.endEpochDay, goal.remindOn, loggedToday)

    /** 모든 목표 알림 다시 예약 (앱을 열었을 때, 재부팅 후) */
    fun rescheduleAll(context: Context, goals: List<Goal>, logs: List<GoalLog>) {
        goals.forEach { g -> schedule(context, g, GoalLogic.progress(g, logs).loggedToday) }
    }

    private fun scheduleRaw(
        context: Context, id: Long, title: String, habit: Boolean, minute: Int, endDay: Long,
        on: Boolean, skipToday: Boolean,
    ) {
        cancel(context, id)
        if (!on) return
        val today = LocalDate.now()
        var day = if (skipToday) today.plusDays(1) else today
        var at = LocalDateTime.of(day, java.time.LocalTime.of(minute / 60, minute % 60))
        if (!at.isAfter(LocalDateTime.now())) {
            day = day.plusDays(1)
            at = at.plusDays(1)
        }
        if (endDay >= 0 && day.toEpochDay() > endDay) return   // 마감일이 지나면 더 알리지 않음
        val intent = Intent(context, GoalReminderReceiver::class.java)
            .setAction(ACTION)
            .putExtra(EXTRA_ID, id)
            .putExtra(EXTRA_TITLE, title)
            .putExtra(EXTRA_HABIT, habit)
            .putExtra(EXTRA_MINUTE, minute)
            .putExtra(EXTRA_END, endDay)
        val pi = PendingIntent.getBroadcast(
            context, codeOf(id), intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val ms = at.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, ms, pi)
    }

    fun cancel(context: Context, id: Long) {
        val intent = Intent(context, GoalReminderReceiver::class.java).setAction(ACTION)
        val pi = PendingIntent.getBroadcast(
            context, codeOf(id), intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE,
        ) ?: return
        context.getSystemService(AlarmManager::class.java).cancel(pi)
        pi.cancel()
    }

    internal fun onFire(context: Context, intent: Intent, pending: BroadcastReceiver.PendingResult) {
        val id = intent.getLongExtra(EXTRA_ID, -1L)
        val title = intent.getStringExtra(EXTRA_TITLE)
        if (id < 0 || title == null) { pending.finish(); return }
        val habit = intent.getBooleanExtra(EXTRA_HABIT, false)
        val minute = intent.getIntExtra(EXTRA_MINUTE, 21 * 60)
        val endDay = intent.getLongExtra(EXTRA_END, -1L)
        // 다음 날 알림부터 예약
        scheduleRaw(context, id, title, habit, minute, endDay, on = true, skipToday = true)

        val uid = FirebaseAuth.getInstance().currentUser?.uid
        if (uid == null) { pending.finish(); return }   // 로그아웃했으면 알리지 않음
        // 다른 기기(아이폰)에서 오늘 이미 기록했으면 알리지 않는다
        CoroutineScope(Dispatchers.IO).launch {
            val logged = runCatching {
                withTimeout(6_000) {
                    UserData(uid).goals.getLog(id, GoalLogic.today())?.let { it.done || it.value != null } ?: false
                }
            }.getOrDefault(false)
            try {
                if (!logged) notify(context, id, title, habit)
            } finally {
                pending.finish()
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun notify(context: Context, id: Long, title: String, habit: Boolean) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return
        val open = PendingIntent.getActivity(
            context, 1,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(MainActivity.EXTRA_OPEN_GOAL, id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val text = if (habit) "오늘 했나요? 눌러서 체크해 주세요." else "오늘 기록을 남겨 주세요. 비서에게 말로 알려 줘도 돼요."
        val n = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_malbiseo)
            .setColor(0xFF4F46E5.toInt())
            .setContentTitle("목표 · $title")
            .setContentText(text)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        NotificationManagerCompat.from(context).notify(codeOf(id), n)
    }
}

class GoalReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        try {
            GoalReminder.onFire(context, intent, pending)
        } catch (e: Exception) {
            Log.w("GoalReminder", "목표 알림 실패", e)
            pending.finish()
        }
    }
}
