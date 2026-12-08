import SwiftUI
import MemoriKit

/// One supporter: a star in the Memori galaxy. `id` is the join order (0 = first). It fixes the star's place,
/// so every phone draws the same galaxy.
struct Supporter: Identifiable, Hashable {
    let id: Int
    let name: String
    var isMe = false
    /// CloudKit record name ("local" for a star only saved on this phone); nil for mock stars.
    var recordName: String?
}

/// Deterministic galaxy layout: stars fill three spiral arms outward in join order, so the galaxy grows as people join.
nonisolated enum GalaxyLayout {
    static let arms = 3

    /// Stable pseudo-random 0..<1 for (index, salt): identical on every device and every frame.
    static func rand(_ i: Int, _ salt: UInt64) -> Double {
        var x = UInt64(truncatingIfNeeded: i) &* 0x9E37_79B9_7F4A_7C15 &+ salt &* 0xBF58_476D_1CE4_E5B9
        x ^= x >> 30; x = x &* 0xBF58_476D_1CE4_E5B9
        x ^= x >> 27; x = x &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        return Double(x >> 11) / Double(UInt64(1) << 53)
    }

    /// World position of the star that joined `i`-th.
    static func position(_ i: Int) -> CGPoint {
        spiral(t: sqrt(Double(i) + 1), arm: i % arms, jitterA: rand(i, 1) - 0.5, jitterR: rand(i, 2) - 0.5)
    }

    /// Logarithmic spiral (angle grows with ln r), which reads as a galaxy even with few stars.
    static func spiral(t: Double, arm: Int, jitterA: Double, jitterR: Double) -> CGPoint {
        let r = 60 + t * 34 + jitterR * 18
        let angle = 2.6 * Foundation.log(r / 45) + Double(arm) * 2 * .pi / Double(arms) + jitterA * 0.35
        return CGPoint(x: cos(angle) * r, y: sin(angle) * r)
    }

    /// Radius that holds `count` stars plus a margin of dust.
    static func radius(count: Int) -> Double { 70 + sqrt(Double(count) + 1) * 34 + 60 }
}

