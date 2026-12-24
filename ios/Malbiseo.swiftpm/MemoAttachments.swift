import SwiftUI
import UIKit
import AVFoundation
import PhotosUI

/// 메모 첨부 규칙 (안드로이드·웹과 같음)
enum MemoMedia {
    /// 메모 하나에 첨부 최대 개수 (사진 + 음성)
    static let maxCount = 5
    /// 음성 최대 길이 (초)
    static let maxAudioSec = 180
    /// 사진 긴 쪽 최대 픽셀
    static let maxSide: CGFloat = 1280
    /// 파일 하나 최대 크기 (Firestore 문서 1MB 제한 안쪽)
    static let maxBytes = 700_000

    /// 사진을 줄여서 JPEG 로 (긴 쪽 1280px, 700KB 이하)
    static func jpeg(_ image: UIImage) -> Data? {
        let w: CGFloat = image.size.width
        let h: CGFloat = image.size.height
        guard w > 0, h > 0 else { return nil }
        let scale: CGFloat = min(1, maxSide / max(w, h))
        let size = CGSize(width: floor(w * scale), height: floor(h * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        var q: CGFloat = 0.75
        while q > 0.2 {
            if let d = resized.jpegData(compressionQuality: q), d.count <= maxBytes { return d }
            q -= 0.1
        }
        return resized.jpegData(compressionQuality: 0.2)
    }

    static func clock(_ sec: Int) -> String {
        let m: Int = sec / 60
        let r: Int = sec % 60
        return String(m) + ":" + (r < 10 ? "0" : "") + String(r)
    }
}

/// 첨부 파일 기기 저장 (한 번 받은 파일은 다시 받지 않는다. 로그아웃하면 지운다)
enum MemoFileCache {
    private static var dir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("memoFiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func url(_ id: String) -> URL { dir.appendingPathComponent(id) }
    static func load(_ id: String) -> Data? { try? Data(contentsOf: url(id)) }
    static func save(_ data: Data, id: String) { try? data.write(to: url(id), options: .atomic) }
    static func remove(_ id: String) { try? FileManager.default.removeItem(at: url(id)) }
    static func clearAll() { try? FileManager.default.removeItem(at: dir) }
}

/// 메모 음성 녹음 (AAC m4a, 모노 16kHz 24kbps — 3분에 약 540KB)
@MainActor
final class MemoRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published private(set) var recording = false
    @Published private(set) var seconds = 0
    @Published var errorMessage: String?
    /// 녹음이 끝나면 (파일, 길이)
    var onFinish: (Data, Int) -> Void = { _, _ in }

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var fileURL: URL { FileManager.default.temporaryDirectory.appendingPathComponent("memo-rec.m4a") }

    func start() async {
        errorMessage = nil
        let ok: Bool = await withCheckedContinuation { c in
            AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) }
        }
        guard ok else {
            errorMessage = "설정 > 말비서에서 마이크를 허용해 주세요."
            return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try audio.setActive(true)
            try? FileManager.default.removeItem(at: fileURL)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 16000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 24000,
            ]
            let r = try AVAudioRecorder(url: fileURL, settings: settings)
            r.delegate = self
            guard r.record(forDuration: TimeInterval(MemoMedia.maxAudioSec)) else {
                errorMessage = "녹음을 시작하지 못했어요."
                return
            }
            recorder = r
            seconds = 0
            recording = true
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let r = self.recorder else { return }
                    self.seconds = Int(r.currentTime)
                }
            }
        } catch {
            errorMessage = "녹음을 시작하지 못했어요."
        }
    }

    func stop() {
        recorder?.stop()
    }

    func cancel() {
        recorder?.delegate = nil
        recorder?.stop()
        cleanup()
        try? FileManager.default.removeItem(at: fileURL)
    }

    nonisolated func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor in self.finish(ok: flag) }
    }

    private func finish(ok: Bool) {
        let sec: Int = max(1, seconds)
        cleanup()
        guard ok, let d = try? Data(contentsOf: fileURL), !d.isEmpty else {
            errorMessage = "녹음을 저장하지 못했어요."
            return
        }
        try? FileManager.default.removeItem(at: fileURL)
        onFinish(d, sec)
    }

    private func cleanup() {
        timer?.invalidate()
        timer = nil
        recorder = nil
        recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// 음성 첨부 재생 (한 번에 하나, 화면에서만 부른다)
final class MemoPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = MemoPlayer()
    @Published private(set) var playingId: String?
    private var player: AVAudioPlayer?

    func toggle(id: String, data: Data) {
        if playingId == id {
            stop()
            return
        }
        stop()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.play()
            player = p
            playingId = id
        } catch {
            playingId = nil
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playingId = nil
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.stop() }
    }
}

