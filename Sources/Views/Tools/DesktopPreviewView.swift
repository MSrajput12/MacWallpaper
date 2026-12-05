import SwiftUI

/// A *simulated* desktop: menu bar, Dock and icons are drawn by this app on top of the wallpaper.
/// It is a preview aid only and does not read or change the real desktop.
struct DesktopPreviewView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coordinator: WallpaperCoordinator
    @EnvironmentObject private var settings: SettingsManager
    @State private var itemID: UUID?
    @State private var scaling: ScalingMode = .fill
    @State private var showIcons = true
    @State private var showDock = true
    @State private var showWidgets = true
    @State private var darkChrome = true
    @State private var picking = false
    @State private var fullScreen = false

    private var item: WallpaperItem? { (itemID ?? router.desktopPreviewItemID).flatMap { library.item($0) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("Desktop Preview").font(.title2.weight(.semibold))
                Spacer()
                Picker("Scaling", selection: $scaling) { ForEach(ScalingMode.allCases) { Text($0.title).tag($0) } }.frame(width: 220)
                Toggle("Icons", isOn: $showIcons); Toggle("Dock", isOn: $showDock); Toggle("Widgets", isOn: $showWidgets)
                Toggle("Dark", isOn: $darkChrome)
                Button("Choose…") { picking = true }
                Button { fullScreen = true } label: { Label("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") }.disabled(item == nil)
            }
            .padding(16)
            Divider()
            if let item {
                VStack(spacing: 12) {
                    SimulatedDesktop(item: item, scaling: scaling, icons: showIcons, dock: showDock, widgets: showWidgets, dark: darkChrome)
                        .aspectRatio(16.0 / 10.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .shadow(radius: 12, y: 4)
                        .padding(24)
                    HStack {
                        Button { coordinator.apply(itemID: item.id, effects: { var e = settings.settings.defaultEffects; e.scaling = scaling; return e }()) } label: {
                            Label("Apply This Wallpaper", systemImage: "checkmark.circle.fill")
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                    }
                    Text("This is a simulation. The menu bar, Dock, icons and widgets are illustrative and will not match your real desktop exactly.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyStateView(symbol: "display", title: "Choose a wallpaper to preview",
                               message: "See how it looks behind a menu bar, Dock, icons and widgets before applying it.",
                               actionTitle: "Choose Wallpaper…") { picking = true }
            }
        }
        .sheet(isPresented: $picking) {
            WallpaperPickerSheet(title: "Preview which wallpaper?", allowsMultiple: false) { ids in itemID = ids.first }
        }
        .sheet(isPresented: $fullScreen) {
            if let item {
                ZStack(alignment: .topTrailing) {
                    SimulatedDesktop(item: item, scaling: scaling, icons: showIcons, dock: showDock, widgets: showWidgets, dark: darkChrome)
                    Button("Close") { fullScreen = false }.keyboardShortcut(.cancelAction).padding(12)
                }
                .frame(minWidth: 900, minHeight: 560)
            }
        }
    }
}

struct SimulatedDesktop: View {
    let item: WallpaperItem
    let scaling: ScalingMode
    let icons: Bool
    let dock: Bool
    let widgets: Bool
    let dark: Bool
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var thumbnails: ThumbnailCache
    @State private var image: NSImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: item.palette?.background.r ?? 0, green: item.palette?.background.g ?? 0, blue: item.palette?.background.b ?? 0)
                if let image { wallpaper(image, size: geo.size) }
                else { ProgressView() }
                if widgets {
                    VStack(alignment: .trailing, spacing: 10) {
                        widget("Clock", "10:09")
                        widget("Weather", "22°")
                        widget("Calendar", "Today")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 36).padding(.trailing, 14)
                }
                if icons {
                    VStack(alignment: .trailing, spacing: 14) {
                        ForEach(["Macintosh HD", "Projects", "Screenshots"], id: \.self) { n in
                            VStack(spacing: 3) {
                                Image(systemName: n == "Macintosh HD" ? "internaldrive" : "folder.fill").font(.system(size: geo.size.width * 0.04))
                                Text(n).font(.system(size: max(8, geo.size.width * 0.012)))
                            }
                            .foregroundStyle(.white).shadow(radius: 2)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: widgets ? .bottomTrailing : .topTrailing)
                    .padding(.top, 40).padding(.trailing, widgets ? 14 : 18).padding(.bottom, dock ? 80 : 18)
                }
                VStack(spacing: 0) {
                    HStack(spacing: 14) {
                        Image(systemName: "applelogo")
                        Text("Finder").fontWeight(.semibold)
                        Text("File"); Text("Edit"); Text("View")
                        Spacer()
                        Image(systemName: "wifi"); Image(systemName: "battery.100"); Text("Wed 10:09")
                    }
                    .font(.system(size: max(9, geo.size.width * 0.013)))
                    .foregroundStyle(dark ? .white : .black)
                    .padding(.horizontal, 12).frame(height: max(18, geo.size.height * 0.04))
                    .background(.ultraThinMaterial.opacity(0.9))
                    Spacer()
                    if dock {
                        HStack(spacing: 10) {
                            ForEach(0..<7, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 8).fill([Color.blue, .green, .orange, .pink, .purple, .gray, .teal][i].gradient)
                                    .frame(width: geo.size.width * 0.045, height: geo.size.width * 0.045)
                            }
                        }
                        .padding(8).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16)).padding(.bottom, 8)
                    }
                }
            }
            .environment(\.colorScheme, dark ? .dark : .light)
        }
        .task(id: item.id) { image = await thumbnails.thumbnail(for: item, url: library.url(for: item), maxPixel: 1600) }
    }

    @ViewBuilder private func wallpaper(_ img: NSImage, size: CGSize) -> some View {
        switch scaling {
        case .fill: Image(nsImage: img).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
        case .fit: Image(nsImage: img).resizable().scaledToFit().frame(width: size.width, height: size.height)
        case .center: Image(nsImage: img).frame(width: size.width, height: size.height).clipped()
        case .original:
            ZStack {
                Image(nsImage: img).resizable().scaledToFill().frame(width: size.width, height: size.height).blur(radius: 30).clipped()
                Image(nsImage: img).resizable().scaledToFit().frame(width: size.width, height: size.height)
            }
        }
    }

    private func widget(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading) { Text(t).font(.caption2).foregroundStyle(.secondary); Text(v).font(.headline) }
            .padding(8).frame(width: 90, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}
