import SwiftUI
import UniformTypeIdentifiers
import WebKit
import zlib

private struct SeedRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let fileName: String
    let savedFileName: String
    let fileSizeKB: String
    let seed: Int64
    let sourcePath: String
    let worldName: String
    let gameVersion: String
    let spawnX: Int
    let spawnY: Int
    let spawnZ: Int

    init(
        id: UUID = UUID(),
        fileName: String,
        savedFileName: String,
        fileSizeKB: String,
        seed: Int64,
        sourcePath: String,
        worldName: String = "Unknown World",
        gameVersion: String = "1.21.11",
        spawnX: Int = 0,
        spawnY: Int = 64,
        spawnZ: Int = 0
    ) {
        self.id = id
        self.fileName = fileName
        self.savedFileName = savedFileName
        self.fileSizeKB = fileSizeKB
        self.seed = seed
        self.sourcePath = sourcePath
        self.worldName = worldName
        self.gameVersion = gameVersion
        self.spawnX = spawnX
        self.spawnY = spawnY
        self.spawnZ = spawnZ
    }
}

private struct WorldSummary: Equatable {
    let seed: Int64
    let path: String
    let worldName: String
    let gameVersion: String
    let gameMode: String
    let spawnX: Int
    let spawnY: Int
    let spawnZ: Int
}

private enum NBTNode {
    case compound([(type: UInt8, name: String, node: NBTNode)])
    case list(elementType: UInt8, items: [NBTNode])
    case longVal(Int64)
    case intVal(Int32)
    case byteVal(Int8)
    case stringVal(String)
    case other

    var asCompoundPairs: [(type: UInt8, name: String, node: NBTNode)]? {
        if case .compound(let pairs) = self { return pairs }
        return nil
    }

    var asLong: Int64? {
        if case .longVal(let v) = self { return v }
        return nil
    }

    var asInt: Int32? {
        if case .intVal(let v) = self { return v }
        return nil
    }

    var asByte: Int8? {
        if case .byteVal(let v) = self { return v }
        return nil
    }

    var asString: String? {
        if case .stringVal(let v) = self { return v }
        return nil
    }
}

private enum MapRegionKind: CaseIterable {
    case deepOcean
    case ocean
    case plains
    case forest
    case desert
    case taiga
    case mountains
    case snow

    var label: String {
        switch self {
        case .deepOcean: return "Deep Ocean"
        case .ocean: return "Ocean"
        case .plains: return "Plains / Savanna"
        case .forest: return "Forest"
        case .desert: return "Desert / Badlands"
        case .taiga: return "Taiga"
        case .mountains: return "Highlands / Peaks"
        case .snow: return "Snowy / Ice"
        }
    }

    var color: Color {
        switch self {
        case .deepOcean: return Color(red: 0.05, green: 0.16, blue: 0.36)
        case .ocean: return Color(red: 0.10, green: 0.34, blue: 0.62)
        case .plains: return Color(red: 0.36, green: 0.62, blue: 0.25)
        case .forest: return Color(red: 0.18, green: 0.45, blue: 0.19)
        case .desert: return Color(red: 0.78, green: 0.66, blue: 0.36)
        case .taiga: return Color(red: 0.13, green: 0.33, blue: 0.27)
        case .mountains: return Color(red: 0.44, green: 0.46, blue: 0.50)
        case .snow: return Color(red: 0.80, green: 0.88, blue: 0.94)
        }
    }
}

private enum MapMode: String, CaseIterable {
    case webAccurate = "Web Map (Akurat)"
    case localNoise = "Local Noise"
}

private struct SeedWebMapView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.backgroundColor = UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1)
        webView.isOpaque = false
        webView.scrollView.bounces = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if webView.url != url {
            webView.load(URLRequest(url: url))
        }
    }
}

struct ContentView: View {
    private static let historyStorageKey = "WorldSeedViewer.History.v3"

    @State private var showPicker = false
    @State private var seedText = "— — — — — —"
    @State private var currentSummary: WorldSummary?
    @State private var fileName = "level.dat"
    @State private var savedName = "—"
    @State private var fileSizeText = "0 KB"
    @State private var sourceTag = "NBT / GZIP"
    @State private var statusText = "Pilih file level.dat Minecraft Java"
    @State private var isSuccess = false
    @State private var copiedMain = false
    @State private var copiedRowID: UUID?
    @State private var history: [SeedRecord] = Self.loadHistory()