/// 카메라로 사진 찍기
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// 새 메모 화면의 첨부 칸: [사진] [카메라] [녹음] + 고른 첨부
struct MemoAttachEditor: View {
    @Binding var files: [NewMemoFile]
    @StateObject private var rec = MemoRecorder()
    @State private var picks: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var note: String?

    private var left: Int { MemoMedia.maxCount - files.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if rec.recording {
                HStack(spacing: 10) {
                    Circle().fill(Color.red).frame(width: 10, height: 10)
                    Text("녹음 중 " + MemoMedia.clock(rec.seconds) + " / " + MemoMedia.clock(MemoMedia.maxAudioSec))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                    Spacer()
                    Button("취소") { rec.cancel() }.foregroundColor(.subText)
                    Button { rec.stop() } label: {
                        Label("멈추기", systemImage: "stop.fill").font(.subheadline.weight(.bold))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Color.red.opacity(0.15)).foregroundColor(.red)
                            .clipShape(Capsule())
                    }
                }
                .padding(12)
                .background(Color.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                HStack(spacing: 8) {
                    PhotosPicker(selection: $picks, maxSelectionCount: max(1, left), matching: .images) {
                        chip("사진", "photo.on.rectangle")
                    }
                    .disabled(left <= 0)
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: { chip("카메라", "camera") }
                            .disabled(left <= 0)
                    }
                    Button { Task { await rec.start() } } label: { chip("녹음", "mic") }
                        .disabled(left <= 0)
                    Spacer()
                    Text(String(files.count) + "/" + String(MemoMedia.maxCount))
                        .font(.caption).foregroundColor(.subText)
                }
            }

