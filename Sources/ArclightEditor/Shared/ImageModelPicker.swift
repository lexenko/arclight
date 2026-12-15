import ArclightCore
import SwiftUI

struct ImageModelList: View {
    let selected: String
    var autoTitle = "Auto"
    var autoDetail = "Best model for each picture"
    let onSelect: (String) -> Void

    static func label(_ id: String, autoLabel: String = "Auto") -> String {
        if id == ModelCatalog.auto { return autoLabel }
        if id == ModelCatalog.codexBuiltin { return "Codex built-in" }
        return ModelCatalog.entry(id)?.label ?? id
    }

    static func detail(_ e: ModelCatalog.Entry) -> String {
        "\(e.priceNote) · \(e.bestFor)" + (e.expensive ? " (expensive)" : "")
    }

    var body: some View {
        SmallCapsLabel("Built-in (Codex)").padding(.horizontal, 6).padding(.top, 2)
        OptionRow(
            title: "Codex built-in",
            detail: "Included in Codex subscription (uses Codex image_gen, no fal charge)",
            on: selected == ModelCatalog.codexBuiltin
        ) {
            onSelect(ModelCatalog.codexBuiltin)
        }
        SmallCapsLabel("Alibaba Token Plan").padding(.horizontal, 6).padding(.top, 6)
        ForEach(ModelCatalog.alibabaImages) { e in
            OptionRow(title: e.label, detail: "\(e.priceNote) · \(e.bestFor)", on: selected == e.id) {
                onSelect(e.id)
            }
        }
        SmallCapsLabel("fal.ai").padding(.horizontal, 6).padding(.top, 6)
        OptionRow(title: autoTitle, detail: autoDetail, on: selected == ModelCatalog.auto) {
            onSelect(ModelCatalog.auto)
        }
        ForEach(ModelCatalog.images) { e in
            OptionRow(title: e.label, detail: Self.detail(e), on: selected == e.id) {
                onSelect(e.id)
            }
        }
    }
}

struct Model3DList: View {
    let selected: String
    var autoTitle = "Auto"
    let onSelect: (String) -> Void

    var body: some View {
        OptionRow(
            title: autoTitle, detail: "Trellis 2 ($0.30), Trellis ($0.02) for drafts",
            on: selected == ModelCatalog.auto
        ) {
            onSelect(ModelCatalog.auto)
        }
        ForEach(ModelCatalog.models3D) { e in
            OptionRow(title: e.label, detail: ImageModelList.detail(e), on: selected == e.id) {
                onSelect(e.id)
            }
        }
    }
}

struct ImageModelPicker: View {
    @State private var models = ImageSettings.models
    @State private var popover = false
    @State private var hover = false

    var body: some View {
        Button {
            popover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "cpu").font(.system(size: 10))
                Text(ImageModelList.label(models.generate)).font(UI.small).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                    .rotationEffect(.degrees(popover ? 180 : 0))
            }
            .foregroundStyle(hover || popover ? UI.text : UI.dim)
            .padding(.horizontal, 7).frame(height: 24)
            .background(Capsule().fill(hover || popover ? UI.hover : UI.raised))
            .contentShape(Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
        .animation(Motion.snappy, value: popover)
        .help("Image model (price per picture)")
        .fastPopover(isPresented: $popover, edge: .top, align: .leading) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ImageModelList(selected: models.generate) { id in
                        models.generate = id
                        ImageSettings.models = models
                        popover = false
                    }
                }
            }
            .frame(height: 330)
            .popoverChrome(width: 340)
        }
        .onAppear { models = ImageSettings.models }
    }
}

struct ChatModelMenu: View {
    @State private var models = ImageSettings.models
    @State private var hasKey = true
    @State private var popover = false
    @State private var tab = "Images"

    private var hasCustomSelection: Bool {
        models.generate != ModelCatalog.auto || models.model3D != ModelCatalog.auto
    }

    var body: some View {
        HeaderChip(active: popover, action: { popover.toggle() }) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Image(systemName: "photo.stack").font(.system(size: 10, weight: .medium))
                        .foregroundStyle(UI.dim)
                    Text(ImageModelList.label(models.generate)).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                        .foregroundStyle(UI.faint)
                        .rotationEffect(.degrees(popover ? 180 : 0))
                }
                .fixedSize()
                HStack(spacing: 3) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "photo.stack").font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(hasCustomSelection ? UI.accent : UI.dim)
                        if hasCustomSelection {
                            Circle().fill(UI.accent).frame(width: 4.5, height: 4.5).offset(x: 3, y: -2)
                        }
                    }
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                        .foregroundStyle(UI.faint)
                        .rotationEffect(.degrees(popover ? 180 : 0))
                }
                .fixedSize()
            }
        }
        .help(
            "Image model: \(ImageModelList.label(models.generate)) · 3D model: \(ImageModelList.label(models.model3D))"
        )
        .fastPopover(isPresented: $popover, edge: .top, align: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SegmentedChoice(value: tab, options: ["Images", "3D"]) { tab = $0 }
                        .frame(width: 140)
                    Spacer()
                    if !hasKey {
                        Button("Add key…") {
                            popover = false; ChatSettingsLink.open()
                        }
                        .buttonStyle(HoverButtonStyle(name: "add image key", height: 22))
                    }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if tab == "Images" {
                            ImageModelList(selected: models.generate, autoDetail: "Best fal.ai model for each picture")
                            {
                                id in
                                models.generate = id; ImageSettings.models = models; popover = false
                            }
                        } else {
                            Model3DList(selected: models.model3D) { id in
                                models.model3D = id; ImageSettings.models = models; popover = false
                            }
                        }
                    }
                }
                .frame(height: 240)
            }
            .popoverChrome(width: 330)
            .onAppear { hasKey = KeychainStore.hasAnyImageKey }
        }
        .onAppear { models = ImageSettings.models }
    }
}
