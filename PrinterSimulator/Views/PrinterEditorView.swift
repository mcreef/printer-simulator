import SwiftUI

struct PrinterEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft: VirtualPrinter
    @State private var template: PrinterTemplate?
    @State private var customWidth = ""
    @State private var customHeight = ""
    let isNew: Bool
    let onSave: (VirtualPrinter) -> Void

    init(printer: VirtualPrinter, isNew: Bool, onSave: @escaping (VirtualPrinter) -> Void) {
        _draft = State(initialValue: printer)
        self.isNew = isNew
        self.onSave = onSave
    }

    private var isRegistered: Bool { !isNew && store.isRegistered(draft) }

    private var queueConflict: Bool {
        store.printers.contains { $0.id != draft.id && $0.queueName.lowercased() == draft.queueName.lowercased() }
    }

    private var validationMessage: String? {
        if draft.displayName.trimmingCharacters(in: .whitespaces).isEmpty { return String(localized: "Please enter a name.") }
        if !VirtualPrinter.isValidQueueName(draft.queueName) { return String(localized: "The queue name may only contain A–Z, 0–9, _ and -.") }
        if queueConflict { return String(localized: "This queue name is already in use.") }
        if draft.mediaSizes.isEmpty { return String(localized: "Select at least one paper size.") }
        if draft.resolutions.isEmpty { return String(localized: "Select at least one resolution.") }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if isNew {
                    Section {
                        Picker("Template", selection: $template) {
                            Text("None (current values)").tag(PrinterTemplate?.none)
                            ForEach(PrinterTemplate.allCases) { Text($0.label).tag(PrinterTemplate?.some($0)) }
                        }
                        .onChange(of: template) { _, newValue in
                            guard let newValue else { return }
                            let id = draft.id
                            draft = newValue.makePrinter(existingQueues: store.existingQueueNames)
                            draft.id = id
                        }
                    }
                }

                Section("General") {
                    TextField("Name", text: $draft.displayName)
                        .onChange(of: draft.displayName) { _, newValue in
                            if isNew {
                                draft.queueName = VirtualPrinter.queueName(for: newValue, existing: store.existingQueueNames)
                            }
                        }
                    TextField("Make & model", text: $draft.makeAndModel)
                    TextField("Location", text: $draft.location)
                    TextField("Queue (CUPS)", text: $draft.queueName)
                        .font(.body.monospaced())
                        .disabled(isRegistered)
                        .help(isRegistered ? String(localized: "Remove the printer from macOS first to change this.") : String(localized: "Internal name of the printer queue in macOS"))
                }

                Section {
                    ForEach(MediaSize.Category.allCases.filter { $0 != .custom }, id: \.self) { category in
                        DisclosureGroup {
                            ForEach(MediaCatalog.all.filter { $0.category == category }) { size in
                                Toggle(isOn: mediaBinding(size)) {
                                    HStack {
                                        Text(size.displayName)
                                        Spacer()
                                        Text(size.dimensionText).foregroundStyle(.secondary).font(.caption)
                                    }
                                }
                            }
                        } label: {
                            HStack {
                                Text(category.label)
                                Spacer()
                                let n = draft.mediaSizes.filter { $0.category == category }.count
                                if n > 0 { Text("\(n) selected").foregroundStyle(.secondary).font(.caption) }
                            }
                        }
                    }
                    ForEach(draft.mediaSizes.filter { $0.category == .custom }) { size in
                        HStack {
                            Text(size.displayName)
                            Spacer()
                            Button(role: .destructive) {
                                draft.mediaSizes.removeAll { $0.pwgName == size.pwgName }
                                fixDefaultMedia()
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Remove")
                        }
                    }
                    HStack {
                        Text("Custom size")
                        Spacer()
                        TextField("Width", text: $customWidth).frame(width: 60)
                        Text(verbatim: "×")
                        TextField("Height", text: $customHeight).frame(width: 60)
                        Text(verbatim: "mm")
                        Button("Add", action: addCustomSize)
                            .disabled(parsedCustom == nil)
                    }
                    Picker("Default size", selection: $draft.defaultMedia) {
                        ForEach(draft.mediaSizes) { Text($0.fullDescription).tag($0.pwgName) }
                    }
                } header: {
                    Text("Paper Sizes")
                }

                Section("Capabilities") {
                    Toggle("Color printing", isOn: $draft.colorSupported)
                    Toggle("Two-sided printing (duplex)", isOn: $draft.duplexSupported)
                    LabeledContent("Resolutions") {
                        HStack {
                            ForEach([203, 300, 600, 1200], id: \.self) { dpi in
                                Toggle(isOn: resolutionBinding(dpi)) { Text(verbatim: "\(dpi)") }
                                    .toggleStyle(.button)
                            }
                            Text(verbatim: "dpi").foregroundStyle(.secondary)
                        }
                    }
                    Picker("Default resolution", selection: $draft.defaultResolution) {
                        ForEach(draft.resolutions.sorted(), id: \.self) { Text(verbatim: "\($0) dpi").tag($0) }
                    }
                    LabeledContent("Hardware margin") {
                        HStack {
                            TextField("", value: marginMM, format: .number.precision(.fractionLength(0 ... 2)))
                                .frame(width: 60)
                            Text(verbatim: "mm").foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Supports borderless printing", isOn: $draft.borderlessSupported)
                }

                Section("Paper Sources") {
                    ForEach(IPPLabels.mediaSourceKeys, id: \.self) { key in
                        Toggle(isOn: listBinding(\.mediaSources, key)) {
                            Text(IPPLabels.mediaSource(key)) + Text(verbatim: "  \(key)").font(.caption.monospaced()).foregroundColor(.secondary)
                        }
                    }
                }

                Section("Paper Types") {
                    ForEach(IPPLabels.mediaTypeKeys, id: \.self) { key in
                        Toggle(isOn: listBinding(\.mediaTypes, key)) {
                            Text(IPPLabels.mediaType(key)) + Text(verbatim: "  \(key)").font(.caption.monospaced()).foregroundColor(.secondary)
                        }
                    }
                }

                Section {
                    LabeledContent("Processing time") {
                        HStack {
                            Slider(value: $draft.processingSeconds, in: 0 ... 60, step: 1)
                                .frame(width: 180)
                            Text(verbatim: "\(Int(draft.processingSeconds)) s").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                    Picker("State", selection: $draft.simulatedState) {
                        ForEach(SimulatedState.allCases) { Text($0.label).tag($0) }
                    }
                    LabeledContent("Toner level") {
                        HStack {
                            Slider(value: Binding(get: { Double(draft.tonerLevel) }, set: { draft.tonerLevel = Int($0) }), in: 0 ... 100, step: 5)
                                .frame(width: 180)
                            Text(verbatim: "\(draft.tonerLevel) %").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                } header: {
                    Text("Simulation")
                } footer: {
                    Text("During the processing time the printer reports the job as “printing”. Error states hold jobs until the state is back to “Ready”.")
                        .foregroundStyle(.secondary)
                }

                if isRegistered {
                    Section {
                        Label("Changes to paper sizes, color, duplex or sources show up in macOS only after “Update in macOS”.",
                              systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if let validationMessage {
                    Label(validationMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? String(localized: "Create") : String(localized: "Save")) {
                    var p = draft
                    p.displayName = p.displayName.trimmingCharacters(in: .whitespaces)
                    onSave(p)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(validationMessage != nil)
            }
            .padding(12)
        }
        .frame(minWidth: 580, idealWidth: 620, minHeight: 640, idealHeight: 760)
    }

    // MARK: - Bindings

    private var marginMM: Binding<Double> {
        Binding(get: { Double(draft.margin) / 100 }, set: { draft.margin = max(0, Int(($0 * 100).rounded())) })
    }

    private func mediaBinding(_ size: MediaSize) -> Binding<Bool> {
        Binding(get: {
            draft.mediaSizes.contains { $0.pwgName == size.pwgName }
        }, set: { on in
            if on {
                if !draft.mediaSizes.contains(where: { $0.pwgName == size.pwgName }) { draft.mediaSizes.append(size) }
            } else {
                draft.mediaSizes.removeAll { $0.pwgName == size.pwgName }
            }
            fixDefaultMedia()
        })
    }

    private func resolutionBinding(_ dpi: Int) -> Binding<Bool> {
        Binding(get: { draft.resolutions.contains(dpi) }, set: { on in
            if on { draft.resolutions = Array(Set(draft.resolutions + [dpi])).sorted() } else { draft.resolutions.removeAll { $0 == dpi } }
            if !draft.resolutions.contains(draft.defaultResolution), let first = draft.resolutions.first {
                draft.defaultResolution = first
            }
        })
    }

    private func listBinding(_ keyPath: WritableKeyPath<VirtualPrinter, [String]>, _ key: String) -> Binding<Bool> {
        Binding(get: { draft[keyPath: keyPath].contains(key) }, set: { on in
            if on { if !draft[keyPath: keyPath].contains(key) { draft[keyPath: keyPath].append(key) } }
            else { draft[keyPath: keyPath].removeAll { $0 == key } }
        })
    }

    private func fixDefaultMedia() {
        if !draft.mediaSizes.contains(where: { $0.pwgName == draft.defaultMedia }) {
            draft.defaultMedia = draft.mediaSizes.first?.pwgName ?? ""
        }
    }

    private var parsedCustom: (Double, Double)? {
        func parse(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }
        guard let w = parse(customWidth), let h = parse(customHeight), (10 ... 2000).contains(w), (10 ... 5000).contains(h) else { return nil }
        return (w, h)
    }

    private func addCustomSize() {
        guard let (w, h) = parsedCustom else { return }
        let size = MediaCatalog.custom(widthMM: w, heightMM: h)
        if !draft.mediaSizes.contains(where: { $0.pwgName == size.pwgName }) { draft.mediaSizes.append(size) }
        fixDefaultMedia()
        customWidth = ""
        customHeight = ""
    }
}