            if !files.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(files) { f in
                            ZStack(alignment: .topTrailing) {
                                pendingTile(f)
                                Button {
                                    files.removeAll { $0.id == f.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill").font(.title3)
                                        .foregroundStyle(.white, .black.opacity(0.6))
                                }
                                .offset(x: 6, y: -6)
                                .accessibilityLabel("첨부 빼기")
                            }
                        }
                    }
                    .padding(.top, 6).padding(.trailing, 6)
                }
            }

            if let n = note ?? rec.errorMessage {
                Text(n).font(.footnote).foregroundColor(.subText)
            }
            Text("사진·음성은 메모 하나에 " + String(MemoMedia.maxCount) + "개까지, 음성은 3분까지 넣을 수 있어요.")
                .font(.footnote).foregroundColor(.subText)
        }
        .onAppear {
            rec.onFinish = { data, sec in
                guard files.count < MemoMedia.maxCount else { return }
                if data.count > 900_000 { note = "음성이 너무 커서 넣지 못했어요."; return }
                files.append(NewMemoFile(id: FirebaseREST.newId(), type: "audio", mime: "audio/mp4", data: data, sec: sec))
            }
        }
        .onDisappear { if rec.recording { rec.cancel() } }
        .onChange(of: picks) { items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    guard files.count < MemoMedia.maxCount else { break }
                    if let raw = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: raw), let d = MemoMedia.jpeg(img) {
                        files.append(NewMemoFile(id: FirebaseREST.newId(), type: "photo", mime: "image/jpeg", data: d))
                    }
                }
                picks = []
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { img in
                if files.count < MemoMedia.maxCount, let d = MemoMedia.jpeg(img) {
                    files.append(NewMemoFile(id: FirebaseREST.newId(), type: "photo", mime: "image/jpeg", data: d))
                }
            }
            .ignoresSafeArea()
        }
    }

    private func chip(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.brand.opacity(left > 0 ? 0.12 : 0.05))
            .foregroundColor(left > 0 ? .brand : .subText)
            .clipShape(Capsule())
    }

    @ViewBuilder private func pendingTile(_ f: NewMemoFile) -> some View {
        if f.type == "photo", let img = UIImage(data: f.data) {
            Image(uiImage: img).resizable().scaledToFill()
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            VStack(spacing: 4) {
                Image(systemName: "waveform").font(.title3)
                Text(MemoMedia.clock(f.sec)).font(.caption.weight(.semibold)).monospacedDigit()
            }
            .foregroundColor(.brand)
            .frame(width: 72, height: 72)
            .background(Color.brand.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

/// 메모 카드 안의 첨부: 사진 미리보기(누르면 크게), 음성(누르면 재생)
struct MemoAttachRow: View {
    let attachments: [MemoAttachment]
    @State private var viewing: ViewingPhoto?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { a in
                    if a.type == "photo" {
                        MemoPhotoThumb(att: a) { img in viewing = ViewingPhoto(image: img) }
                    } else {
                        MemoAudioPill(att: a)
                    }
                }
            }
        }
        .fullScreenCover(item: $viewing) { v in PhotoViewer(image: v.image) }
    }
}

struct ViewingPhoto: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct MemoPhotoThumb: View {
    @EnvironmentObject var model: AppModel
    let att: MemoAttachment
    var onOpen: (UIImage) -> Void
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Button {
            if let image { onOpen(image) }
        } label: {
            ZStack {
                Color.brand.opacity(0.08)
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "photo").foregroundColor(.subText)
                } else {
                    ProgressView()
                }
            }
            .frame(width: 84, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("첨부 사진 크게 보기")
        .task(id: att.id) {
            if image != nil { return }
            if let d = await model.memoFile(att.id), let img = UIImage(data: d) { image = img } else { failed = true }
        }
    }
}

struct MemoAudioPill: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var player = MemoPlayer.shared
    let att: MemoAttachment
    @State private var loading = false

    private var playing: Bool { player.playingId == att.id }

    var body: some View {
        Button {
            if playing {
                player.stop()
                return
            }
            loading = true
            Task {
                let d = await model.memoFile(att.id)
                loading = false
                if let d { player.toggle(id: att.id, data: d) }
            }
        } label: {
            HStack(spacing: 6) {
                if loading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: playing ? "stop.fill" : "play.fill")
                }
                Text("음성 " + MemoMedia.clock(att.sec)).monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).frame(height: 40)
            .background(Color.brand.opacity(0.12))
            .foregroundColor(.brand)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(playing ? "음성 멈추기" : "음성 재생")
    }
}

/// 사진 크게 보기 (두 손가락으로 확대)
struct PhotoViewer: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Image(uiImage: image).resizable().scaledToFit()
                .scaleEffect(scale)
                .gesture(MagnificationGesture().onChanged { v in scale = max(1, min(4, v)) }
                    .onEnded { _ in withAnimation { if scale < 1.1 { scale = 1 } } })
                .onTapGesture(count: 2) { withAnimation { scale = scale > 1 ? 1 : 2 } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 16) {
                ShareLink(item: Image(uiImage: image), preview: SharePreview("사진", image: Image(uiImage: image))) {
                    Image(systemName: "square.and.arrow.up").font(.title3).foregroundColor(.white)
                }
                .accessibilityLabel("사진 저장·공유")
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.title3.weight(.bold)).foregroundColor(.white)
                }
                .accessibilityLabel("닫기")
            }
            .padding(20)
        }
    }
}
