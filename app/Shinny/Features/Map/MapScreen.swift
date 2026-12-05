import Horizon
import MapKit
import ShinnyKit
import SwiftUI

struct MapScreen: View {
    @Environment(FeedStore.self) private var store
    @State private var layer: Set<MapLayer> = [.all]
    @State private var position: MapCameraPosition = .region(MapScreen.westIsland)
    @State private var showsHomePicker = false
    @State private var showsClosest = false

    static let westIsland = MKCoordinateRegion(
        center: CLLocationCoordinate2D(Coordinate.westIsland),
        span: MKCoordinateSpan(latitudeDelta: 0.11, longitudeDelta: 0.17))

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = store.now()
            let shown = store.mapFacilities(layer.first ?? .all)
            ZStack(alignment: .top) {
                Map(position: $position) {
                    ForEach(shown) { facility in
                        if let c = facility.coordinate {
                            Annotation(facility.name, coordinate: CLLocationCoordinate2D(c), anchor: facility.kind.isIndoorLike ? .bottom : .center) {
                                NavigationLink(value: Route.rink(facility.id)) {
                                    MapMarker(facility: facility, status: store.status(for: facility.id),
                                              open: MapLogic.isOpenNow(facility, status: store.status(for: facility.id), sessions: store.sessions(at: facility.id), now: now))
                                }
                                .buttonStyle(PressDimStyle())
                            }
                            .annotationTitles(.hidden)
                        }
                    }
                    if let home = store.home {
                        Annotation("Home", coordinate: CLLocationCoordinate2D(home)) {
                            Image(systemName: "house.fill")
                                .font(.horizon(Font.TextStyle.caption, weight: .bold))
                                .foregroundStyle(ShinnyTokens.onInk)
                                .padding(7)
                                .background(Circle().fill(PageInk.primary))
                                .accessibilityLabel("Home")
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .mapControls { MapCompass(); MapScaleView() }

                VStack(alignment: .leading, spacing: 6) {
                    FilterChipRow(MapLayer.allCases.map { FilterChip(id: $0, label: $0.label) },
                                  picked: $layer, label: Text("Show on map"), inset: ShinnyTokens.margin)
                    Text("\(shown.count) on map · places are approximate")
                        .font(.horizon(.caption))
                        .foregroundStyle(PageInk.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .padding(.leading, ShinnyTokens.margin - 10)
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial)
            }
            .safeAreaInset(edge: .bottom) {
                ClosestPanel(showsAll: $showsClosest, now: now, setHome: { showsHomePicker = true })
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
        }
        .tabPage("Map")
        .sheet(isPresented: $showsHomePicker) { HomePicker() }
        .sheet(isPresented: $showsClosest) {
            NavigationStack { ClosestList().withRoutes() }.presentationDetents([.medium, .large])
        }
    }
}

/// An arena is a pill with its short name; an outdoor rink is a dot in its status's colour.
struct MapMarker: View {
    let facility: Facility
    let status: LiveStatus
    let open: Bool

    var body: some View {
        let dot = StatusPillStyle.colors(status.pillTone).dot
        Group {
            if facility.kind.isIndoorLike {
                VStack(spacing: 0) {
                    HStack(spacing: 5) {
                        Circle().fill(open ? Color.seafoam : PageInk.quiet).frame(width: 7, height: 7)
                        Text(Self.shortName(facility.name))
                            .font(.horizon(Font.TextStyle.caption, weight: .bold))
                            .foregroundStyle(ShinnyTokens.onInk)
                    }
                    .padding(.horizontal, 9)
                    .frame(minHeight: 26)
                    .background(Capsule().fill(PageInk.primary))
                    Triangle().fill(PageInk.primary).frame(width: 10, height: 6)
                }
            } else {
                Circle()
                    .fill(dot)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(facility.name), \(spokenStatus)\(open ? ", open now" : "")")
        .accessibilityAddTraits(.isButton)
    }

    /// What the dot says, with its age when it's old: grey alone doesn't reach VoiceOver.
    private var spokenStatus: String {
        switch status {
        case .noLiveStatus: return "no live status"
        case .known(let k):
            guard k.isOld, let asOf = k.asOf else { return status.label }
            return "\(status.label), not updated since \(Format.monthDay(asOf))"
        }
    }

    static func shortName(_ name: String) -> String {
        for suffix in [" Arena", " Arenas", " Rink"] where name.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return name
    }
}

nonisolated struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}

/// The three places nearest Home, over the map.
struct ClosestPanel: View {
    @Environment(FeedStore.self) private var store
    @Binding var showsAll: Bool
    let now: Date
    let setHome: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Closest to home").font(.horizon(.headline)).foregroundStyle(PageInk.primary)
                Spacer()
                if store.home != nil {
                    Button("Show all") { showsAll = true }.buttonStyle(InlineButtonStyle(.small))
                }
            }
            if store.home == nil {
                HStack {
                    Text("Set Home once to see the rinks nearest you. Shinny never asks for your location.")
                        .font(.horizon(.footnote)).foregroundStyle(PageInk.secondary)
                    Spacer(minLength: 8)
                    Button("Set Home", action: setHome)
                        .buttonStyle(PillButtonStyle(.standard))
                }
            } else {
                ForEach(store.closestToHome(limit: 3), id: \.facility.id) { item in
                    NavigationLink(value: Route.rink(item.facility.id)) {
                        ClosestRow(item: item, now: now)
                    }
                    .buttonStyle(PressDimStyle())
                }
            }
        }
        // Measures the drives once Home and the feed's places are both known, and again when either changes.
        .task(id: "\(String(describing: store.home))|\(store.facilities.count)") { await store.measureDrives() }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Radius.card + 4).fill(ShinnyTokens.card)
            .shadow(color: ShinnyTokens.cardShadow, radius: 12, y: 4))
    }
}

