import SwiftUI
import UniformTypeIdentifiers
import FinanceCore

/// Imports Nifty 50 / Sensex daily history from a CSV the user downloaded.
struct IndexImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var index: BenchmarkIndex = .nifty50
    @State private var points: [IndexPoint] = []
    @State private var fileNames: [String] = []
    @State private var error: String?
    @State private var showPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Import index history").font(.title2.weight(.bold))
            Text("Finance Checkin never goes online, so benchmark data comes from files you download yourself:")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Label("Nifty 50: niftyindices.com → Reports → Historical Data → Index Price (or nseindia.com → Indices → Historical data). Download CSV.", systemImage: "1.circle")
                Label("Sensex: bseindia.com → Indices → Index Archive → S&P BSE SENSEX. Download CSV.", systemImage: "2.circle")
                Label("You can import several files (e.g. one per year); overlapping days are merged.", systemImage: "3.circle")
            }
            .font(.callout)

            Picker("Index", selection: $index) {
                ForEach(BenchmarkIndex.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 280)

            HStack {
                Button("Choose CSV files…") { showPicker = true }
                if !points.isEmpty, let first = points.first, let last = points.last {
                    Text("\(points.count) days · \(first.date.shortIndian) – \(last.date.shortIndian)").foregroundStyle(.secondary)
                }
            }
            if !fileNames.isEmpty { Text(fileNames.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
            if let error { Text(error).foregroundStyle(Theme.loss) }
            if let existing = model.portfolio.indices[index], let r = existing.range {
                Text("Already have \(existing.points.count) days (\(r.lowerBound.shortIndian) – \(r.upperBound.shortIndian)).").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Import") {
                    let pts = points
                    let idx = index
                    model.update { $0.importIndex(idx, points: pts) }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(points.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 640, height: 440)
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.commaSeparatedText, .plainText], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            load(urls)
        }
    }

    private func load(_ urls: [URL]) {
        error = nil
        var all: [IndexPoint] = points
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                if let guess = IndexCSVParser.guessIndex(fileName: url.lastPathComponent, text: text), fileNames.isEmpty { index = guess }
                all += try IndexCSVParser.parse(text)
                fileNames.append(url.lastPathComponent)
            } catch {
                self.error = "\(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
        points = IndexSeries(index: index, points: all).points
    }
}
