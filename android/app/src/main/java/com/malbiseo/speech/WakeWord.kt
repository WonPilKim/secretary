package com.malbiseo.speech

import android.content.Context
import android.media.AudioManager

/**
 * 호출어 "말비서" — 앱을 켜 둔 채 "말비서"라고 부르면 대답하고 명령을 듣는다 (iPhone 과 같은 규칙).
 * 인식기가 "발비서", "말삐서", "마비서"처럼 적는 경우도 받아들인다.
 */
object WakeWord {
    private val WAKE = Regex("(?:[말발]\\s*[비삐]\\s*[서써]|마\\s*비\\s*서)(?:\\s*(?:야|아|님|씨))?[\\s,.!?~]*")

    /** 호출어가 있으면 그 뒤의 명령("" = 부르기만 함), 없으면 null */
    fun commandAfter(text: String, callName: String): String? {
        val m = WAKE.findAll(text).lastOrNull() ?: return null
        return stripEcho(text.substring(m.range.last + 1), callName)
    }

    /** 비서가 한 "네, ○○님"이 마이크에 들어온 경우 떼어 낸다 */
    fun stripEcho(text: String, callName: String): String {
        var t = text.trim()
        val name = Regex.escape(callName.trim())
        val echo = Regex("^(?:네[,.\\s]*)?(?:대표님|${if (name.isEmpty()) "대표" else name}\\s*님)?[\\s,.!?]*")
        t = t.replaceFirst(echo, "")
        return t.trim()
    }

    /** 대답할 때 부를 이름: "네, 원앤님" (이름이 없으면 "네, 대표님") */
    fun yesText(callName: String): String =
        if (callName.isBlank() || callName == "회원" || '@' in callName) "네, 대표님" else "네, ${callName}님"
}

/**
 * 호출어를 기다리는 동안 인식기가 다시 시작될 때마다 나는 "띵" 소리를 끈다.
 * 우리가 끈 소리만 기억했다가 다시 켠다 (원래 꺼져 있던 소리는 건드리지 않음).
 */
class BeepMuter(context: Context) {
    private val audio = context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val streams = intArrayOf(AudioManager.STREAM_MUSIC, AudioManager.STREAM_NOTIFICATION, AudioManager.STREAM_SYSTEM)
    private val mutedByUs = mutableSetOf<Int>()

    fun mute() {
        for (s in streams) {
            if (s in mutedByUs) continue
            runCatching {
                if (!audio.isStreamMute(s)) {
                    audio.adjustStreamVolume(s, AudioManager.ADJUST_MUTE, 0)
                    mutedByUs += s
                }
            } // 방해 금지 모드에서는 알림 소리를 바꿀 수 없을 수 있다 → 무시
        }
    }

    fun unmute() {
        for (s in mutedByUs) runCatching { audio.adjustStreamVolume(s, AudioManager.ADJUST_UNMUTE, 0) }
        mutedByUs.clear()
    }
}
