package com.malbiseo.reminder

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.malbiseo.MainActivity
import com.malbiseo.R
import com.malbiseo.data.Memo
import com.malbiseo.ui.common.formatDate
import com.malbiseo.ui.common.formatTime
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** 메모 알림: 메모에 정한 시각에 한 번 울린다 (iOS Reminders.scheduleMemos 와 같은 역할) */
object MemoReminder {
    const val CHANNEL_ID = "memo_reminders"
    const val ACTION = "com.malbiseo.MEMO"
    private const val EXTRA_TEXT = "memo_text"

    fun createChannel(context: Context) {
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "메모 알림", NotificationManager.IMPORTANCE_HIGH),
        )
    }

    /** 일정·목표 알림과 겹치지 않는 요청 코드 */
    fun codeOf(id: Long): Int = ReminderScheduler.codeOf(id) xor 0x3E30_0002

    /** 메모 알림 예약 (기존 예약은 덮어씀). 시각이 없거나 지났으면 지우기만 한다 */
    fun schedule(context: Context, m: Memo) {
        cancel(context, m.id)
        val at = m.remindAt ?: return
        if (at <= System.currentTimeMillis()) return
        val intent = Intent(context, ReminderReceiver::class.java)
            .setAction(ACTION)
            .putExtra(ReminderScheduler.EXTRA_ID, m.id)
            .putExtra(EXTRA_TEXT, m.text)
        val pi = PendingIntent.getBroadcast(
            context, codeOf(m.id), intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // 정확 알람 권한 없이 쓸 수 있는 방식 (절전 모드에서 몇 분 늦을 수 있음)
        context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
    }

    fun rescheduleAll(context: Context, list: List<Memo>) = list.forEach { schedule(context, it) }

    fun cancel(context: Context, id: Long) {
        val intent = Intent(context, ReminderReceiver::class.java).setAction(ACTION)
        val pi = PendingIntent.getBroadcast(
            context, codeOf(id), intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE,
        ) ?: return
        context.getSystemService(AlarmManager::class.java).cancel(pi)
        pi.cancel()
    }

    /** 알림 제목(첫 줄)과 내용(나머지) */
    fun split(text: String): Pair<String, String> {
        val lines = text.trim().lines().map { it.trim() }.filter { it.isNotEmpty() }
        if (lines.isEmpty()) return "사진 메모" to "메모 알림이에요"
        return lines.first().take(60) to (lines.drop(1).joinToString(" · ").ifEmpty { "메모 알림이에요" })
    }

    /** "오늘 오후 6:00", "내일 오전 7:00", "12월 31일 (목) 오전 7:00" */
    fun label(at: Long): String {
        val day = Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).toLocalDate()
        val today = LocalDate.now()
        val d = when (day) {
            today -> "오늘"
            today.plusDays(1) -> "내일"
            today.minusDays(1) -> "어제"
            else -> formatDate(day)
        }
        return "$d ${formatTime(at)}"
    }

    @SuppressLint("MissingPermission")
    fun notify(context: Context, intent: Intent) {
        val id = intent.getLongExtra(ReminderScheduler.EXTRA_ID, -1L)
        if (id <= 0) return
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return
        val (title, body) = split(intent.getStringExtra(EXTRA_TEXT).orEmpty())
        val open = PendingIntent.getActivity(
            context, codeOf(id),
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(MainActivity.EXTRA_OPEN_MEMO, id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val n = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_malbiseo)
            .setColor(0xFF4F46E5.toInt())
            .setContentTitle("🔔 $title")
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        NotificationManagerCompat.from(context).notify(codeOf(id), n)
    }
}
