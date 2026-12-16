package com.malbiseo.speech

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.util.Locale

/**
 * 안드로이드 TextToSpeech 래퍼. 비서 답변을 한국어로 읽어준다.
 * 앱 전체에서 하나만 쓴다 (MalbiseoApp.speaker). 엔진 준비 전에 부르면 준비되는 대로 읽는다.
 */
class Speaker(context: Context) {
    /** 한국어로 읽을 수 있는지. 엔진이 없거나 한국어 음성이 없으면 false */
    var available by mutableStateOf<Boolean?>(null)   // null = 아직 확인 중
        private set

    private var pending: String? = null
    private var pendingDone: (() -> Unit)? = null
    private val tts: TextToSpeech = TextToSpeech(context.applicationContext) { status -> onInit(status) }
    private val main = Handler(Looper.getMainLooper())

    /** 지금 읽고 있는 문장 id 와, 다 읽은 뒤 할 일 (호출 듣기 다시 시작 등) */
    private var currentId: String? = null
    private var onDone: (() -> Unit)? = null
    private var seq = 0

    /** 지금 소리 내 읽는 중인지 */
    var speaking by mutableStateOf(false)
        private set

    private fun onInit(status: Int) {
        val ok = status == TextToSpeech.SUCCESS && tts.setLanguage(Locale.KOREAN).let {
            it != TextToSpeech.LANG_MISSING_DATA && it != TextToSpeech.LANG_NOT_SUPPORTED
        }
        available = ok
        if (!ok) Log.w("Speaker", "한국어 TTS 를 쓸 수 없어요 (status=$status)")
        if (ok) tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {}
            override fun onDone(utteranceId: String?) { main.post { finished(utteranceId) } }
            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) { main.post { finished(utteranceId) } }
            override fun onStop(utteranceId: String?, interrupted: Boolean) { main.post { finished(utteranceId) } }
        })
        val p = pending
        val d = pendingDone
        pending = null
        pendingDone = null
        if (p != null) { if (ok) speak(p, d) else d?.invoke() }
    }

    /** 지금 읽던 것을 끊고 [text] 를 읽는다. [then]: 다 읽은 뒤 할 일 (읽을 수 없으면 바로 실행) */
    fun speak(text: String, then: (() -> Unit)? = null) {
        val clean = cleanForSpeech(text)
        if (clean.isEmpty()) { then?.invoke(); return }
        when (available) {
            null -> { pending = clean; pendingDone = then }
            true -> {
                onDone = null
                val id = "u${++seq}"
                currentId = id
                onDone = then
                speaking = true
                tts.speak(clean, TextToSpeech.QUEUE_FLUSH, null, id)
                // 끝났다는 알림이 오지 않는 기기를 대비해 충분히 지나면 끝난 것으로 본다
                main.postDelayed({ finished(id) }, maxOf(6000L, clean.length * 350L))
            }
            false -> then?.invoke()
        }
    }

    /** 읽기를 멈춘다. 다 읽은 뒤 할 일은 실행하지 않는다 */
    fun stop() {
        pending = null
        pendingDone = null
        onDone = null
        currentId = null
        speaking = false
        if (available == true) tts.stop()
    }

    private fun finished(id: String?) {
        if (id == null || id != currentId) return
        currentId = null
        speaking = false
        val d = onDone
        onDone = null
        d?.invoke()
    }

    /** 목록 기호·따옴표 같은 건 소리 내 읽지 않도록 정리 */
    private fun cleanForSpeech(text: String): String = text
        .replace("•", "")
        .replace("\"", "")
        .lines().map { it.trim() }.filter { it.isNotEmpty() }
        .joinToString(". ")
        .replace(":.", ".")
        .trim()
}
