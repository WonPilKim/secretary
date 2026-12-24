package com.malbiseo.ui.memo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.Photo
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material3.AssistChip
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.FileProvider
import com.malbiseo.data.MemoAttachment
import com.malbiseo.data.NewMemoFile
import com.malbiseo.data.newId
import com.malbiseo.speech.rememberWithMicPermission
import com.malbiseo.ui.auth.LocalUserData
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File

/** 메모 첨부 규칙 (iOS·웹과 같음) */
object MemoMedia {
    /** 메모 하나에 첨부 최대 개수 (사진 + 음성) */
    const val MAX_COUNT = 5
    /** 음성 최대 길이 (초) */
    const val MAX_AUDIO_SEC = 180
    /** 사진 긴 쪽 최대 픽셀 */
    private const val MAX_SIDE = 1280
    /** 파일 하나 최대 크기 (Firestore 문서 1MB 제한 안쪽) */
    private const val MAX_BYTES = 700_000

    fun clock(sec: Int): String = "%d:%02d".format(sec / 60, sec % 60)

    /** 사진을 줄여서 JPEG 로 (긴 쪽 1280px, 700KB 이하). 실패하면 null */
    fun jpeg(context: Context, uri: Uri): ByteArray? = runCatching {
        val bmp: Bitmap = if (Build.VERSION.SDK_INT >= 28) {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { dec, info, _ ->
                val w = info.size.width
                val h = info.size.height
                val scale = minOf(1f, MAX_SIDE.toFloat() / maxOf(w, h))
                dec.setTargetSize((w * scale).toInt().coerceAtLeast(1), (h * scale).toInt().coerceAtLeast(1))
                dec.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
        } else {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            var sample = 1
            while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= MAX_SIDE) sample *= 2
            val raw = context.contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
            } ?: return null
            val scale = minOf(1f, MAX_SIDE.toFloat() / maxOf(raw.width, raw.height))
            if (scale < 1f) Bitmap.createScaledBitmap(raw, (raw.width * scale).toInt(), (raw.height * scale).toInt(), true) else raw
        }
        var q = 80
        var out: ByteArray
        do {
            val bos = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.JPEG, q, bos)
            out = bos.toByteArray()
            q -= 10
        } while (out.size > MAX_BYTES && q >= 20)
        out
    }.getOrNull()
}

/** 첨부 파일 기기 저장 (한 번 받은 파일은 다시 받지 않는다. 로그아웃하면 지운다) */
object MemoFileCache {
    private fun dir(context: Context) = File(context.cacheDir, "memoFiles").apply { mkdirs() }
    fun file(context: Context, id: String) = File(dir(context), id)
    fun load(context: Context, id: String): ByteArray? = file(context, id).takeIf { it.exists() }?.readBytes()
    fun save(context: Context, id: String, data: ByteArray) { runCatching { file(context, id).writeBytes(data) } }
    fun clear(context: Context) { File(context.cacheDir, "memoFiles").deleteRecursively() }
}

/** 음성 첨부 재생 (한 번에 하나) */
object MemoPlayer {
    var playingId by mutableStateOf<String?>(null)
        private set
    private var player: MediaPlayer? = null

    fun toggle(file: File, id: String) {
        if (playingId == id) { stop(); return }
        stop()
        runCatching {
            player = MediaPlayer().apply {
                setDataSource(file.absolutePath)
                setOnCompletionListener { stop() }
                prepare()
                start()
            }
            playingId = id
        }.onFailure { stop() }
    }

    fun stop() {
        runCatching { player?.stop() }
        player?.release()
        player = null
        playingId = null
    }
}

/** 메모 음성 녹음 (AAC m4a, 모노 16kHz 24kbps — 3분에 약 540KB) */
private class MemoRecorder(private val context: Context) {
    private var rec: MediaRecorder? = null
    val file = File(context.cacheDir, "memo-rec.m4a")

