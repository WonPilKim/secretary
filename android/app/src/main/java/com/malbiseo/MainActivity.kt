package com.malbiseo

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import com.malbiseo.ui.AppRoot
import com.malbiseo.ui.theme.MalbiseoTheme
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        readOpenGoal(intent)
        enableEdgeToEdge()
        setContent {
            MalbiseoTheme {
                AppRoot()
            }
            // 저장을 여러 번 해서 조건이 되면, 저장 직후가 아니라 잠깐 뒤에 별점 창을 띄운다
            val askReview by ReviewPrompt.ask.collectAsState()
            LaunchedEffect(askReview) {
                if (askReview) {
                    delay(1500)
                    ReviewPrompt.launch(this@MainActivity)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readOpenGoal(intent)
    }

    /** 목표 알림을 눌러 열었으면 그 목표 화면으로 */
    private fun readOpenGoal(intent: Intent?) {
        val id = intent?.getLongExtra(EXTRA_OPEN_GOAL, -1L) ?: -1L
        if (id > 0) openGoal.value = id
        // 메모 알림을 눌러 열었으면 그 메모로
        val memo = intent?.getLongExtra(EXTRA_OPEN_MEMO, -1L) ?: -1L
        if (memo > 0) openMemo.value = memo
        // 아침 브리핑 알림을 눌러 열었으면 브리핑 화면으로
        if (intent?.getBooleanExtra(EXTRA_OPEN_BRIEFING, false) == true) openBriefing.value = true
    }

    companion object {
        const val EXTRA_OPEN_GOAL = "open_goal"
        const val EXTRA_OPEN_MEMO = "open_memo"
        const val EXTRA_OPEN_BRIEFING = "open_briefing"

        /** 아침 브리핑 화면을 열어야 하는지 */
        val openBriefing = MutableStateFlow(false)

        /** 열어야 할 메모 id (화면이 열고 나면 null 로 되돌림) */
        val openMemo = MutableStateFlow<Long?>(null)

        /** 열어야 할 목표 id (화면이 열고 나면 null 로 되돌림) */
        val openGoal = MutableStateFlow<Long?>(null)
    }
}
