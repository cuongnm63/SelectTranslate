import AppKit
import SwiftUI

struct ResultView: View {
    @ObservedObject var session: TranslationSession
    @ObservedObject private var settings = AppSettings.shared
    var onClose: () -> Void
    /// Dán đè text vào vùng đang chọn ở app nguồn (chế độ viết lại).
    var onReplace: (RichText) -> Void

    private let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(session.source.plain)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .textSelection(.enabled)

                    Divider()

                    if let error = session.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                    }

                    if !session.translation.isEmpty {
                        CopyableBlock(content: translation) {
                            FormattedText(translation)
                                .font(.body)
                                .textSelection(.enabled)
                        }
                    } else if session.isLoading, session.replies.isEmpty {
                        Text(isRewrite ? "Đang viết lại…" : "Đang dịch…").foregroundStyle(.secondary)
                    }

                    if !session.replies.isEmpty {
                        if !isRewrite {
                            Text("Gợi ý trả lời")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                        }
                        ForEach(session.replies) { reply in
                            ReplyRow(
                                reply: reply,
                                isMarkdown: isRewrite && session.source.isMarkdown,
                                onReplace: isRewrite ? onReplace : nil
                            )
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .frame(
            minWidth: PopupController.resultMinSize.width, maxWidth: .infinity,
            minHeight: PopupController.resultMinSize.height, maxHeight: .infinity
        )
        .background(.regularMaterial, in: shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.12)))
        .clipShape(shape)
    }

    private var isRewrite: Bool { session.mode == .rewrite }

    private var translation: RichText {
        RichText(text: session.translation, isMarkdown: session.source.isMarkdown)
    }

    private var title: String {
        if isRewrite { return "Viết lại bằng tiếng Anh" }
        return session.sourceLang.isEmpty ? "Claude" : "\(session.sourceLang) → \(settings.targetLanguage)"
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: isRewrite ? "wand.and.stars" : "character.bubble")
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer()
            if session.isLoading {
                ProgressView().controlSize(.small)
            }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Đóng (Esc)")
        }
    }
}

struct ReplyRow: View {
    let reply: TranslationSession.Reply
    let isMarkdown: Bool
    var onReplace: ((RichText) -> Void)?

    var body: some View {
        let content = RichText(text: reply.text, isMarkdown: isMarkdown)
        CopyableBlock(content: content, onReplace: onReplace) {
            VStack(alignment: .leading, spacing: 4) {
                if !reply.tone.isEmpty {
                    Text(reply.tone)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                FormattedText(content)
                    .font(.callout)
                    .textSelection(.enabled)
                if !reply.meaning.isEmpty {
                    FormattedText(RichText(text: reply.meaning, isMarkdown: isMarkdown))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

/// Khối nội dung có nút copy (và nút thay thế nếu có) ở góc phải.
struct CopyableBlock<Content: View>: View {
    let content: RichText
    var onReplace: ((RichText) -> Void)? = nil
    @ViewBuilder var label: () -> Content
    @ViewState private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            label()
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onReplace {
                Button("Thay thế") { onReplace(content) }
                    .controlSize(.small)
                    .help("Dán đè vào chỗ đang bôi đen")
            }
            Button {
                content.write(to: .general)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .help("Copy")
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
