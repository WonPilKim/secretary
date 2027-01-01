package com.malbiseo

import android.app.Application
import android.content.Context
import androidx.compose.runtime.mutableStateListOf
import com.malbiseo.data.AuthRepository
import com.malbiseo.data.SettingsStore
import com.malbiseo.reminder.GoalReminder
import com.malbiseo.reminder.ReminderScheduler
import com.malbiseo.speech.Speaker
import com.malbiseo.ui.chat.ChatMessage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

class MalbiseoApp : Application() {
    lateinit var settings: SettingsStore
        private set
    val auth: AuthRepository by lazy { AuthRepository() }
    val speaker: Speaker by lazy { Speaker(this) }
    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    /** 채팅 기록 (앱이 살아있는 동안 유지) */
    val chatLog = mutableStateListOf<ChatMessage>()

    override fun onCreate() {
        super.onCreate()
        settings = SettingsStore(this)
        ReviewPrompt.init(this)
        ReminderScheduler.createChannel(this)
        GoalReminder.createChannel(this)
        com.malbiseo.reminder.MemoReminder.createChannel(this)
        com.malbiseo.briefing.Briefing.createChannel(this)
        // 자동 로그인을 꺼두었으면 앱을 새로 켤 때마다 로그아웃
        appScope.launch { auth.applyAutoLogin(settings.autoLogin.first()) }
        // Claude API 키 기능 삭제: 예전에 입력해 둔 키가 있으면 기기에서 지운다
        appScope.launch { settings.removeLegacyApiKey() }
    }
}

fun Context.app(): MalbiseoApp = applicationContext as MalbiseoApp