    // Map Mode & Interactive Local Map State
    @State private var mapMode: MapMode = .webAccurate
    @State private var mapCenterX: Double = 0
    @State private var mapCenterZ: Double = 0
    @State private var dragStartX: Double?
    @State private var dragStartZ: Double?
    @State private var blockPerPixel: Double = 4.0
    @State private var jumpXText = ""
    @State private var jumpZText = ""

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.06, blue: 0.08),
                    Color(red: 0.09, green: 0.11, blue: 0.15),
                    Color(red: 0.06, green: 0.08, blue: 0.11)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    // Header
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "cube.transparent.fill")
                                .foregroundStyle(.cyan)
                            Text("WORLD SEED VIEWER")
                                .font(.caption.weight(.bold))
                                .tracking(2)
                                .foregroundStyle(.cyan)
                        }

                        Text("Java Edition NBT & Seed Map")
                            .font(.title2.bold())
                            .foregroundStyle(.white)

                        Text(statusText)
                            .font(.footnote)
                            .foregroundStyle(isSuccess ? .green.opacity(0.92) : .white.opacity(0.65))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)

                    // Main Seed Card
                    VStack(spacing: 14) {
                        HStack {
                            Text("EXTRACTED SEED")
                                .font(.caption2.weight(.semibold))
                                .tracking(1.2)
                                .foregroundStyle(.white.opacity(0.55))

                            Spacer()

                            Text(isSuccess ? "VERIFIED" : "STANDBY")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background((isSuccess ? Color.green : Color.white).opacity(0.14))
                                .foregroundStyle(isSuccess ? .green : .white.opacity(0.6))
                                .clipShape(Capsule())
                        }

                        Text(seedText)
                            .font(.system(size: 21, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Color.black.opacity(0.48))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke((isSuccess ? Color.cyan : Color.white).opacity(0.2), lineWidth: 1)
                            )

                        // Metadata Grid
                        HStack(spacing: 10) {
                            metaPill(icon: "doc.fill", title: fileName)
                            metaPill(icon: "internaldrive", title: fileSizeText)
                        }

                        HStack(spacing: 10) {
                            metaPill(icon: "point.topleft.down.curvedto.point.bottomright.up", title: sourceTag)
                            metaPill(icon: "folder.fill.badge.plus", title: savedName)
                        }

                        if let summary = currentSummary {
                            HStack(spacing: 10) {
                                metaPill(icon: "globe.asia.australia.fill", title: summary.worldName)
                                metaPill(icon: "tag.fill", title: "\(summary.gameVersion) • \(summary.gameMode)")
                            }

                            metaPill(
                                icon: "mappin.and.ellipse",
                                title: "Spawn: X \(summary.spawnX), Y \(summary.spawnY), Z \(summary.spawnZ)"
                            )

                            // Copy & Share Actions
                            HStack(spacing: 10) {
                                Button {
                                    copySeed("\(summary.seed)", rowID: nil)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: copiedMain ? "checkmark.circle.fill" : "doc.on.doc")
                                        Text(copiedMain ? "Tersalin!" : "Salin Seed")
                                            .fontWeight(.semibold)
                                    }
                                    .font(.subheadline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(copiedMain ? Color.green.opacity(0.24) : Color.white.opacity(0.1))
                                    .foregroundStyle(copiedMain ? .green : .white)
                                    .clipShape(RoundedRectangle(cornerRadius: 11))
                                }

                                ShareLink(item: "\(summary.seed)") {
                                    HStack(spacing: 6) {
                                        Image(systemName: "square.and.arrow.up")
                                        Text("Share")
                                            .fontWeight(.semibold)
                                    }
                                    .font(.subheadline)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 11)
                                    .background(Color.cyan.opacity(0.16))
                                    .foregroundStyle(.cyan)
                                    .clipShape(RoundedRectangle(cornerRadius: 11))
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(Color.white.opacity(0.1), lineWidth: 1)
                    )

                    // Primary Action Button
                    Button {
                        showPicker = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.plus")
                            Text("Pilih level.dat")
                                .fontWeight(.bold)
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            LinearGradient(
                                colors: [.cyan, .blue],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .shadow(color: .cyan.opacity(0.2), radius: 10, y: 4)
                    }

                    // Seed Map Section
                    if let summary = currentSummary {
                        seedMapSection(summary: summary)
                    }

                    // Persistent Session History
                    if !history.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("RIWAYAT TERSIMPAN (\(history.count))")
                                    .font(.caption.weight(.bold))
                                    .tracking(1.2)
                                    .foregroundStyle(.white.opacity(0.55))

                                Spacer()

                                Button(role: .destructive) {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        history.removeAll()
                                        Self.persistHistory([])
                                    }
                                    statusText = "Riwayat dibersihkan"
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "trash")
                                        Text("Hapus")
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.red.opacity(0.85))
                                }
                            }

                            ForEach(history) { item in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("\(item.seed)")
                                            .font(.system(.subheadline, design: .monospaced).bold())
                                            .foregroundStyle(.white)
                                            .textSelection(.enabled)

                                        Text("\(item.worldName) • \(item.fileName) • \(item.fileSizeKB)")
                                            .font(.caption2)
                                            .foregroundStyle(.white.opacity(0.55))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer()

                                    Button {
                                        loadFromRecord(item)
                                    } label: {
                                        Image(systemName: "map")
                                            .font(.body)
                                            .foregroundStyle(.cyan)
                                            .padding(6)
                                            .background(Color.white.opacity(0.06))
                                            .clipShape(Circle())
                                    }

                                    Button {
                                        copySeed("\(item.seed)", rowID: item.id)
                                    } label: {
                                        Image(systemName: copiedRowID == item.id ? "checkmark.circle.fill" : "doc.on.doc")
                                            .font(.body)
                                            .foregroundStyle(copiedRowID == item.id ? .green : .cyan)
                                            .padding(6)
                                            .background(Color.white.opacity(0.06))
                                            .clipShape(Circle())
                                    }
                                }
                                .padding(12)
                                .background(Color.white.opacity(0.04))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(Color.white.opacity(0.07), lineWidth: 1)
                        )
                    }
                }
                .padding()
            }
        }
        .preferredColorScheme(.dark)
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { result in
            handlePick(result)
        }
    }

    private func seedMapURL(for summary: WorldSummary) -> URL {
        let encodedSeed = "\(summary.seed)".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "\(summary.seed)"
        return URL(string: "https://seeds.gg/seeds/\(encodedSeed)")!
    }

    private func seedMapSection(summary: WorldSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SEED MAP")
                        .font(.caption.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(.cyan)
                    Text(
                        mapMode == .webAccurate
                        ? "Tampilan map akurat langsung dari seeds.gg di dalam app"
                        : "Simulasi noise lokal • Center: X \(Int(mapCenterX)), Z \(Int(mapCenterZ))"
                    )
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                }

                Spacer()

                if mapMode == .webAccurate {
                    Link(destination: seedMapURL(for: summary)) {
                        Image(systemName: "safari")
                            .font(.caption.bold())
                            .foregroundStyle(.cyan)
                            .padding(7)
                            .background(Color.white.opacity(0.1))
                            .clipShape(Circle())
                    }
                }
            }

            Picker("Mode Map", selection: $mapMode) {
                ForEach(MapMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if mapMode == .webAccurate {
                VStack(spacing: 8) {
                    SeedWebMapView(url: seedMapURL(for: summary))
                        .frame(height: 360)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.white.opacity(0.14), lineWidth: 1)
                        )

                    Text("Tips: Kalau versi di web belum pas, ubah di menu OPTIONS di dalam map (misal 1.21.11 / 1.21.1).")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.55))
                }
            } else {
                localNoiseMapView(summary: summary)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.09), lineWidth: 1)
        )
    }

    private func localNoiseMapView(summary: WorldSummary) -> some View {
        let centerKind = sampleRegion(seed: summary.seed, x: mapCenterX, z: mapCenterZ)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Spacer()

                Button {
                    blockPerPixel = min(14.0, blockPerPixel * 1.35)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(Color.white.opacity(0.1))
                        .clipShape(Circle())
                }

                Button {
                    blockPerPixel = max(1.2, blockPerPixel / 1.35)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(Color.white.opacity(0.1))
                        .clipShape(Circle())
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        dragStartX = nil
                        dragStartZ = nil
                        mapCenterX = Double(summary.spawnX)
                        mapCenterZ = Double(summary.spawnZ)
                        blockPerPixel = 4.0
                    }
                } label: {
                    Image(systemName: "scope")
                        .font(.caption.bold())
                        .foregroundStyle(.cyan)
                        .padding(7)
                        .background(Color.white.opacity(0.1))
                        .clipShape(Circle())
                }
            }

            GeometryReader { geo in
                let width = geo.size.width
                let height = geo.size.height

                ZStack {
                    Canvas { context, size in
                        let step: CGFloat = 6
                        let cols = Int(ceil(size.width / step))
                        let rows = Int(ceil(size.height / step))

                        for r in 0..<rows {
                            for c in 0..<cols {
                                let px = (CGFloat(c) + 0.5) * step
                                let pz = (CGFloat(r) + 0.5) * step
                                let worldX = mapCenterX + Double(px - size.width * 0.5) * blockPerPixel
                                let worldZ = mapCenterZ + Double(pz - size.height * 0.5) * blockPerPixel
                                let kind = sampleRegion(seed: summary.seed, x: worldX, z: worldZ)

                                let rect = CGRect(
                                    x: CGFloat(c) * step,
                                    y: CGFloat(r) * step,
                                    width: step + 0.4,
                                    height: step + 0.4
                                )
                                context.fill(Path(rect), with: .color(kind.color))
                            }
                        }

                        let spawnScreenX = size.width * 0.5 + CGFloat((Double(summary.spawnX) - mapCenterX) / blockPerPixel)
                        let spawnScreenY = size.height * 0.5 + CGFloat((Double(summary.spawnZ) - mapCenterZ) / blockPerPixel)
                        if spawnScreenX >= -20 && spawnScreenX <= size.width + 20 &&
                           spawnScreenY >= -20 && spawnScreenY <= size.height + 20 {
                            let ring = Path(ellipseIn: CGRect(x: spawnScreenX - 8, y: spawnScreenY - 8, width: 16, height: 16))
                            context.stroke(ring, with: .color(.white), lineWidth: 2)
                            let dot = Path(ellipseIn: CGRect(x: spawnScreenX - 3, y: spawnScreenY - 3, width: 6, height: 6))
                            context.fill(dot, with: .color(.red))
                        }

                        let cx = size.width * 0.5
                        let cy = size.height * 0.5
                        var cross = Path()
                        cross.move(to: CGPoint(x: cx - 10, y: cy))
                        cross.addLine(to: CGPoint(x: cx + 10, y: cy))
                        cross.move(to: CGPoint(x: cx, y: cy - 10))
                        cross.addLine(to: CGPoint(x: cx, y: cy + 10))
                        context.stroke(cross, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
                    }

                    VStack {
                        HStack {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(centerKind.color)
                                    .frame(width: 10, height: 10)
                                    .overlay(Circle().stroke(.white.opacity(0.6), lineWidth: 1))
                                Text(centerKind.label)
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.65))
                            .clipShape(Capsule())

                            Spacer()

                            Text("1px = \(String(format: "%.1f", blockPerPixel))m")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(0.65))
                                .clipShape(Capsule())
                        }
                        Spacer()
                    }
                    .padding(8)
                }
                .frame(width: width, height: height)
                .contentShape(Rectangle())
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            let baseX = dragStartX ?? mapCenterX
                            let baseZ = dragStartZ ?? mapCenterZ
                            if dragStartX == nil { dragStartX = baseX }
                            if dragStartZ == nil { dragStartZ = baseZ }
                            mapCenterX = baseX - Double(value.translation.width) * blockPerPixel
                            mapCenterZ = baseZ - Double(value.translation.height) * blockPerPixel
                        }
                        .onEnded { value in
                            let baseX = dragStartX ?? mapCenterX
                            let baseZ = dragStartZ ?? mapCenterZ
                            mapCenterX = baseX - Double(value.translation.width) * blockPerPixel
                            mapCenterZ = baseZ - Double(value.translation.height) * blockPerPixel
                            dragStartX = nil
                            dragStartZ = nil
                        }
                )
            }
            .frame(height: 220)

            HStack(spacing: 8) {
                TextField("X", text: $jumpXText)
                    .keyboardType(.numbersAndPunctuation)
                    .font(.caption.monospaced())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                TextField("Z", text: $jumpZText)
                    .keyboardType(.numbersAndPunctuation)
                    .font(.caption.monospaced())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                Button("Go") {
                    dragStartX = nil
                    dragStartZ = nil
                    if let x = Double(jumpXText.trimmingCharacters(in: .whitespaces)) {
                        mapCenterX = x
                    }
                    if let z = Double(jumpZText.trimmingCharacters(in: .whitespaces)) {
                        mapCenterZ = z
                    }
                }
                .font(.caption.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.cyan.opacity(0.22))
                .foregroundStyle(.cyan)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 6)], spacing: 6) {
                ForEach(MapRegionKind.allCases, id: \.label) { kind in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(kind.color)
                            .frame(width: 8, height: 8)
                        Text(kind.label)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func sampleRegion(seed: Int64, x: Double, z: Double) -> MapRegionKind {
        let s = Double(UInt64(bitPattern: seed) & 0xFFFF_FFFF)
        let nx = x * 0.0022
        let nz = z * 0.0022

        let continent = fbm2D(x: nx + s * 0.13, z: nz - s * 0.07, octaves: 4)
        let temp = fbm2D(x: nx * 0.7 - s * 0.19, z: nz * 0.7 + s * 0.23, octaves: 3)
        let humidity = fbm2D(x: nx * 1.1 + s * 0.31, z: nz * 1.1 + s * 0.11, octaves: 3)
        let ridge = abs(fbm2D(x: nx * 2.4 + s * 0.05, z: nz * 2.4 - s * 0.17, octaves: 3))

        if continent < -0.34 { return .deepOcean }
        if continent < -0.10 { return .ocean }
        if ridge > 0.44 && continent > 0.08 { return .mountains }
        if temp < -0.32 { return .snow }
        if temp > 0.34 && humidity < 0.05 { return .desert }
        if temp < 0.05 && humidity > 0.12 { return .taiga }
        if humidity > 0.15 { return .forest }
        return .plains
    }

    private func fbm2D(x: Double, z: Double, octaves: Int) -> Double {
        var value = 0.0
        var amp = 0.5
        var freq = 1.0
        var norm = 0.0

        for _ in 0..<octaves {
            value += amp * valueNoise2D(x: x * freq, z: z * freq)
            norm += amp
            amp *= 0.5
            freq *= 2.02
        }
        return norm > 0 ? (value / norm) : 0
    }

    private func valueNoise2D(x: Double, z: Double) -> Double {
        let xi = Int(floor(x))
        let zi = Int(floor(z))
        let xf = x - Double(xi)
        let zf = z - Double(zi)

        let u = xf * xf * (3.0 - 2.0 * xf)
        let v = zf * zf * (3.0 - 2.0 * zf)

        let n00 = hash2D(ix: xi, iz: zi)
        let n10 = hash2D(ix: xi + 1, iz: zi)
        let n01 = hash2D(ix: xi, iz: zi + 1)
        let n11 = hash2D(ix: xi + 1, iz: zi + 1)

        let nx0 = lerp(a: n00, b: n10, t: u)
        let nx1 = lerp(a: n01, b: n11, t: u)
        return lerp(a: nx0, b: nx1, t: v)
    }

    private func hash2D(ix: Int, iz: Int) -> Double {
        var h = UInt64(bitPattern: Int64(ix)) &* 0x9E3779B97F4A7C15
        h ^= (UInt64(bitPattern: Int64(iz)) &* 0xBF58476D1CE4E5B9) &+ 0x9E3779B97F4A7C15 &+ (h << 6) &+ (h >> 2)
        h ^= h >> 30
        h &*= 0xBF58476D1CE4E5B9
        h ^= h >> 27
        h &*= 0x94D049BB133111EB
        h ^= h >> 31
        let unit = Double(h >> 11) / Double(1 << 53)
        return unit * 2.0 - 1.0
    }

    private func lerp(a: Double, b: Double, t: Double) -> Double {
        a + (b - a) * t
    }

    private func metaPill(icon: String, title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(.cyan.opacity(0.85))
            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.75))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private func copySeed(_ value: String, rowID: UUID?) {
        UIPasteboard.general.string = value
        statusText = "Seed \(value) disalin ke clipboard"

        if let rowID {
            withAnimation(.easeInOut(duration: 0.2)) {
                copiedRowID = rowID
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                if copiedRowID == rowID {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        copiedRowID = nil
                    }
                }
            }
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                copiedMain = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    copiedMain = false
                }
            }
        }
    }

    private func loadFromRecord(_ item: SeedRecord) {
        let summary = WorldSummary(
            seed: item.seed,
            path: item.sourcePath,
            worldName: item.worldName,
            gameVersion: item.gameVersion,
            gameMode: "Saved",
            spawnX: item.spawnX,
            spawnY: item.spawnY,
            spawnZ: item.spawnZ
        )
        applySummary(
            summary,
            chosenName: item.fileName,
            savedFileName: item.savedFileName,
            sizeText: item.fileSizeKB
        )
        statusText = "Memuat seed dari riwayat"
    }

    private func applySummary(_ summary: WorldSummary, chosenName: String, savedFileName: String, sizeText: String) {
        currentSummary = summary
        seedText = "\(summary.seed)"
        fileName = chosenName
        savedName = savedFileName
        fileSizeText = sizeText
        sourceTag = summary.path
        isSuccess = true
        copiedMain = false
        dragStartX = nil
        dragStartZ = nil
        mapCenterX = Double(summary.spawnX)
        mapCenterZ = Double(summary.spawnZ)
        blockPerPixel = 4.0
        jumpXText = "\(summary.spawnX)"
        jumpZText = "\(summary.spawnZ)"
    }

    private func resetToStandby() {
        currentSummary = nil
        seedText = "— — — — — —"
        fileName = "level.dat"
        savedName = "—"
        fileSizeText = "0 KB"
        sourceTag = "NBT / GZIP"
        statusText = "Pilih file level.dat Minecraft Java"
        isSuccess = false
        copiedMain = false
    }

    private func handlePick(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else {
            return
        }

        let gotAccess = url.startAccessingSecurityScopedResource()
        defer {
            if gotAccess { url.stopAccessingSecurityScopedResource() }
        }

        let chosenName = url.lastPathComponent
        guard chosenName.lowercased() == "level.dat" else {
            resetToStandby()
            return
        }

        guard let data = try? Data(contentsOf: url),
              let raw = gunzip(data: data), raw.count >= 3,
              let root = parseRootNBT(raw),
              let summary = inspectWorld(in: root),
              let savedURL = try? saveUniqueToAppDocuments(data: data, originalName: chosenName) else {
            resetToStandby()
            return
        }

        let sizeStr = formatKB(bytes: data.count)
        applySummary(
            summary,
            chosenName: chosenName,
            savedFileName: savedURL.lastPathComponent,
            sizeText: sizeStr
        )
        statusText = "Berhasil ekstrak seed & tersimpan di Documents"

        let record = SeedRecord(
            fileName: chosenName,
            savedFileName: savedURL.lastPathComponent,
            fileSizeKB: sizeStr,
            seed: summary.seed,
            sourcePath: summary.path,
            worldName: summary.worldName,
            gameVersion: summary.gameVersion,
            spawnX: summary.spawnX,
            spawnY: summary.spawnY,
            spawnZ: summary.spawnZ
        )
        appendHistoryDeduplicated(record)
    }

    private func appendHistoryDeduplicated(_ newItem: SeedRecord) {
        history.removeAll { $0.seed == newItem.seed && $0.fileName == newItem.fileName }
        history.insert(newItem, at: 0)
        if history.count > 25 {
            history = Array(history.prefix(25))
        }
        Self.persistHistory(history)
    }

    private static func loadHistory() -> [SeedRecord] {
        guard let data = UserDefaults.standard.data(forKey: historyStorageKey),
              let decoded = try? JSONDecoder().decode([SeedRecord].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func persistHistory(_ records: [SeedRecord]) {
        if let encoded = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(encoded, forKey: historyStorageKey)
        }
    }

    private func formatKB(bytes: Int) -> String {
        let kb = Double(bytes) / 1024.0
        return String(format: "%.1f KB", kb)
    }

    private func saveUniqueToAppDocuments(data: Data, originalName: String) throws -> URL {
        let fm = FileManager.default
        let docs = try fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: Date())

        let nsName = originalName as NSString
        let base = nsName.deletingPathExtension.isEmpty ? "level" : nsName.deletingPathExtension
        let ext = nsName.pathExtension.isEmpty ? "dat" : nsName.pathExtension

        let target = docs.appendingPathComponent("\(base)_\(stamp).\(ext)")
        try data.write(to: target, options: .atomic)
        return target
    }

    private func gunzip(data: Data) -> [UInt8]? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        guard bytes[0] == 0x1F && bytes[1] == 0x8B else { return nil }

        var stream = z_stream()
        let initCode = inflateInit2_(&stream, 16 + MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initCode == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        var output = [UInt8]()
        var buffer = [UInt8](repeating: 0, count: 32768)

        let status: Int32 = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return Z_DATA_ERROR }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: base)
            stream.avail_in = uInt(data.count)

            var ret: Int32 = Z_OK
            repeat {
                buffer.withUnsafeMutableBytes { outBuf in
                    if let outBase = outBuf.bindMemory(to: UInt8.self).baseAddress {
                        stream.next_out = outBase
                        stream.avail_out = uInt(outBuf.count)
                        ret = inflate(&stream, Z_NO_FLUSH)
                        let produced = outBuf.count - Int(stream.avail_out)
                        if produced > 0 {
                            output.append(contentsOf: outBuf.prefix(produced))
                        }
                    } else {
                        ret = Z_MEM_ERROR
                    }
                }
            } while ret == Z_OK
            return ret
        }

        return status == Z_STREAM_END ? output : nil
    }

    private func parseRootNBT(_ d: [UInt8]) -> NBTNode? {
        guard d.count >= 3 else { return nil }
        var pos = 0
        let rootType = d[pos]; pos += 1
        guard pos + 2 <= d.count else { return nil }
        let rootNameLen = Int(readU16(d, at: pos)); pos += 2 + rootNameLen
        guard pos <= d.count else { return nil }
        return parsePayload(d, pos: &pos, type: rootType)
    }

    private func parsePayload(_ d: [UInt8], pos: inout Int, type: UInt8) -> NBTNode? {
        guard pos <= d.count else { return nil }
        switch type {
        case 1:
            guard pos + 1 <= d.count else { return nil }
            let val = Int8(bitPattern: d[pos])
            pos += 1
            return .byteVal(val)
        case 2:
            guard pos + 2 <= d.count else { return nil }
            pos += 2
            return .other
        case 3:
            guard pos + 4 <= d.count else { return nil }
            let val = readI32(d, at: pos)
            pos += 4
            return .intVal(val)
        case 5:
            guard pos + 4 <= d.count else { return nil }
            pos += 4
            return .other
        case 4:
            guard pos + 8 <= d.count else { return nil }
            let val = readI64(d, at: pos)
            pos += 8
            return .longVal(val)
        case 6:
            guard pos + 8 <= d.count else { return nil }
            pos += 8
            return .other
        case 7:
            guard pos + 4 <= d.count else { return nil }
            let n = Int(readU32(d, at: pos)); pos += 4
            guard n >= 0, pos + n <= d.count else { return nil }
            pos += n
            return .other
        case 8:
            guard pos + 2 <= d.count else { return nil }
            let n = Int(readU16(d, at: pos)); pos += 2
            guard pos + n <= d.count else { return nil }
            let str = String(bytes: d[pos..<(pos + n)], encoding: .utf8) ?? ""
            pos += n
            return .stringVal(str)
        case 9:
            guard pos + 5 <= d.count else { return nil }
            let elemType = d[pos]; pos += 1
            let count = Int(readU32(d, at: pos)); pos += 4
            guard count >= 0 else { return nil }
            var items: [NBTNode] = []
            items.reserveCapacity(min(count, 256))
            for _ in 0..<count {
                guard let item = parsePayload(d, pos: &pos, type: elemType) else { return nil }
                items.append(item)
            }
            return .list(elementType: elemType, items: items)
        case 10:
            var pairs: [(type: UInt8, name: String, node: NBTNode)] = []
            while pos < d.count {
                let childType = d[pos]; pos += 1
                if childType == 0 {
                    return .compound(pairs)
                }
                guard pos + 2 <= d.count else { return nil }
                let nameLen = Int(readU16(d, at: pos)); pos += 2
                guard pos + nameLen <= d.count else { return nil }
                let name = String(bytes: d[pos..<(pos + nameLen)], encoding: .utf8) ?? ""
                pos += nameLen

                guard let childNode = parsePayload(d, pos: &pos, type: childType) else { return nil }
                pairs.append((type: childType, name: name, node: childNode))
            }
            return nil
        case 11:
            guard pos + 4 <= d.count else { return nil }
            let count = Int(readU32(d, at: pos)); pos += 4
            guard count >= 0 else { return nil }
            let totalBytes = count.multipliedReportingOverflow(by: 4)
            guard !totalBytes.overflow, pos + totalBytes.partialValue <= d.count else { return nil }
            pos += totalBytes.partialValue
            return .other
        case 12:
            guard pos + 4 <= d.count else { return nil }
            let count = Int(readU32(d, at: pos)); pos += 4
            guard count >= 0 else { return nil }
            let totalBytes = count.multipliedReportingOverflow(by: 8)
            guard !totalBytes.overflow, pos + totalBytes.partialValue <= d.count else { return nil }
            pos += totalBytes.partialValue
            return .other
        default:
            return nil
        }
    }

    private func inspectWorld(in root: NBTNode) -> WorldSummary? {
        var foundSeed: (seed: Int64, path: String)?
        if let rootPairs = root.asCompoundPairs,
           let dataNode = rootPairs.first(where: { $0.name == "Data" })?.node,
           let dataPairs = dataNode.asCompoundPairs,
           let wgsNode = dataPairs.first(where: { $0.name == "WorldGenSettings" })?.node,
           let wgsPairs = wgsNode.asCompoundPairs,
           let seedVal = wgsPairs.first(where: { $0.type == 4 && $0.name == "seed" })?.node.asLong {
            foundSeed = (seedVal, "Data.WorldGenSettings.seed")
        } else {
            foundSeed = searchAnySeed(in: root, currentPath: "root")
        }

        guard let seedInfo = foundSeed else { return nil }

        let dataPairs = root.asCompoundPairs?
            .first(where: { $0.name == "Data" })?.node.asCompoundPairs ?? []

        let worldNameRaw = dataPairs.first(where: { $0.name == "LevelName" })?.node.asString ?? ""
        let worldName = worldNameRaw.isEmpty ? "Unnamed World" : worldNameRaw

        let versionPairs = dataPairs.first(where: { $0.name == "Version" })?.node.asCompoundPairs ?? []
        let gameVersionRaw = versionPairs.first(where: { $0.name == "Name" })?.node.asString ?? ""
        let gameVersion = gameVersionRaw.isEmpty ? "1.21.11" : gameVersionRaw

        let modeCode = dataPairs.first(where: { $0.name == "GameType" })?.node.asInt ?? 0
        let gameMode: String = {
            switch modeCode {
            case 0: return "Survival"
            case 1: return "Creative"
            case 2: return "Adventure"
            case 3: return "Spectator"
            default: return "Mode \(modeCode)"
            }
        }()

        let spawnX = Int(dataPairs.first(where: { $0.name == "SpawnX" })?.node.asInt ?? 0)
        let spawnY = Int(dataPairs.first(where: { $0.name == "SpawnY" })?.node.asInt ?? 64)
        let spawnZ = Int(dataPairs.first(where: { $0.name == "SpawnZ" })?.node.asInt ?? 0)

        return WorldSummary(
            seed: seedInfo.seed,
            path: seedInfo.path,
            worldName: worldName,
            gameVersion: gameVersion,
            gameMode: gameMode,
            spawnX: spawnX,
            spawnY: spawnY,
            spawnZ: spawnZ
        )
    }

    private func searchAnySeed(in node: NBTNode, currentPath: String) -> (seed: Int64, path: String)? {
        switch node {
        case .compound(let pairs):
            for pair in pairs {
                let nextPath = "\(currentPath).\(pair.name)"
                if pair.type == 4 && pair.name == "seed", let v = pair.node.asLong {
                    return (v, nextPath)
                }
                if let found = searchAnySeed(in: pair.node, currentPath: nextPath) {
                    return found
                }
            }
        case .list(_, let items):
            for (idx, item) in items.enumerated() {
                if let found = searchAnySeed(in: item, currentPath: "\(currentPath)[\(idx)]") {
                    return found
                }
            }
        default:
            break
        }
        return nil
    }

    private func readU16(_ d: [UInt8], at i: Int) -> UInt16 {
        (UInt16(d[i]) << 8) | UInt16(d[i + 1])
    }

    private func readU32(_ d: [UInt8], at i: Int) -> UInt32 {
        (UInt32(d[i]) << 24) | (UInt32(d[i + 1]) << 16) | (UInt32(d[i + 2]) << 8) | UInt32(d[i + 3])
    }

    private func readI32(_ d: [UInt8], at i: Int) -> Int32 {
        Int32(bitPattern: readU32(d, at: i))
    }

    private func readI64(_ d: [UInt8], at i: Int) -> Int64 {
        let u = (UInt64(d[i]) << 56) |
                (UInt64(d[i + 1]) << 48) |
                (UInt64(d[i + 2]) << 40) |
                (UInt64(d[i + 3]) << 32) |
                (UInt64(d[i + 4]) << 24) |
                (UInt64(d[i + 5]) << 16) |
                (UInt64(d[i + 6]) << 8)  |
                 UInt64(d[i + 7])
        return Int64(bitPattern: u)
    }
}
