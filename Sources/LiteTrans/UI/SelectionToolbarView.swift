import SwiftUI

struct SelectionToolbarView: View {
    let selectedText: String
    let sourceBundleID: String?
    let sourceAppName: String?
    let onTranslate: () -> Void
    let onCopy: () -> Void
    let onQuickAction: (QuickActionKind) -> Void
    let onSpeak: () -> Void
    let onTranslateAndReplace: () -> Void
    let onPause30Min: () -> Void
    let onDisableThisSession: () -> Void
    let onDisableInApp: () -> Void
    let onOpenSettings: () -> Void

    @State private var copied = false

    var body: some View {
        HStack(spacing: 2) {
            ToolbarPillButton(icon: "character.book.closed", title: "翻译", action: onTranslate)
            ToolbarPillButton(icon: copied ? "checkmark" : "doc.on.doc", title: copied ? "已复制" : "复制") {
                onCopy()
                copied = true
            }
            ToolbarPillButton(icon: "wand.and.stars", title: "优化提示词") {
                onQuickAction(.optimizePrompt)
            }
            ToolbarPillButton(icon: "doc.text.magnifyingglass", title: "总结") {
                onQuickAction(.summarize)
            }

            Divider()
                .frame(height: 16)
                .padding(.horizontal, 4)

            Menu {
                Button {
                    onSpeak()
                } label: {
                    Label("朗读", systemImage: "speaker.wave.2")
                }

                Button {
                    onQuickAction(.explain)
                } label: {
                    Label("解释", systemImage: "text.book.closed")
                }

                Button {
                    onTranslateAndReplace()
                } label: {
                    Label("翻译并替换原文", systemImage: "arrow.up.arrow.down")
                }

                Divider()

                Button {
                    onPause30Min()
                } label: {
                    Label("暂停划词 30 分钟", systemImage: "clock")
                }

                Button {
                    onDisableThisSession()
                } label: {
                    Label("本次运行禁用（重启后恢复）", systemImage: "pause.circle")
                }

                if sourceBundleID != nil {
                    let appLabel = sourceAppName.map { "在「\($0)」中永久禁用" } ?? "在此应用中永久禁用"
                    Button {
                        onDisableInApp()
                    } label: {
                        Label(appLabel, systemImage: "nosign")
                    }
                }

                Divider()

                Button {
                    onOpenSettings()
                } label: {
                    Label("更多设置...", systemImage: "gearshape")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.primary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: Color.black.opacity(0.14), radius: 12, x: 0, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .padding(10)
    }
}

private struct ToolbarPillButton: View {
    let icon: String
    let title: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                Text(title)
                    .font(.system(size: 12.5, weight: .regular))
            }
            .foregroundColor(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovering ? Color.primary.opacity(0.07) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .alwaysActiveHover { hovering in
            isHovering = hovering
        }
    }
}