    fun start(onMax: () -> Unit): Boolean = runCatching {
        file.delete()
        @Suppress("DEPRECATION")
        val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(context) else MediaRecorder()
        r.setAudioSource(MediaRecorder.AudioSource.MIC)
        r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
        r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
        r.setAudioSamplingRate(16000)
        r.setAudioChannels(1)
        r.setAudioEncodingBitRate(24000)
        r.setMaxDuration(MemoMedia.MAX_AUDIO_SEC * 1000)
        r.setOnInfoListener { _, what, _ -> if (what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED) onMax() }
        r.setOutputFile(file.absolutePath)
        r.prepare()
        r.start()
        rec = r
        true
    }.getOrElse { release(); false }

    /** 멈추고 파일 내용 (실패하면 null) */
    fun stop(): ByteArray? {
        val ok = runCatching { rec?.stop() }.isSuccess
        release()
        val data = if (ok && file.exists()) file.readBytes() else null
        file.delete()
        return data?.takeIf { it.isNotEmpty() }
    }

    fun cancel() {
        runCatching { rec?.stop() }
        release()
        file.delete()
    }

    private fun release() {
        rec?.release()
        rec = null
    }
}

/**
 * 메모 작성·수정 화면의 첨부 칸: [사진] [카메라] [녹음] + 첨부 목록 (✕ 로 빼기)
 * existing: 이미 저장된 첨부, files: 새로 넣은 첨부
 */
