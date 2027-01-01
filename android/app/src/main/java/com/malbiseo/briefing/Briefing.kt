package com.malbiseo.briefing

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
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.malbiseo.MainActivity
import com.malbiseo.R
import com.malbiseo.data.UserData
import com.malbiseo.reminder.MemoReminder
import com.malbiseo.ui.common.formatDate
import com.malbiseo.ui.common.formatTime
import com.malbiseo.ui.goal.GoalLogic
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.DecimalFormat
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * 아침 브리핑: 날씨(기상청) · 증시(한국은행, 지난 거래일 종가) · 오늘 일정 · 메모 알림 · 회의 할 일 · 목표.
 * iPhone Briefing.swift 와 같은 내용. 일정·메모 등은 내 기록으로 만들고, 날씨·증시만 공공 API 에서 가져온다.
 * API 키는 저장소에 넣지 않고 Firebase 콘솔의 config/briefing 문서(kmaKey, ecosKey)에서 읽는다.
 */
object Briefing {
    const val CHANNEL_ID = "morning_briefing"
    private const val ACTION = "com.malbiseo.BRIEFING"
    private const val REQUEST_CODE = 0x0B81_E700

    // ───────── 설정 (이 기기에만 저장) ─────────
    private fun prefs(context: Context) = context.getSharedPreferences("briefing", Context.MODE_PRIVATE)
    fun enabled(c: Context) = prefs(c).getBoolean("on", false)
    fun minute(c: Context) = prefs(c).getInt("minute", 7 * 60)
    fun regionName(c: Context) = prefs(c).getString("region", "서울") ?: "서울"
    fun weatherOn(c: Context) = prefs(c).getBoolean("weather", true)
    fun marketOn(c: Context) = prefs(c).getBoolean("market", true)
    fun set(c: Context, key: String, value: Any) {
        prefs(c).edit().apply {
            when (value) {
                is Boolean -> putBoolean(key, value)
                is Int -> putInt(key, value)
                is String -> putString(key, value)
            }
        }.apply()
    }
    fun clear(c: Context) = prefs(c).edit().clear().apply()

    /** 기상청 격자 좌표 (nx, ny) */
    data class Region(val name: String, val nx: Int, val ny: Int)
    val regions = listOf(
        Region("서울", 60, 127), Region("인천", 55, 124), Region("수원", 60, 121), Region("성남", 63, 124),
        Region("고양", 57, 128), Region("용인", 64, 119), Region("춘천", 73, 134), Region("원주", 76, 122),
        Region("강릉", 92, 131), Region("청주", 69, 106), Region("천안", 63, 110), Region("대전", 67, 100),
        Region("세종", 66, 103), Region("전주", 63, 89), Region("광주", 58, 74), Region("대구", 89, 90),
        Region("포항", 102, 94), Region("울산", 102, 84), Region("부산", 98, 76), Region("창원", 90, 77),
        Region("제주", 52, 38),
    )
    fun region(c: Context) = regions.firstOrNull { it.name == regionName(c) } ?: regions[0]

