import SwiftUI
import AppKit

struct EditingPanelView: View {
    @ObservedObject var editVM: PhotoEditViewModel

    private static let fontFamilies: [String] =
        ["System"] + NSFontManager.shared.availableFontFamilies.sorted()

    // MARK: Resize state

    private enum ResizeUnit: String, CaseIterable {
        case inches = "Inches"
        case pixels = "Pixels"
    }

    @State private var isResizeExpanded: Bool = false
    @State private var resizeUnit: ResizeUnit = .inches
    @State private var resizeWidthText: String = ""
    @State private var resizeHeightText: String = ""
    @State private var lockAspect: Bool = true
    @State private var isSyncingResizeFields: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {

                Toggle(isOn: $editVM.adjustments.autoEnhance) {
                    Label("Auto Enhance", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .toggleStyle(.button)
                .help("One-click enhancement — your adjustments below apply on top")

                Divider().padding(.vertical, 4)

                sectionHeader("Crop")
                VStack(spacing: 8) {
                    Button {
                        editVM.beginCrop()
                    } label: {
                        Label(editVM.adjustments.cropRect == nil ? "Crop Image…" : "Adjust Crop…",
                              systemImage: "crop")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(editVM.isCropping || editVM.isEditingText)

                    if editVM.isCropping {
                        Text("Drag the corners or the box on the image, then Apply.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if editVM.adjustments.cropRect != nil {
                        Button {
                            editVM.applyCrop(nil)
                        } label: {
                            Label("Remove Crop", systemImage: "xmark.circle")
                                .font(.callout)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }

                Divider().padding(.vertical, 4)

                sectionHeader("Resize")
                resizeSection

                Divider().padding(.vertical, 4)

                sectionHeader("Text")
                textSection

                Divider().padding(.vertical, 4)

                sectionHeader("Light")
                adjustmentRow("Exposure",     value: $editVM.adjustments.exposure,     range: -2...2)
                adjustmentRow("Brightness",   value: $editVM.adjustments.brightness,   range: -1...1)
                adjustmentRow("Contrast",     value: $editVM.adjustments.contrast,     range: -1...1)
                adjustmentRow("Highlights",   value: $editVM.adjustments.highlights,   range: -1...1)
                adjustmentRow("Shadows",      value: $editVM.adjustments.shadows,      range: -1...1)
                adjustmentRow("Whites",       value: $editVM.adjustments.whites,       range: -1...1)
                adjustmentRow("Blacks",       value: $editVM.adjustments.blacks,       range: -1...1)

                Divider().padding(.vertical, 4)

                sectionHeader("Color")
                adjustmentRow("Saturation",   value: $editVM.adjustments.saturation,   range: -1...1)
                adjustmentRow("Vibrance",     value: $editVM.adjustments.vibrance,     range: -1...1)
                adjustmentRow("Hue",          value: $editVM.adjustments.hue,          range: -180...180)
                adjustmentRow("Warmth",       value: $editVM.adjustments.warmth,       range: -1...1)

                Divider().padding(.vertical, 4)

                sectionHeader("Detail")
                adjustmentRow("Sharpness",    value: $editVM.adjustments.sharpness,    range: 0...1)
                adjustmentRow("Noise Reduction", value: $editVM.adjustments.noiseReduction, range: 0...1)

                Divider().padding(.vertical, 4)

                // Save buttons
                VStack(spacing: 8) {
                    Button {
                        Task { await editVM.saveAs(overwrite: false) }
                    } label: {
                        Label("Save as New Copy…", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(editVM.adjustments.isDefault || editVM.isSaving)

                    Button {
                        Task { await editVM.saveAs(overwrite: true) }
                    } label: {
                        Label("Overwrite Original", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(editVM.adjustments.isDefault || editVM.isSaving)

                    Button {
                        editVM.reset()
                    } label: {
                        Label("Reset All", systemImage: "arrow.counterclockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(editVM.adjustments.isDefault)
                    .foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
            .padding(16)
        }
        .frame(width: 240)
        .background(.bar)
        .onChange(of: editVM.adjustments) { _ in
            editVM.adjustmentsDidChange()
        }
    }

    // MARK: - Resize section

    @ViewBuilder
    private var resizeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isResizeExpanded {
                Button {
                    repopulateResizeFields()
                    isResizeExpanded = true
                } label: {
                    Label(editVM.adjustments.targetPixelSize == nil ? "Resize Image…" : "Adjust Size…",
                          systemImage: "aspectratio")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                if editVM.adjustments.targetPixelSize != nil {
                    Button {
                        editVM.applyResize(nil)
                        repopulateResizeFields()
                    } label: {
                        Label("Reset Size", systemImage: "xmark.circle")
                            .font(.callout)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            } else {
                Picker("", selection: $resizeUnit) {
                    ForEach(ResizeUnit.allCases, id: \.self) { unit in
                        Text(unit.rawValue).tag(unit)
                    }
                }
                .pickerStyle(.radioGroup)
                .horizontalRadioGroupLayout()
                .labelsHidden()

                HStack(spacing: 6) {
                    TextField("W", text: $resizeWidthText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 62)
                    Text("×")
                        .foregroundStyle(.secondary)
                    TextField("H", text: $resizeHeightText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 62)
                    Text(resizeUnit == .inches ? "in" : "px")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Toggle("Lock aspect ratio", isOn: $lockAspect)
                    .toggleStyle(.checkbox)
                    .font(.callout)

                if resizeUnit == .inches {
                    Text("Inches use the image's \(Int(editVM.sourceDPI.rounded())) DPI.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Button("Done") { commitResize() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .disabled(editVM.isCropping || editVM.isEditingText)
        .onReceive(editVM.$originalImage) { _ in
            DispatchQueue.main.async {
                isResizeExpanded = false
                repopulateResizeFields()
            }
        }
        .onChange(of: editVM.adjustments.cropRect) { _ in repopulateResizeFields() }
        .onChange(of: editVM.adjustments.targetPixelSize) { size in
            if size == nil { repopulateResizeFields() }
        }
        .onChange(of: resizeUnit) { newUnit in convertResizeFields(to: newUnit) }
        .onChange(of: resizeWidthText) { _ in syncLinkedField(drivenByWidth: true) }
        .onChange(of: resizeHeightText) { _ in syncLinkedField(drivenByWidth: false) }
    }

    // MARK: Resize helpers

    private func formatValue(pixels: CGFloat, unit: ResizeUnit) -> String {
        switch unit {
        case .pixels: return String(Int(pixels.rounded()))
        case .inches: return String(format: "%.2f", pixels / editVM.sourceDPI)
        }
    }

    private func parseValue(_ text: String, unit: ResizeUnit) -> CGFloat? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value > 0
        else { return nil }
        let px = unit == .inches ? CGFloat(value) * editVM.sourceDPI : CGFloat(value)
        return (1...30_000).contains(px) ? px : nil
    }

    private func repopulateResizeFields() {
        guard let size = editVM.adjustments.targetPixelSize ?? editVM.effectiveBasePixelSize
        else { return }
        isSyncingResizeFields = true
        resizeWidthText = formatValue(pixels: size.width, unit: resizeUnit)
        resizeHeightText = formatValue(pixels: size.height, unit: resizeUnit)
        isSyncingResizeFields = false
    }

    private func convertResizeFields(to newUnit: ResizeUnit) {
        let oldUnit: ResizeUnit = newUnit == .inches ? .pixels : .inches
        isSyncingResizeFields = true
        if let w = parseValue(resizeWidthText, unit: oldUnit) {
            resizeWidthText = formatValue(pixels: w, unit: newUnit)
        }
        if let h = parseValue(resizeHeightText, unit: oldUnit) {
            resizeHeightText = formatValue(pixels: h, unit: newUnit)
        }
        isSyncingResizeFields = false
    }

    private func syncLinkedField(drivenByWidth: Bool) {
        guard lockAspect, !isSyncingResizeFields,
              let base = editVM.effectiveBasePixelSize, base.height > 0 else { return }
        let aspect = base.width / base.height
        isSyncingResizeFields = true
        if drivenByWidth, let w = parseValue(resizeWidthText, unit: resizeUnit) {
            resizeHeightText = formatValue(pixels: w / aspect, unit: resizeUnit)
        } else if !drivenByWidth, let h = parseValue(resizeHeightText, unit: resizeUnit) {
            resizeWidthText = formatValue(pixels: h * aspect, unit: resizeUnit)
        }
        isSyncingResizeFields = false
    }

    private func commitResize() {
        guard let w = parseValue(resizeWidthText, unit: resizeUnit),
              let h = parseValue(resizeHeightText, unit: resizeUnit) else { return }
        editVM.applyResize(CGSize(width: w.rounded(), height: h.rounded()))
        isResizeExpanded = false
    }

    // MARK: - Text overlay section

    @ViewBuilder
    private var textSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if editVM.isEditingText {
                Button {
                    editVM.isPlacingText = true
                } label: {
                    Label("Add Text", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(editVM.isPlacingText)

                if let overlay = selectedOverlayBinding {
                    overlayEditor(overlay)
                } else if !editVM.adjustments.textOverlays.isEmpty && !editVM.isPlacingText {
                    Text("Click a text on the image to edit it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    editVM.endTextEditing()
                } label: {
                    Label("Done", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button {
                    editVM.beginTextEditing()
                } label: {
                    Label(editVM.adjustments.textOverlays.isEmpty ? "Add Text…" : "Edit Text…",
                          systemImage: "textformat")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(editVM.isCropping)

                if !editVM.adjustments.textOverlays.isEmpty {
                    Button {
                        editVM.adjustments.textOverlays = []
                    } label: {
                        Label("Remove All Text", systemImage: "xmark.circle")
                            .font(.callout)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    // Resolves by id on every access: a captured index would go stale
    // (and crash) when the overlay is deleted mid-update.
    private var selectedOverlayBinding: Binding<TextOverlay>? {
        guard let id = editVM.selectedOverlayID,
              editVM.adjustments.textOverlays.contains(where: { $0.id == id })
        else { return nil }
        return Binding(
            get: {
                editVM.adjustments.textOverlays.first(where: { $0.id == id }) ?? TextOverlay()
            },
            set: { newValue in
                if let idx = editVM.adjustments.textOverlays.firstIndex(where: { $0.id == id }) {
                    editVM.adjustments.textOverlays[idx] = newValue
                }
            }
        )
    }

    private func overlayEditor(_ overlay: Binding<TextOverlay>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Text", text: overlay.text)
                .textFieldStyle(.roundedBorder)

            Picker("Font", selection: overlay.fontFamily) {
                ForEach(Self.fontFamilies, id: \.self) { family in
                    Text(family).tag(family)
                }
            }

            Picker("Weight", selection: overlay.weightIndex) {
                ForEach(0..<TextOverlay.weights.count, id: \.self) { i in
                    Text(TextOverlay.weights[i].name).tag(i)
                }
            }

            HStack {
                Text("Size")
                    .font(.callout)
                Slider(value: overlay.relativeSize, in: 0.02...0.20)
            }

            HStack(spacing: 6) {
                ForEach(0..<TextOverlay.palette.count, id: \.self) { i in
                    let c = TextOverlay.palette[i]
                    Circle()
                        .fill(Color(red: c.red, green: c.green, blue: c.blue))
                        .frame(width: 18, height: 18)
                        .overlay(
                            Circle().strokeBorder(
                                overlay.colorIndex.wrappedValue == i
                                    ? Color.accentColor
                                    : Color.secondary.opacity(0.4),
                                lineWidth: overlay.colorIndex.wrappedValue == i ? 2 : 1
                            )
                        )
                        .onTapGesture { overlay.colorIndex.wrappedValue = i }
                        .help(c.name)
                }
            }

            Button(role: .destructive) {
                editVM.deleteOverlay(id: overlay.id.wrappedValue)
            } label: {
                Label("Delete Text", systemImage: "trash")
                    .font(.callout)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.red)
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Helper views

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.bottom, -6)
    }

    private func adjustmentRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(label)
                    .font(.callout)
                Spacer()
                Text(formatted(value.wrappedValue, range: range))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(value.wrappedValue == 0 ? .secondary : .primary)
                    .frame(width: 40, alignment: .trailing)
            }
            HStack {
                Slider(value: value, in: range)
                    .tint(value.wrappedValue == 0 ? Color.accentColor.opacity(0.5) : .accentColor)

                // Reset dot button
                Button {
                    withAnimation(.easeOut(duration: 0.1)) { value.wrappedValue = 0 }
                } label: {
                    Circle()
                        .fill(value.wrappedValue != 0 ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
                .buttonStyle(.plain)
                .help("Reset \(label)")
                .opacity(value.wrappedValue != 0 ? 1 : 0.4)
            }
        }
    }

    private func formatted(_ val: Double, range: ClosedRange<Double>) -> String {
        if range == -180.0...180.0 {
            return String(format: "%+.0f°", val)
        }
        if val == 0 { return "0" }
        return String(format: "%+.2f", val)
    }
}