@Composable
fun MemoAttachEditor(
    existing: List<MemoAttachment>,
    onRemoveExisting: (MemoAttachment) -> Unit,
    files: List<NewMemoFile>,
    onFilesChange: (List<NewMemoFile>) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val total = existing.size + files.size
    val left = MemoMedia.MAX_COUNT - total
    // 사진 여러 장이 따로 처리되어도 서로 덮어쓰지 않도록 가장 최근 목록을 들고 있는다
    val holder = remember { arrayOf(files) }
    holder[0] = files

    fun addPhoto(uri: Uri) {
        scope.launch {
            val d = withContext(Dispatchers.IO) { MemoMedia.jpeg(context, uri) }
            if (d == null) {
                Toast.makeText(context, "사진을 넣지 못했어요.", Toast.LENGTH_SHORT).show()
            } else if (existing.size + holder[0].size < MemoMedia.MAX_COUNT) {
                holder[0] = holder[0] + NewMemoFile(newId().toString(), "photo", "image/jpeg", d)
                onFilesChange(holder[0])
            }
        }
    }

    val pickPhotos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(MemoMedia.MAX_COUNT)) { uris ->
        uris.take(left.coerceAtLeast(0)).forEach { addPhoto(it) }
    }
    val camFile = remember { File(context.cacheDir, "shared/memo-camera.jpg") }
    val camUri = remember {
        camFile.parentFile?.mkdirs()
        FileProvider.getUriForFile(context, context.packageName + ".fileprovider", camFile)
    }
    val takePhoto = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok ->
        if (ok) addPhoto(camUri)
    }

    val recorder = remember { MemoRecorder(context) }
    var recording by remember { mutableStateOf(false) }
    var sec by remember { mutableIntStateOf(0) }

    fun stopRec() {
        if (!recording) return
        recording = false
        val d = recorder.stop()
        when {
            d == null -> Toast.makeText(context, "녹음을 저장하지 못했어요.", Toast.LENGTH_SHORT).show()
            d.size > 900_000 -> Toast.makeText(context, "음성이 너무 커서 넣지 못했어요.", Toast.LENGTH_SHORT).show()
            else -> {
                holder[0] = holder[0] + NewMemoFile(newId().toString(), "audio", "audio/mp4", d, sec.coerceAtLeast(1))
                onFilesChange(holder[0])
            }
        }
    }
    val startRec = rememberWithMicPermission {
        MemoPlayer.stop()
        sec = 0
        recording = recorder.start(onMax = { scope.launch { stopRec() } })
        if (!recording) Toast.makeText(context, "녹음을 시작하지 못했어요.", Toast.LENGTH_SHORT).show()
    }
    LaunchedEffect(recording) {
        while (recording) {
            delay(1000)
            if (recording) sec++
        }
    }
    DisposableEffect(Unit) { onDispose { if (recording) recorder.cancel() } }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (recording) {
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp))
                    .background(MaterialTheme.colorScheme.surfaceVariant).padding(horizontal = 12.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(Color(0xFFE5484D)))
                Spacer(Modifier.width(8.dp))
                Text(
                    "녹음 중 ${MemoMedia.clock(sec)} / ${MemoMedia.clock(MemoMedia.MAX_AUDIO_SEC)}",
                    style = MaterialTheme.typography.bodyMedium,
                    modifier = Modifier.weight(1f),
                )
                TextButton(onClick = { recording = false; recorder.cancel() }) { Text("취소") }
                TextButton(onClick = { stopRec() }) {
                    Icon(Icons.Filled.Stop, contentDescription = null, tint = Color(0xFFE5484D))
                    Spacer(Modifier.width(4.dp))
                    Text("멈추기", color = Color(0xFFE5484D))
                }
            }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                AssistChip(
                    onClick = { pickPhotos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                    enabled = left > 0,
                    label = { Text("사진") },
                    leadingIcon = { Icon(Icons.Filled.PhotoLibrary, contentDescription = null, modifier = Modifier.size(18.dp)) },
                )
                AssistChip(
                    onClick = {
                        runCatching { takePhoto.launch(camUri) }
                            .onFailure { Toast.makeText(context, "카메라를 열지 못했어요.", Toast.LENGTH_SHORT).show() }
                    },
                    enabled = left > 0,
                    label = { Text("카메라") },
                    leadingIcon = { Icon(Icons.Filled.PhotoCamera, contentDescription = null, modifier = Modifier.size(18.dp)) },
                )
                AssistChip(
                    onClick = { startRec() },
                    enabled = left > 0,
                    label = { Text("녹음") },
                    leadingIcon = { Icon(Icons.Filled.Mic, contentDescription = null, modifier = Modifier.size(18.dp)) },
                )
                Spacer(Modifier.weight(1f))
                Text("$total/${MemoMedia.MAX_COUNT}", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }

        if (total > 0) {
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                existing.forEach { a ->
                    RemovableTile(onRemove = { onRemoveExisting(a) }) {
                        if (a.type == "photo") MemoPhotoThumb(a, size = 72) else AudioTile(a.sec)
                    }
                }
                files.forEach { f ->
                    RemovableTile(onRemove = { holder[0] = holder[0].filterNot { it.id == f.id }; onFilesChange(holder[0]) }) {
                        if (f.type == "photo") {
                            val bmp = remember(f.id) { BitmapFactory.decodeByteArray(f.data, 0, f.data.size)?.asImageBitmap() }
                            if (bmp != null) {
                                Image(bmp, contentDescription = "첨부 사진", contentScale = ContentScale.Crop,
                                    modifier = Modifier.size(72.dp).clip(RoundedCornerShape(12.dp)))
                            }
                        } else {
                            AudioTile(f.sec)
                        }
                    }
                }
            }
        }
        Text(
            "사진·음성은 메모 하나에 ${MemoMedia.MAX_COUNT}개까지, 음성은 3분까지 넣을 수 있어요.",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun RemovableTile(onRemove: () -> Unit, content: @Composable () -> Unit) {
    Box(Modifier.padding(top = 6.dp, end = 6.dp)) {
        content()
        Box(
            Modifier.align(Alignment.TopEnd).padding(0.dp).size(24.dp).clip(CircleShape)
                .background(Color.Black.copy(alpha = 0.6f)).clickable(onClick = onRemove),
            contentAlignment = Alignment.Center,
        ) { Icon(Icons.Filled.Close, contentDescription = "첨부 빼기", tint = Color.White, modifier = Modifier.size(16.dp)) }
    }
}

@Composable
private fun AudioTile(sec: Int) {
    Column(
        Modifier.size(72.dp).clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f)),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Icon(Icons.Filled.GraphicEq, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
        Text(MemoMedia.clock(sec), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
    }
}

/** 첨부 파일 받기: 기기에 있으면 그것을, 없으면 받아서 저장 */
@Composable
private fun rememberMemoFile(id: String): Pair<ByteArray?, Boolean> {
    val context = LocalContext.current
    val repo = LocalUserData.current.memos
    var data by remember(id) { mutableStateOf<ByteArray?>(null) }
    var failed by remember(id) { mutableStateOf(false) }
    LaunchedEffect(id) {
        val d = withContext(Dispatchers.IO) {
            MemoFileCache.load(context, id) ?: runCatching { repo.file(id) }.getOrNull()?.also { MemoFileCache.save(context, id, it) }
        }
        if (d == null) failed = true else data = d
    }
    return data to failed
}

/** 메모 카드 안의 첨부: 사진 미리보기(누르면 크게), 음성(누르면 재생) */
@Composable
fun MemoAttachRow(attachments: List<MemoAttachment>) {
    var viewing by remember { mutableStateOf<ImageBitmap?>(null) }
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        attachments.forEach { a ->
            if (a.type == "photo") MemoPhotoThumb(a, size = 84, onOpen = { viewing = it }) else MemoAudioPill(a)
        }
    }
    viewing?.let { img -> PhotoViewer(img) { viewing = null } }
}

