package com.malbiseo.reminder

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.malbiseo.MainActivity
import com.malbiseo.R
import com.malbiseo.ui.common.formatDate
import com.malbiseo.ui.common.formatTime

class ReminderReceiver : BroadcastReceiver() {
    @SuppressLint("MissingPermission")
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == MemoReminder.ACTION) {
            MemoReminder.notify(context, intent)
            return
        }
        val id = intent.getLongExtra(ReminderScheduler.EXTRA_ID, -1L)
        val title = intent.getStringExtra(ReminderScheduler.EXTRA_TITLE) ?: return
        val note = intent.getStringExtra(ReminderScheduler.EXTRA_NOTE).orEmpty()
        val startAt = intent.getLongExtra(ReminderScheduler.EXTRA_START, 0L)
        val eve = intent.getBooleanExtra(ReminderScheduler.EXTRA_EVE, false)

        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return

        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val n = NotificationCompat.Builder(context, ReminderScheduler.CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_malbiseo)
            .setColor(0xFF4F46E5.toInt())
            .setContentTitle(if (eve) "내일 일정 · $title" else title)
            .setContentText(
                if (eve) "${formatDate(java.time.Instant.ofEpochMilli(startAt).atZone(java.time.ZoneId.systemDefault()).toLocalDate())} ${formatTime(startAt)}" + if (note.isNotBlank()) " · $note" else ""
                else "${formatTime(startAt)} 일정" + if (note.isNotBlank()) " · $note" else ""
            )
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        val code = if (eve) ReminderScheduler.eveCodeOf(id) else ReminderScheduler.codeOf(id)
        NotificationManagerCompat.from(context).notify(code, n)
    }
}