    // ───────── 매일 알림 ─────────
    fun createChannel(context: Context) {
        context.getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel(CHANNEL_ID, "아침 브리핑", NotificationManager.IMPORTANCE_HIGH))
    }

    private fun pending(context: Context, flags: Int): PendingIntent? = PendingIntent.getBroadcast(
        context, REQUEST_CODE, Intent(context, BriefingReceiver::class.java).setAction(ACTION),
        PendingIntent.FLAG_IMMUTABLE or flags,
    )

    /** 다음 브리핑 한 번을 예약 (울리면 그다음 날을 다시 예약) */
    fun schedule(context: Context) {
        cancel(context)
        if (!enabled(context)) return
        val m = minute(context)
        var at = LocalDateTime.of(LocalDate.now(), LocalTime.of(m / 60, m % 60))
        if (!at.isAfter(LocalDateTime.now())) at = at.plusDays(1)
        val pi = pending(context, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
        context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, at.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli(), pi,
        )
    }

    fun cancel(context: Context) {
        val pi = pending(context, PendingIntent.FLAG_NO_CREATE) ?: return
        context.getSystemService(AlarmManager::class.java).cancel(pi)
        pi.cancel()
    }

    @SuppressLint("MissingPermission")
    internal fun notify(context: Context, summary: String) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val open = PendingIntent.getActivity(
            context, REQUEST_CODE,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra(MainActivity.EXTRA_OPEN_BRIEFING, true),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val n = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_malbiseo)
            .setColor(0xFF4F46E5.toInt())
            .setContentTitle("☀️ 좋은 아침이에요, 브리핑 들어 보세요")
            .setContentText(summary)
            .setStyle(NotificationCompat.BigTextStyle().bigText("$summary\n누르면 바로 읽어 드려요 🔊"))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        NotificationManagerCompat.from(context).notify(REQUEST_CODE, n)
    }

    // ───────── 날씨 ─────────
    data class Weather(
        val region: String, val min: Double?, val max: Double?, val sky: String,
        val rainHour: Int?, val rainKind: String, val pop: Int,
    )

    private fun httpGet(url: String): String {
        val con = URL(url).openConnection() as HttpURLConnection
        con.connectTimeout = 8000
        con.readTimeout = 8000
        return try { con.inputStream.bufferedReader().readText() } finally { con.disconnect() }
    }

    private val ymd = DateTimeFormatter.ofPattern("yyyyMMdd")

    fun fetchWeather(key: String, r: Region, now: LocalDateTime = LocalDateTime.now()): Weather {
        // 오늘 02시 발표분(02:10 이후 제공)에 오늘 최저·최고가 모두 들어 있다. 그 전이면 어제 23시 발표분.
        val early = now.hour * 60 + now.minute < 2 * 60 + 15
        val baseDay = if (early) now.toLocalDate().minusDays(1) else now.toLocalDate()
        val baseTime = if (early) "2300" else "0200"
        val k = if ("%" in key) key else URLEncoder.encode(key, "UTF-8")
        val body = httpGet(
            "https://apis.data.go.kr/1360000/VilageFcstInfoService_2.0/getVilageFcst?serviceKey=$k" +
                "&pageNo=1&numOfRows=1000&dataType=JSON&base_date=${baseDay.format(ymd)}&base_time=$baseTime&nx=${r.nx}&ny=${r.ny}",
        )
        val items = JSONObject(body).getJSONObject("response").getJSONObject("body")
            .getJSONObject("items").getJSONArray("item")
        val today = now.toLocalDate().format(ymd)
        var tmin: Double? = null
        var tmax: Double? = null
        var skyNoon: Int? = null
        var pop = 0
        var rainHour: Int? = null
        var rainCode = 0
        for (i in 0 until items.length()) {
            val it = items.getJSONObject(i)
            if (it.optString("fcstDate") != today) continue
            val hour = it.optString("fcstTime", "0000").take(2).toIntOrNull() ?: 0
            val raw = it.optString("fcstValue")
            when (it.optString("category")) {
                "TMN" -> tmin = raw.toDoubleOrNull()
                "TMX" -> tmax = raw.toDoubleOrNull()
                "SKY" -> if (hour == 12 || skyNoon == null) skyNoon = raw.toIntOrNull()
                "POP" -> if (hour in 6..21) pop = maxOf(pop, raw.toIntOrNull() ?: 0)
                "PTY" -> {
                    val c = raw.toIntOrNull() ?: 0
                    if (c > 0 && hour in 6..21 && rainHour == null) { rainHour = hour; rainCode = c }
                }
            }
        }
        val sky = when (skyNoon) { 4 -> "흐림"; 3 -> "구름 많음"; else -> "맑음" }
        val kind = mapOf(1 to "비", 2 to "비나 눈", 3 to "눈", 4 to "소나기")[rainCode] ?: "비"
        return Weather(r.name, tmin, tmax, sky, rainHour, kind, pop)
    }

    // ───────── 증시 (한국은행 경제통계시스템, 주식시장(일) 802Y001 · 코스피 0001000 · 코스닥 0089000) ─────────
    data class Index(val name: String, val date: LocalDate, val close: Double, val change: Double) {
        val rate get() = if (close - change != 0.0) change / (close - change) * 100 else 0.0
    }

    fun fetchIndex(key: String, code: String, name: String, today: LocalDate = LocalDate.now()): Index {
        val body = httpGet(
            "https://ecos.bok.or.kr/api/StatisticSearch/$key/json/kr/1/40/802Y001/D/" +
                "${today.minusDays(20).format(ymd)}/${today.format(ymd)}/$code",
        )
        val rows = JSONObject(body).getJSONObject("StatisticSearch").getJSONArray("row")
        val points = (0 until rows.length()).mapNotNull { i ->
            val r = rows.getJSONObject(i)
            val v = r.optString("DATA_VALUE").replace(",", "").toDoubleOrNull() ?: return@mapNotNull null
            r.optString("TIME") to v
        }.sortedBy { it.first }
        require(points.size >= 2) { "증시 자료가 아직 없어요." }
        val last = points.last()
        val prev = points[points.size - 2]
        return Index(name, LocalDate.parse(last.first, ymd), last.second, last.second - prev.second)
    }

    // ───────── 브리핑 만들기 ─────────
    data class Content(
        val date: LocalDate,
        val weather: Weather?,
        val weatherNote: String?,
        val indices: List<Index>,
        val marketNote: String?,
        /** 화면용 "오늘" 줄 (이모지 포함) */
        val lines: List<String>,
        /** 소리로 읽을 전체 문장 */
        val speech: String,
        /** 알림용 한 줄 요약 */
        val summary: String,
    )

    private val num2 = DecimalFormat("#,##0.00")
    fun number(v: Double): String = num2.format(v)
    private fun temp(v: Double): String = v.roundToInt().let { if (it < 0) "영하 ${-it}도" else "${it}도" }

    /** 받침이 있으면 a, 없으면 b ("서울은" / "제주는") */
    fun josa(word: String, a: String, b: String): String {
        val c = word.lastOrNull() ?: return word + b
        if (c !in '가'..'힣') return word + b
        return word + if ((c - '가') % 28 == 0) b else a
    }

    private fun dayWord(d: LocalDate, today: LocalDate): String = when (d) {
        today.minusDays(1) -> "어제"
        today -> "오늘"
        else -> "${d.monthValue}월 ${d.dayOfMonth}일"
    }

    private fun changeWords(a: Index, first: Boolean): String {
        val pt = number(abs(a.change))
        val pc = String.format(Locale.US, "%.1f", abs(a.rate))
        if (abs(a.rate) < 0.05) return if (first) "전날과 거의 같아요." else "거의 그대로예요."
        val dir = if (a.change > 0) "올랐어요." else "내렸어요."
        return if (first) "전날보다 ${pt}포인트, $pc% $dir" else "${pt}포인트, $pc% $dir"
    }

    private suspend fun keys(): Pair<String, String> = runCatching {
        val d = FirebaseFirestore.getInstance().collection("config").document("briefing").get().await()
        (d.getString("kmaKey").orEmpty().trim()) to (d.getString("ecosKey").orEmpty().trim())
    }.getOrDefault("" to "")

    suspend fun build(context: Context, data: UserData): Content = coroutineScope {
        val now = LocalDateTime.now()
        val today = now.toLocalDate()
        val wantWeather = weatherOn(context)
        val wantMarket = marketOn(context)
        val (kma, ecos) = withTimeoutOrNull(6_000) { keys() } ?: ("" to "")
        val r = region(context)

        val w = async(Dispatchers.IO) { if (wantWeather && kma.isNotEmpty()) runCatching { fetchWeather(kma, r, now) }.getOrNull() else null }
        val kospi = async(Dispatchers.IO) { if (wantMarket && ecos.isNotEmpty()) runCatching { fetchIndex(ecos, "0001000", "코스피", today) }.getOrNull() else null }
        val kosdaq = async(Dispatchers.IO) { if (wantMarket && ecos.isNotEmpty()) runCatching { fetchIndex(ecos, "0089000", "코스닥", today) }.getOrNull() else null }

        val zone = ZoneId.systemDefault()
        val dayStart = today.atStartOfDay(zone).toInstant().toEpochMilli()
        val dayEnd = today.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
        val nowMs = System.currentTimeMillis()
        val schedules = runCatching { data.schedules.listBetween(dayStart, dayEnd) }.getOrDefault(emptyList())
            .filter { !it.done }.sortedBy { it.startAt }
        val memos = runCatching { data.memos.list() }.getOrDefault(emptyList())
            .filter { (it.remindAt ?: 0L) in nowMs until dayEnd }.sortedBy { it.remindAt }
        val meetings = runCatching { data.meetings.recent(30) }.getOrDefault(emptyList())
        val goals = runCatching { data.goals.list() }.getOrDefault(emptyList())
        val habits = goals.filter { it.isHabit }.map { g ->
            g to GoalLogic.progress(g, runCatching { data.goals.listLogs(g.id) }.getOrDefault(emptyList()))
        }.sortedByDescending { it.second.streak }

        val weather = w.await()
        val indices = listOfNotNull(kospi.await(), kosdaq.await())
        val weatherNote = if (wantWeather && weather == null) {
            if (kma.isEmpty()) "날씨 키가 아직 설정되지 않았어요." else "날씨를 받아 오지 못했어요."
        } else null
        val marketNote = if (wantMarket && indices.isEmpty()) {
            if (ecos.isEmpty()) "증시 키가 아직 설정되지 않았어요." else "증시를 받아 오지 못했어요."
        } else null

        val say = mutableListOf<String>()
        val lines = mutableListOf<String>()
        val short = mutableListOf<String>()
        val weekday = today.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.KOREAN)
        say += "좋은 아침이에요. ${today.monthValue}월 ${today.dayOfMonth}일 ${weekday}이에요."

        weather?.let { wx ->
            val skyWord = when (wx.sky) { "맑음" -> "맑고"; "흐림" -> "흐리고"; else -> "구름이 많고" }
            say += "${josa(wx.region, "은", "는")} $skyWord" +
                if (wx.min != null && wx.max != null) ", 최저 ${temp(wx.min)}, 최고 ${temp(wx.max)}예요." else "요."
            wx.rainHour?.let { h ->
                say += "${if (h < 12) "오전" else "오후"} ${if (h > 12) h - 12 else h}시쯤 ${wx.rainKind} 소식이 있어요. 우산 챙기세요."
            } ?: run { if (wx.pop >= 40) say += "비 올 확률이 ${wx.pop}%예요." }
            short += "${wx.region} ${wx.sky} " + if (wx.min != null && wx.max != null) "${wx.min.roundToInt()}° / ${wx.max.roundToInt()}°" else ""
        }
        indices.firstOrNull()?.let { a ->
            var s = "${dayWord(a.date, today)} ${josa(a.name, "은", "는")} ${number(a.close)}로 마감했어요. " + changeWords(a, true)
            indices.getOrNull(1)?.let { b -> s += " ${josa(b.name, "은", "는")} ${number(b.close)}로, " + changeWords(b, false) }
            say += s
            short += "${a.name} ${number(a.close)} ${if (a.change >= 0) "▲" else "▼"}${String.format(Locale.US, "%.1f", abs(a.rate))}%"
        }
        if (schedules.isEmpty()) {
            say += "오늘은 일정이 없어요."
        } else {
            say += "오늘 일정은 ${schedules.size}개예요. " + schedules.take(4).joinToString(", ") { "${formatTime(it.startAt)} ${it.title}" } + "."
            lines += schedules.map { "📅 ${formatTime(it.startAt)} ${it.title}" }
            short += "오늘 일정 ${schedules.size}개"
        }
        if (memos.isNotEmpty()) {
            say += "메모 알림이 ${memos.size}개 있어요. " +
                memos.take(3).joinToString(", ") { "${formatTime(it.remindAt ?: 0L)} ${MemoReminder.split(it.text).first}" } + "."
            lines += memos.map { "🔔 ${formatTime(it.remindAt ?: 0L)} ${MemoReminder.split(it.text).first}" }
        }
        val due = meetings.flatMap { m ->
            m.actions.orEmpty().filter { it.status == "new" && it.kind == "remind" && it.at in 1 until dayEnd }.map { it to m.title }
        }
        if (due.isNotEmpty()) {
            say += "오늘까지 할 일이 있어요. " + due.take(3).joinToString(", ") { it.first.title } + "."
            lines += due.map { "✨ ${it.first.title} 오늘까지 (${it.second.ifBlank { "회의" }})" }
            short += "${due.first().first.title} 오늘까지"
        }
        val best = habits.firstOrNull()
        if (best != null && best.second.streak >= 2) {
            val s = "${best.first.title} ${best.second.streak}일 연속이에요. 오늘도 해 볼까요?"
            say += s
            lines += "🎯 $s"
        } else if (goals.isNotEmpty()) {
            val s = "목표 ${goals.size}개, 오늘도 기록해 보세요."
            say += s
            lines += "🎯 $s"
        }
        say += "오늘도 좋은 하루 보내세요."
        Content(
            date = today, weather = weather, weatherNote = weatherNote, indices = indices, marketNote = marketNote,
            lines = lines, speech = say.joinToString(" "),
            summary = short.filter { it.isNotBlank() }.joinToString(" · ").ifEmpty { "날씨·증시·오늘 일정을 읽어 드릴게요." },
        )
    }

    fun dateLabel(d: LocalDate) = formatDate(d)
}

/** 아침 브리핑 시각이 되면: 다음 날을 예약하고, 한 줄 요약을 넣은 알림을 보낸다 (누르면 앱이 열리며 읽어 준다) */
class BriefingReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Briefing.schedule(context)
        val uid = FirebaseAuth.getInstance().currentUser?.uid ?: return   // 로그아웃했으면 알리지 않음
        val pending = goAsync()
        kotlinx.coroutines.CoroutineScope(Dispatchers.IO).launch {
            try {
                val summary = withTimeoutOrNull(8_000) { Briefing.build(context, UserData(uid)).summary }
                    ?: "날씨·증시·오늘 일정을 읽어 드릴게요."
                withContext(Dispatchers.Main) { Briefing.notify(context, summary) }
            } finally {
                pending.finish()
            }
        }
    }
}