@Composable
private fun MemoPhotoThumb(a: MemoAttachment, size: Int, onOpen: ((ImageBitmap) -> Unit)? = null) {
    val (data, failed) = rememberMemoFile(a.id)
    val bmp = remember(data) { data?.let { BitmapFactory.decodeByteArray(it, 0, it.size)?.asImageBitmap() } }
    Box(
        Modifier.size(size.dp).clip(RoundedCornerShape(12.dp))
            .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.08f))
            .clickable(enabled = bmp != null && onOpen != null) { bmp?.let { onOpen?.invoke(it) } },
        contentAlignment = Alignment.Center,
    ) {
        when {
            bmp != null -> Image(bmp, contentDescription = "첨부 사진", contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            failed -> Icon(Icons.Filled.Photo, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            else -> CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
        }
    }
}

@Composable
private fun MemoAudioPill(a: MemoAttachment) {
    val context = LocalContext.current
    val (data, failed) = rememberMemoFile(a.id)
    val playing = MemoPlayer.playingId == a.id
    DisposableEffect(a.id) { onDispose { if (MemoPlayer.playingId == a.id) MemoPlayer.stop() } }
    Row(
        Modifier.height(40.dp).clip(RoundedCornerShape(20.dp))
            .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f))
            .clickable(enabled = data != null) {
                if (data != null) {
                    val f = MemoFileCache.file(context, a.id)
                    if (!f.exists()) MemoFileCache.save(context, a.id, data)
                    MemoPlayer.toggle(f, a.id)
                }
            }
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        when {
            data == null && !failed -> CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
            failed -> Icon(Icons.Filled.Cancel, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(18.dp))
            else -> Icon(
                if (playing) Icons.Filled.Stop else Icons.Filled.PlayArrow,
                contentDescription = if (playing) "음성 멈추기" else "음성 재생",
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(20.dp),
            )
        }
        Spacer(Modifier.width(6.dp))
        Text("음성 ${MemoMedia.clock(a.sec)}", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
    }
}

/** 사진 크게 보기 */
@Composable
private fun PhotoViewer(img: ImageBitmap, onClose: () -> Unit) {
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize().background(Color.Black).clickable(onClick = onClose)) {
            Image(img, contentDescription = "첨부 사진", contentScale = ContentScale.Fit, modifier = Modifier.fillMaxSize())
            IconButton(onClick = onClose, modifier = Modifier.align(Alignment.TopEnd).padding(12.dp)) {
                Icon(Icons.Filled.Close, contentDescription = "닫기", tint = Color.White)
            }
        }
    }
}
