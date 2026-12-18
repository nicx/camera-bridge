import SwiftUI
import AppKit

struct LogView: View {
    @EnvironmentObject var log: LogStore

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(log.lines.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(8)
                }
                .onChange(of: log.lines.count) { _, count in
                    if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
                }
            }
            Divider()
            HStack {
                Button("Logdatei zeigen") { NSWorkspace.shared.activateFileViewerSelecting([log.logFileURL]) }
                Spacer()
                Button("Leeren") { log.clear() }
            }
            .padding(8)
        }
        .frame(minWidth: 640, minHeight: 360)
    }
}