/// Supporters page: a twinkling galaxy where every supporter is a named star.
/// Pinch to zoom, drag to look around, tap a star for its name; the gold button flies to your own star.
struct GalaxyView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var supporters: [Supporter]
    @State private var camera = Camera(zoom: 1, center: .zero)
    @State private var flight: Flight?
    @State private var arrival: Arrival?
    @State private var selected: Int?
    @Environment(SupporterStore.self) private var supporter
    @State private var askingName = false
    @State private var draftName = ""
    @State private var nameError: String?
    @State private var showPack = false
    @State private var reporting: Supporter?
    @FocusState private var nameFocused: Bool
    @State private var viewSize = CGSize(width: 390, height: 844)
    /// Star the camera rides along with as the galaxy turns (set after flying to it).
    @State private var followID: Int?
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var pan: CGSize = .zero

    /// Nil loads the real galaxy (CloudKit or the local fallback); `-debugGalaxyMock YES` shows the mock names.
    private let preset: [Supporter]?

    init(supporters: [Supporter]? = nil) {
        preset = supporters
        _supporters = State(initialValue: supporters ?? [])
    }

    struct Camera: Equatable {
        var zoom: CGFloat
        /// World point shown at the middle of the screen.
        var center: CGPoint
    }

    private struct Flight {
        let from, to: Camera
        let start: Date
        let duration: Double
    }

    private struct Arrival {
        let id: Int
        let start: Date
        static let duration = 1.6
    }

    private var me: Supporter? { supporters.first(where: \.isMe) }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { timeline in
                let cam = liveCamera(at: timeline.date)
                Canvas { ctx, size in
                    draw(in: &ctx, size: size, camera: cam, now: timeline.date)
                }
            }
            .contentShape(Rectangle())
            .gesture(SimultaneousGesture(pinchGesture, panGesture))
            .onTapGesture(coordinateSpace: .local) { point in tap(at: point) }
            .simultaneousGesture(reportGesture)
            .onAppear { viewSize = geo.size }
            .onChange(of: geo.size) { viewSize = geo.size }
        }
        .ignoresSafeArea()
        .background(Color(hex: 0x04050D).ignoresSafeArea())
        .overlay(alignment: .top) { header }
        .overlay(alignment: .bottom) { controls }
        .preferredColorScheme(.dark)
        .overlay { if askingName { nameCard } }
        .overlay { if let reporting { reportCard(reporting) } }
        .sheet(isPresented: $showPack) { SupporterPackSheet() }
        .task { await loadSupporters() }
    }

    private func loadSupporters() async {
        if let preset { supporters = preset; return }
        if UserDefaults.standard.bool(forKey: "debugGalaxyMock") { supporters = Supporter.mock; return }
        let list = await GalaxyService.shared.load()
        // A star added while the list was loading stays.
        if !supporters.contains(where: \.isMe) || list.contains(where: \.isMe) { supporters = list }
    }

    // MARK: - Name entry and report

    private var nameCard: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { askingName = false }
            VStack(spacing: 14) {
                Text("Name your star").font(.headline)
                TextField("Name", text: $draftName)
                    .focused($nameFocused)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .onSubmit { submitName() }
                    .padding(12)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("galaxy.nameField")
                    .onChange(of: draftName) { nameError = nil }
                if let nameError {
                    Text(nameError).font(.footnote).foregroundStyle(.red)
                        .accessibilityIdentifier("galaxy.nameError")
                }
                HStack(spacing: 12) {
                    Button("Cancel") { askingName = false }
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(.white.opacity(0.12), in: Capsule())
                        .accessibilityIdentifier("galaxy.nameCancel")
                    Button("Add") { submitName() }
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Self.gold.opacity(0.28), in: Capsule())
                        .foregroundStyle(Self.gold)
                        .accessibilityIdentifier("galaxy.nameAdd")
                }
            }
            .foregroundStyle(.white)
            .padding(20)
            .background(Color(hex: 0x12142A), in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 32)
        }
        .onAppear { nameFocused = true }
    }

    private func reportCard(_ star: Supporter) -> some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { reporting = nil }
            VStack(spacing: 14) {
                Text(star.name).font(.headline).lineLimit(1)
                Button("Report") { report(star) }
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(.red.opacity(0.25), in: Capsule())
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("galaxy.report")
                Button("Cancel") { reporting = nil }
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(.white.opacity(0.12), in: Capsule())
            }
            .foregroundStyle(.white)
            .padding(20)
            .background(Color(hex: 0x12142A), in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 48)
        }
    }

    private func submitName() {
        switch StarName.validate(draftName) {
        case .rejected:
            nameError = "Please pick another name"
            Haptics.threshold()
        case .ok(let name):
            askingName = false
            join(named: name)
        }
    }

    private func report(_ star: Supporter) {
        reporting = nil
        withAnimation { supporters.removeAll { $0.id == star.id } }
        if selected == star.id { selected = nil }
        Task { await GalaxyService.shared.report(star) }
    }

    // MARK: - Chrome

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Supporters")
                    .font(.system(.title2, design: .rounded).weight(.bold))
                Text("\(supporters.count) stars")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .contentTransition(.numericText(value: Double(supporters.count)))
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityIdentifier("galaxy.close")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 28)
        // Keeps star names from running under the title when zoomed in.
        .background(LinearGradient(colors: [Color(hex: 0x04050D), Color(hex: 0x04050D).opacity(0)],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { fly(to: Camera(zoom: 1, center: .zero)) } label: {
                Image(systemName: "scope").font(.headline)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
                    .foregroundStyle(.white)
            }
            .accessibilityIdentifier("galaxy.overview")
            if let me {
                Button { locate(me) } label: {
                    Label(me.name, systemImage: "location.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).frame(height: 44)
                        .background(Self.gold.opacity(0.22), in: Capsule())
                        .foregroundStyle(Self.gold)
                }
                .accessibilityIdentifier("galaxy.locate")
            } else {
                Button {
                    if supporter.isSupporter { draftName = ""; nameError = nil; askingName = true } else { showPack = true }
                } label: {
                    Label("Add my star", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).frame(height: 44)
                        .background(.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                }
                .accessibilityIdentifier("galaxy.join")
            }
        }
        .padding(.bottom, 8)
    }

    // MARK: - Camera

    private static let gold = Color(hex: 0xF5C76B)

    /// Points per world unit at zoom 1: the whole galaxy fits the screen.
    private var baseScale: CGFloat {
        min(viewSize.width, viewSize.height) / 2.15 / GalaxyLayout.radius(count: max(supporters.count, 60))
    }

    /// Camera for this frame: a running flight, else the resting camera with the live pinch and pan applied.
    private func liveCamera(at date: Date) -> Camera {
        if let flight {
            let p = min(1, max(0, date.timeIntervalSince(flight.start) / flight.duration))
            let e = p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2 // ease in-out cubic
            // Zoom interpolates in log space so zooming in and out feel equally fast.
            let z0 = Foundation.log(Double(flight.from.zoom)), z1 = Foundation.log(Double(flight.to.zoom))
            let z = CGFloat(Foundation.exp(z0 + (z1 - z0) * e))
            let c = CGPoint(x: flight.from.center.x + (flight.to.center.x - flight.from.center.x) * e,
                            y: flight.from.center.y + (flight.to.center.y - flight.from.center.y) * e)
            return Camera(zoom: z, center: c)
        }
        let zoom = clampZoom(camera.zoom * pinch)
        let k = zoom * baseScale
        let base = restingCenter(at: date)
        return Camera(zoom: zoom, center: CGPoint(x: base.x - pan.width / k, y: base.y - pan.height / k))
    }

    /// Where the camera rests: riding along with the followed star as the galaxy turns, else where it was left.
    private func restingCenter(at date: Date) -> CGPoint {
        if let followID { return Self.rotated(GalaxyLayout.position(followID), at: date) }
        return camera.center
    }

    // MARK: - Spin

    /// Radians per second: one full turn takes about five minutes.
    private static let spin = 0.021

    private static func angle(at date: Date) -> Double {
        (date.timeIntervalSinceReferenceDate * spin).truncatingRemainder(dividingBy: 2 * .pi)
    }

    /// A galaxy point as it sits at `date`, turned around the centre.
    private static func rotated(_ p: CGPoint, at date: Date) -> CGPoint {
        rotated(p, cos: Foundation.cos(angle(at: date)), sin: Foundation.sin(angle(at: date)))
    }

    private static func rotated(_ p: CGPoint, cos c: Double, sin s: Double) -> CGPoint {
        CGPoint(x: p.x * c - p.y * s, y: p.x * s + p.y * c)
    }

    /// Long-press a star to report it.
    private var reportGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.6)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .onEnded { value in
                guard case .second(true, let drag?) = value, hypot(drag.translation.width, drag.translation.height) < 12,
                      let star = star(near: drag.startLocation), !star.isMe else { return }
                Haptics.threshold()
                reporting = star
            }
    }

    private func clampZoom(_ z: CGFloat) -> CGFloat { min(9, max(0.6, z)) }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in camera.zoom = clampZoom(camera.zoom * value.magnification) }
    }

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($pan) { value, state, _ in state = value.translation }
            .onEnded { value in
                // Dragging lets go of the followed star; the galaxy keeps turning under a still camera.
                let k = camera.zoom * baseScale
                let base = restingCenter(at: .now)
                camera.center = CGPoint(x: base.x - value.translation.width / k, y: base.y - value.translation.height / k)
                followID = nil
            }
    }

    /// Flies the camera to `target`; with `follow`, it lands on that star where it will be after the turn and rides along.
    private func fly(to target: Camera, follow: Int? = nil, duration: Double = 1.2) {
        let from = liveCamera(at: .now)
        var to = target
        if let follow { to.center = Self.rotated(GalaxyLayout.position(follow), at: .now + duration) }
        followID = nil
        flight = Flight(from: from, to: to, start: .now, duration: duration)
        Task {
            try? await Task.sleep(for: .seconds(duration))
            camera = to
            followID = follow
            flight = nil
        }
    }

    private func locate(_ star: Supporter) {
        selected = star.id
        fly(to: Camera(zoom: 3.4, center: .zero), follow: star.id)
    }

    /// `name` is already validated. The star appears at once; saving to CloudKit (or locally) happens behind it.
    private func join(named name: String) {
        let index = (supporters.map(\.id).max() ?? -1) + 1
        let pending = Supporter(id: index, name: name, isMe: true)
        withAnimation { supporters.append(pending) }
        arrival = Arrival(id: index, start: .now)
        Haptics.keep()
        Task {
            let saved = await GalaxyService.shared.join(name: name, nextIndex: index)
            if let i = supporters.firstIndex(where: { $0.id == index }) { supporters[i] = saved }
        }
        Task {
            try? await Task.sleep(for: .seconds(Arrival.duration * 0.7))
            locate(pending)
        }
    }

    // MARK: - Hit testing

    private func toScreen(_ p: CGPoint, _ cam: Camera, _ size: CGSize) -> CGPoint {
        let k = baseScale * cam.zoom
        return CGPoint(x: size.width / 2 + (p.x - cam.center.x) * k, y: size.height / 2 + (p.y - cam.center.y) * k)
    }

    private func star(near point: CGPoint) -> Supporter? {
        let cam = liveCamera(at: .now)
        var best: (star: Supporter, d: CGFloat)?
        for s in supporters {
            let q = toScreen(Self.rotated(GalaxyLayout.position(s.id), at: .now), cam, viewSize)
            let d = hypot(q.x - point.x, q.y - point.y)
            if d < 28, d < (best?.d ?? .infinity) { best = (s, d) }
        }
        return best?.star
    }

    private func tap(at point: CGPoint) {
        let best = star(near: point)
        withAnimation(.snappy) { selected = best?.id }
        if best != nil { Haptics.threshold() }
    }

    // MARK: - Drawing

    private static let nebulae: [(p: CGPoint, r: Double, blue: Bool)] = (0..<9).map { i in
        let t = 1.5 + GalaxyLayout.rand(i, 30) * 9
        let p = GalaxyLayout.spiral(t: t, arm: i % GalaxyLayout.arms, jitterA: GalaxyLayout.rand(i, 31) - 0.5, jitterR: 0)
        return (p, 70 + GalaxyLayout.rand(i, 32) * 90, GalaxyLayout.rand(i, 33) < 0.5)
    }

    private static let dust: [(p: CGPoint, a: Double)] = (0..<1400).map { i in
        let t = 0.6 + GalaxyLayout.rand(i, 40) * 14
        let p = GalaxyLayout.spiral(t: t, arm: i % GalaxyLayout.arms,
                                    jitterA: (GalaxyLayout.rand(i, 41) - 0.5) * 2.2,
                                    jitterR: (GalaxyLayout.rand(i, 42) - 0.5) * 5)
        return (p, 0.12 + GalaxyLayout.rand(i, 43) * 0.35)
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize, camera cam: Camera, now: Date) {
        let k = baseScale * cam.zoom
        let time = now.timeIntervalSinceReferenceDate
        let screen = CGRect(origin: .zero, size: size).insetBy(dx: -40, dy: -40)
        // The whole galaxy turns slowly around its centre.
        let a = Self.angle(at: now), ca = Foundation.cos(a), sa = Foundation.sin(a)
        func place(_ p: CGPoint) -> CGPoint { toScreen(Self.rotated(p, cos: ca, sin: sa), cam, size) }

        // Far background: faint stars fixed to the screen.
        for i in 0..<120 {
            let p = CGPoint(x: GalaxyLayout.rand(i, 50) * size.width, y: GalaxyLayout.rand(i, 51) * size.height)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: 1.2, height: 1.2)),
                     with: .color(.white.opacity(0.15 + GalaxyLayout.rand(i, 52) * 0.25)))
        }

        // Core glow
        let core = toScreen(.zero, cam, size)
        let coreR = 150 * k
        ctx.fill(Path(ellipseIn: CGRect(x: core.x - coreR, y: core.y - coreR, width: coreR * 2, height: coreR * 2)),
                 with: .radialGradient(Gradient(colors: [Color(hex: 0xFFE3B0).opacity(0.35), Color(hex: 0x7C5CFF).opacity(0.10), .clear]),
                                       center: core, startRadius: 0, endRadius: coreR))

        // Nebulae along the arms
        for n in Self.nebulae {
            let c = place(n.p), r = n.r * k
            let tint = n.blue ? Color(hex: 0x3FA7FF) : Color(hex: 0x6B5CFF)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                     with: .radialGradient(Gradient(colors: [tint.opacity(0.16), .clear]), center: c, startRadius: 0, endRadius: r))
        }

        // Dust
        let dustSize = max(0.8, min(2, 0.9 * sqrt(cam.zoom)))
        for d in Self.dust {
            let q = place(d.p)
            guard screen.contains(q) else { continue }
            ctx.fill(Path(ellipseIn: CGRect(x: q.x, y: q.y, width: dustSize, height: dustSize)), with: .color(.white.opacity(d.a)))
        }

        // The Memori star at the centre
        drawStar(&ctx, at: core, radius: 5 * sqrt(cam.zoom) + 3, color: Color(hex: 0xFFE9C2), glow: 0.9)
        ctx.draw(Text("Memori").font(.system(.caption, design: .rounded).weight(.semibold)).foregroundStyle(.white.opacity(0.85)),
                 at: CGPoint(x: core.x, y: core.y + 14 + 4 * sqrt(cam.zoom)), anchor: .top)

        // Supporters
        let showNames = cam.zoom >= 2.6
        let starR = max(1.6, min(5, 1.5 * sqrt(cam.zoom)))
        for s in supporters {
            var p = place(GalaxyLayout.position(s.id))
            var alpha = 1.0
            if let arrival, arrival.id == s.id {
                // A new star shoots in from the top-right corner with a tail.
                let a = min(1, now.timeIntervalSince(arrival.start) / Arrival.duration)
                let e = 1 - pow(1 - a, 3)
                let from = CGPoint(x: size.width + 60, y: -60)
                let cur = CGPoint(x: from.x + (p.x - from.x) * e, y: from.y + (p.y - from.y) * e)
                if a < 1 {
                    var tail = Path(); tail.move(to: from); tail.addLine(to: cur)
                    ctx.stroke(tail, with: .linearGradient(Gradient(colors: [.clear, Self.gold]), startPoint: from, endPoint: cur),
                               lineWidth: 2)
                }
                p = cur
                alpha = 0.4 + 0.6 * a
            }
            guard screen.contains(p) else { continue }
            let twinkle = 0.7 + 0.3 * sin(time * (0.8 + GalaxyLayout.rand(s.id, 3) * 1.6) + GalaxyLayout.rand(s.id, 4) * 6.28)
            if s.isMe {
                let pulse = 0.5 + 0.5 * sin(time * 2.2)
                let ring = starR * 3.2 + CGFloat(pulse) * 6
                ctx.stroke(Path(ellipseIn: CGRect(x: p.x - ring, y: p.y - ring, width: ring * 2, height: ring * 2)),
                           with: .color(Self.gold.opacity(0.25 + 0.35 * (1 - pulse))), lineWidth: 1.2)
                drawStar(&ctx, at: p, radius: starR * 1.5, color: Self.gold, glow: alpha)
            } else {
                let tint = GalaxyLayout.rand(s.id, 5) < 0.25 ? Color(hex: 0xBFD7FF) : .white
                drawStar(&ctx, at: p, radius: starR, color: tint.opacity(twinkle * alpha), glow: 0.5 * twinkle * alpha)
            }
            if showNames || s.id == selected || s.isMe {
                let emphasised = s.id == selected || s.isMe
                ctx.draw(Text(s.name)
                            .font(.system(size: emphasised ? 13 : 10, weight: emphasised ? .semibold : .regular, design: .rounded))
                            .foregroundStyle(s.isMe ? Self.gold : .white.opacity(emphasised ? 0.95 : 0.6)),
                         at: CGPoint(x: p.x, y: p.y + starR + 4), anchor: .top)
            }
        }
    }

    private func drawStar(_ ctx: inout GraphicsContext, at p: CGPoint, radius r: CGFloat, color: Color, glow: Double) {
        let g = r * 4
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - g, y: p.y - g, width: g * 2, height: g * 2)),
                 with: .radialGradient(Gradient(colors: [color.opacity(0.45 * glow), .clear]), center: p, startRadius: 0, endRadius: g))
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color))
    }
}

extension Supporter {
    /// Stand-in names for screenshots (`-debugGalaxyMock YES`) and the preview.
    static let mock: [Supporter] = {
        let first = ["Mint", "Ploy", "Bank", "Fern", "Earth", "Nan", "Tong", "Beam", "Gift", "Pond", "Aom", "Jay",
                     "Ice", "Mild", "Pim", "Tae", "Joy", "Kao", "Namtan", "Boss", "Fah", "Oat", "June", "Pang",
                     "Mochi", "Neko", "Sora", "Luna", "Kai", "Ren", "Yuki", "Mai", "Leo", "Nina", "Max", "Ava"]
        let suffix = ["", "", "", "", " & Mochi", " K.", " M.", " P."]
        return (0..<140).map { i in
            let name = first[Int(GalaxyLayout.rand(i, 60) * Double(first.count))]
                + suffix[Int(GalaxyLayout.rand(i, 61) * Double(suffix.count))]
            return Supporter(id: i, name: i == 0 ? "Memori's first fan" : name)
        }
    }()
}

#Preview { GalaxyView(supporters: Supporter.mock).environment(SupporterStore()) }
