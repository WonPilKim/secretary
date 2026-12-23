package com.malbiseo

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

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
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
}
