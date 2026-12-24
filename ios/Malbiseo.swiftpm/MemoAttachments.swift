import SwiftUI
import UIKit
import AVFoundation
import PhotosUI

/// 메모 첨부 규칙 (안드로이드·웹과 같음)
enum MemoMedia {
    /// 메모 하나에 첨부 최대 개수 (사진 + 음성)
    static let maxCount = 5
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

/// 새 메모 화면의 첨부 칸: [사진] [카메라] + 고른 사진
struct MemoAttachEditor: View {
    @Binding var files: [NewMemoFile]
    @State private var picks: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var note: String?

    private var left: Int { MemoMedia.maxCount - files.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    PhotosPicker(selection: $picks, maxSelectionCount: max(1, left), matching: .images) {
                        chip("사진", "photo.on.rectangle")
                    }
                    .disabled(left <= 0)
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: { chip("카메라", "camera") }
                            .disabled(left <= 0)
                    }
                    Spacer()
                    Text(String(files.count) + "/" + String(MemoMedia.maxCount))
                        .font(.caption).foregroundColor(.subText)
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

            if let n = note {
                Text(n).font(.footnote).foregroundColor(.subText)
            }
            Text("사진은 메모 하나에 " + String(MemoMedia.maxCount) + "장까지 넣을 수 있어요.")
                .font(.footnote).foregroundColor(.subText)
        }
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
