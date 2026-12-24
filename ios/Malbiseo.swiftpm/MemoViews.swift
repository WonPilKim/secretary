import SwiftUI
import UIKit

/// 메모 탭: 검색, 목록(카드), 새 메모, 복사·삭제
struct MemoTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""
    @State private var showNew = false
    @State private var toDelete: Memo?

    private var filtered: [Memo] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? model.memos : model.memos.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            TabScreen {
                ScreenHeader(title: "메모", subtitle: "생각을 바로 적어두세요")

                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.subText)
                    TextField("메모 검색", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.subText) }
                            .accessibilityLabel("검색어 지우기")
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Color.cardBackground)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.cardBorder, lineWidth: 1))
                .padding(.horizontal, 16)

                if model.loading && model.memos.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if filtered.isEmpty {
                    EmptyStateView(systemName: "note.text",
                                   title: model.memos.isEmpty ? "아직 메모가 없어요" : "검색 결과가 없어요",
                                   message: model.memos.isEmpty ? "오른쪽 아래 + 버튼으로 메모를 추가해 보세요" : "다른 단어로 찾아보세요")
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { memo in
                            MemoCard(memo: memo, onDelete: { toDelete = memo })
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 72)
                }
            }

            Button { showNew = true } label: {
                Label("메모", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .background(Color.brand)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            }
            .padding(20)
        }
        .sheet(isPresented: $showNew) { NewMemoView() }
        .alert("메모 삭제", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })) {
            Button("삭제", role: .destructive) {
                if let m = toDelete { Task { await model.deleteMemo(m) } }
                toDelete = nil
            }
            Button("취소", role: .cancel) { toDelete = nil }
        } message: {
            Text("정말 삭제할까요?")
        }
    }
}

struct MemoCard: View {
    let memo: Memo
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                if !memo.text.isEmpty {
                    Text(memo.text).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                }
                if let atts = memo.attachments, !atts.isEmpty {
                    MemoAttachRow(attachments: atts)
                }
                Text(Fmt.shortDateTime.string(from: memo.createdAt)).font(.caption).foregroundColor(.subText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Menu {
                ShareLink(item: ShareText.memo(memo)) { Label("공유 (카카오톡 등)", systemImage: "square.and.arrow.up") }
                Button { UIPasteboard.general.string = memo.text } label: { Label("복사", systemImage: "doc.on.doc") }
                Button(role: .destructive, action: onDelete) { Label("삭제", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").foregroundColor(.subText).padding(8)
                    .accessibilityLabel("메모 메뉴")
            }
        }
        .card()
        .contextMenu {
            ShareLink(item: ShareText.memo(memo)) { Label("공유 (카카오톡 등)", systemImage: "square.and.arrow.up") }
            Button { UIPasteboard.general.string = memo.text } label: { Label("복사", systemImage: "doc.on.doc") }
            Button(role: .destructive, action: onDelete) { Label("삭제", systemImage: "trash") }
        }
    }
}

/// 새 메모 작성
struct NewMemoView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var files: [NewMemoFile] = []
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                TextEditor(text: $text)
                    .padding(8)
                    .background(Color.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
                    .frame(minHeight: 200)
                Text("키보드로 입력이 안 되면 다른 앱에서 복사한 글을 길게 눌러 붙여넣을 수 있어요.")
                    .font(.footnote).foregroundColor(.subText)
                MemoAttachEditor(files: $files)
                    .padding(.top, 6)
            }
            .padding(16)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("새 메모")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "저장 중…" : "저장") {
                        saving = true
                        Task {
                            let ok = await model.addMemo(text, files: files)
                            saving = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(saving || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && files.isEmpty))
                }
            }
        }
    }
}