/// A place near Home. The car means the distance is by road; without it (before Apple Maps has
/// answered, or offline) it's a straight line.
struct ClosestRow: View {
    @Environment(FeedStore.self) private var store
    let item: NearbyFacility
    let now: Date

    var body: some View {
        let facility = item.facility
        let status = store.status(for: facility.id)
        HStack(spacing: 10) {
            Circle().fill(StatusPillStyle.colors(status.pillTone).dot).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(facility.name).font(.horizon(.subheadline, weight: .semibold)).foregroundStyle(PageInk.primary)
                Text(Self.detail(facility, status: status, sessions: store.sessions(at: facility.id), now: now))
                    .font(.horizon(.caption)).foregroundStyle(PageInk.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                if item.byRoad {
                    Image(systemName: "car.fill").font(.horizon(.caption2)).foregroundStyle(PageInk.secondary)
                }
                Text(MapLogic.distanceLabel(item.metres))
                    .font(.horizon(.footnote, weight: .semibold)).monospacedDigit().foregroundStyle(PageInk.primary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.byRoad ? "\(MapLogic.distanceLabel(item.metres)) drive"
                                            : "\(MapLogic.distanceLabel(item.metres)) in a straight line")
        }
        .frame(minHeight: 40)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    static func detail(_ facility: Facility, status: LiveStatus, sessions: [Session], now: Date) -> String {
        // The city's fresh "closed" wins over the schedule.
        if status.tone == .closed { return "\(status.label) · \(status.freshnessLine(now: now).lowercasedFirst)" }
        let useful = sessions.filter { $0.activity != .other && $0.end > now }
        if let on = useful.first(where: { $0.isInProgress(at: now) }) {
            return "On now: \(on.title) until \(Format.clock(on.end))"
        }
        if facility.kind.isIndoorLike, let next = useful.first {
            return "Next: \(next.title) \(Format.dayPrefix(next.start, now: now))\(Format.clock(next.start)) \(Format.ampm(next.start))"
        }
        if status == .noLiveStatus { return "No live status, check in person" }
        return "\(status.label) · \(status.freshnessLine(now: now).lowercasedFirst)"
    }
}

struct ClosestList: View {
    @Environment(FeedStore.self) private var store

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = store.now()
            List(store.closestToHome(limit: 12), id: \.facility.id) { item in
                NavigationLink(value: Route.rink(item.facility.id)) {
                    ClosestRow(item: item, now: now)
                }
            }
        }
        .task { await store.measureDrives() }
        .listStyle(.plain)
        .navigationTitle("Closest to home")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Home, picked on a map: the point under the pin. Kept on this phone only.
struct HomePicker: View {
    @Environment(FeedStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var position: MapCameraPosition = .region(MapScreen.westIsland)
    @State private var center = CLLocationCoordinate2D(Coordinate.westIsland)

    var body: some View {
        NavigationStack {
            ZStack {
                Map(position: $position)
                    .mapStyle(.standard(pointsOfInterest: .excludingAll))
                    .onMapCameraChange(frequency: .continuous) { center = $0.region.center }
                Image(systemName: "house.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(ShinnyTokens.onInk, PageInk.primary)
                    .shadow(radius: 3)
                    .accessibilityHidden(true)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Text("Move the map until the house is on your home. It's kept on this phone only; Apple Maps uses it to measure the drive to each rink. Shinny never uses your location.")
                        .font(.horizon(.footnote)).foregroundStyle(PageInk.secondary)
                    Button {
                        store.setHome(Coordinate(latitude: center.latitude, longitude: center.longitude))
                        dismiss()
                    } label: { Text("Set Home here").frame(maxWidth: .infinity) }
                        .buttonStyle(PillButtonStyle(.prominent, height: PillButtonStyle.Height.large))
                    if store.home != nil {
                        Button("Clear Home") { store.setHome(nil); dismiss() }
                            .buttonStyle(PillButtonStyle(.bare))
                    }
                }
                .padding(16)
                .background(ShinnyTokens.page)
            }
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                if let home = store.home {
                    let c = CLLocationCoordinate2D(home)
                    center = c
                    position = .region(MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.03)))
                }
            }
        }
    }
}

extension CLLocationCoordinate2D {
    init(_ c: Coordinate) { self.init(latitude: c.latitude, longitude: c.longitude) }
}

#Preview {
    NavigationStack { MapScreen().withRoutes() }.environment(FeedStore.preview)
}
