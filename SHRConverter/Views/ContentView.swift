import SwiftUI
import UniformTypeIdentifiers
import AppKit
import AVFoundation
import CoreMedia
import VideoToolbox

// MARK: - Content View

struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @State private var imageItems: [ImageItem] = []
    @State private var selectedImage: ImageItem?
    @State private var selectedImages: Set<UUID> = []
    @State private var statusMessage: String = "Drag files/folders or open files to start."
    @State private var isProcessing = false
    @State private var progressString = ""
    /// Set while files are being read, so the user can stop a long folder scan
    @State private var runningImport: ImportCancellation?
    @State private var showBrowser = true
    @State private var zoomScale: CGFloat = -1.0  // -1 means "fit to window"
    @State private var filterFormat: String = "All"
    @State private var showCatalogBrowser = false
    @State private var currentCatalog: DiskCatalog? = nil
    @State private var pendingCatalogs: [DiskCatalog] = []  // further disk images waiting for the browser
    @State private var cropMode = false
    @State private var cropStart: CGPoint?  // in image pixels, so zooming does not move the selection
    @State private var cropEnd: CGPoint?
    /// One picture as it was before a user action
    struct UndoEntry {
        let item: ImageItem
        let history: ImageHistory?
    }
    /// The clean copy and the edits of every changed picture; pictures without an entry are as decoded
    @State private var imageHistory: [UUID: ImageHistory] = [:]
    /// The palette color being dragged in the color panel, so one drag is one undo step
    @State private var lastColorEdit: (itemID: UUID, paletteIndex: Int, colorIndex: Int, time: Date)?
    /// Each element is one user action; a batch transform is a single step holding one entry per image
    @State private var undoStack: [[UndoEntry]] = []
    private let maxUndoSteps = 10

    // New UI state
    @State private var showExportSheet = false
    @State private var showScreensaverSheet = false
    @State private var showMovieSheet = false
    @State private var currentScanline: Int? = 100
    @State private var removedCount = 0
    @State private var exportedCount = 0
    @State private var showOriginal = false

    // Adjustments state
    @State private var showAdjustments = false
    @State private var currentAdjustments = ImageAdjustments()
    @State private var previewAdjustments: ImageAdjustments?
    @State private var displayCache = DisplayImageCache()
    /// Keyboard focus for the main window, so arrow keys / Home / End / Delete reach it
    @FocusState private var keyboardFocused: Bool
    @State private var thumbnailSize: CGFloat = 80
    
    // The image to display (handles Before/After toggle and adjustments preview).
    // SwiftUI evaluates this on every view update, so the expensive variants are cached
    // until the selected image, the toggle or the slider values actually change.
    var displayImage: NSImage? {
        guard let selected = selectedImage else { return nil }

        let needsOriginal = showOriginal && selected.originalData != nil
        let adjustments = (previewAdjustments?.isIdentity == false) ? previewAdjustments : nil
        guard needsOriginal || adjustments != nil else {
            return selected.image  // the current (possibly modified) image, nothing to compute
        }

        let key = DisplayImageCache.Key(itemID: selected.id, source: ObjectIdentifier(selected.image),
                                        showOriginal: needsOriginal, adjustments: needsOriginal ? nil : adjustments)
        if displayCache.key == key, let cached = displayCache.image {
            return cached
        }

        let computed = needsOriginal ? originalImage(for: selected)
                                     : selected.image.adjustedImage(brightness: adjustments!.brightness, contrast: adjustments!.contrast)
        displayCache.key = key
        displayCache.image = computed
        return computed ?? selected.image
    }

    /// The picture as it was first decoded, without palette edits or transforms
    private func originalImage(for selected: ImageItem) -> NSImage? {
        imageHistory[selected.id]?.original ?? selected.image
    }

    var filteredImages: [ImageItem] {
        if filterFormat == "All" { return imageItems }
        return imageItems.filter { $0.type.platformCategory == filterFormat }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Main Toolbar
            MainToolbarView(
                zoomScale: $zoomScale,
                cropMode: $cropMode,
                canUndo: !undoStack.isEmpty,
                hasImage: selectedImage != nil,
                hasModification: selectedImage?.hasAnyModification == true && selectedImage?.originalData != nil,
                hasSelection: !selectedImages.isEmpty,
                hasImages: !imageItems.isEmpty,
                onImport: { openFiles() },
                onExport: { showExportSheet = true },
                onScreensaver: { showScreensaverSheet = true },
                onMovie: { showMovieSheet = true },
                onUndo: { undoLastAction() },
                onRotateLeft: { transformImages(transform: .rotateLeft) },
                onRotateRight: { transformImages(transform: .rotateRight) },
                onFlipHorizontal: { transformImages(transform: .flipHorizontal) },
                onFlipVertical: { transformImages(transform: .flipVertical) },
                onInvert: { transformImages(transform: .invert) },
                onCopy: { copyImageToClipboard() },
                onCompare: { showOriginal.toggle() },
                showOriginal: $showOriginal,
                showAdjustments: $showAdjustments,
                adjustments: $currentAdjustments,
                onAdjustmentsApply: { applyAdjustments() },
                onAdjustmentsReset: { resetAdjustmentsPreview() },
                onAdjustmentsPreview: { adjustments in previewAdjustments = adjustments },
                currentImage: selectedImage?.image
            )

            Divider()

            // Main content area
            HSplitView {
                if showBrowser {
                    browserPanel.frame(minWidth: 250, idealWidth: 300)
                }
                previewPanel.frame(minWidth: 500)
            }

            Divider()

            // Info Bar
            InfoBarView(
                selectedImage: selectedImage,
                currentScanline: $currentScanline,
                onColorEdit: { paletteIndex, colorIndex, newColor in
                    handleColorEdit(paletteIndex: paletteIndex, colorIndex: colorIndex, newColor: newColor)
                },
                onResetPalette: {
                    resetPaletteModification()
                },
                onPalettesReplace: { palettes in
                    handlePalettesReplace(palettes)
                }
            )

            Divider()

            // Status Bar
            StatusBarView(
                importedCount: imageItems.count,
                selectedCount: selectedImages.count,
                removedCount: removedCount,
                exportedCount: exportedCount,
                message: statusMessage
            )
        }
        .sheet(isPresented: $showCatalogBrowser) {
            if let catalog = currentCatalog {
                DiskCatalogBrowserView(catalog: catalog, onImport: { selectedEntries in importCatalogEntries(selectedEntries); showCatalogBrowser = false }, onCancel: { showCatalogBrowser = false })
            }
        }
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(
                isPresented: $showExportSheet,
                selectedCount: selectedImages.isEmpty ? (selectedImage != nil ? 1 : imageItems.count) : selectedImages.count,
                onExport: { formats, scale in
                    performBatchExport(formats: formats, scale: scale)
                }
            )
        }
        .sheet(isPresented: $showScreensaverSheet) {
            ScreensaverExportSheet(
                isPresented: $showScreensaverSheet,
                selectedCount: selectedImages.isEmpty ? (selectedImage != nil ? 1 : imageItems.count) : selectedImages.count,
                onExport: { name, scale, openSettings in
                    exportAsScreensaver(name: name, scale: scale, openSettings: openSettings)
                }
            )
        }
        .sheet(isPresented: $showMovieSheet) {
            MovieExportSheet(
                isPresented: $showMovieSheet,
                selectedCount: selectedImages.isEmpty ? (selectedImage != nil ? 1 : imageItems.count) : selectedImages.count,
                onExport: { settings in
                    exportAsMovie(settings: settings)
                }
            )
        }
        .focusable()
        .focusEffectDisabled()
        .focused($keyboardFocused)
        // The Mac's Delete (backspace) key sends U+007F, not the U+0008 of KeyEquivalent.delete
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .home, .end, .delete, .deleteForward, Self.backspaceKey]) { press in
            handleKeyPress(press.key) ? .handled : .ignored
        }
        // Edit > Select All owns Cmd+A in AppKit's menu, and in this window its action finds
        // nothing to select, so the browser takes the key itself
        .onKeyPress(KeyEquivalent("a"), phases: .down) { press in
            guard press.modifiers == .command, !isAnySheetShowing else { return .ignored }
            perform(.selectAll)
            return .handled
        }
        .onAppear {
            keyboardFocused = true
            syncMenuState()
        }
        .onChange(of: appState.pendingCommand) { _, command in
            guard let command = command else { return }
            appState.pendingCommand = nil
            perform(command)
        }
        .onChange(of: imageItems.count) { _, _ in syncMenuState() }
        .onChange(of: selectedImage?.id) { _, _ in syncMenuState() }
        .onChange(of: isAnySheetShowing) { _, showing in
            // Take the keyboard back when a sheet closes
            if !showing { keyboardFocused = true }
        }
        .onChange(of: appState.undoTrigger) { oldValue, newValue in
            undoLastAction()
        }
        .onChange(of: showAdjustments) { _, isShowing in
            // Closing the popover without Apply or Reset must not leave the preview on screen
            if !isShowing {
                previewAdjustments = nil
                currentAdjustments = ImageAdjustments()
            }
        }
        .onChange(of: filterFormat) { _, _ in
            // Keep the selection to what is visible, so Delete/Export never touch hidden images
            let visible = Set(filteredImages.map { $0.id })
            selectedImages.formIntersection(visible)
        }
        .onChange(of: showCatalogBrowser) { _, isShowing in
            // When one disk's browser closes, show the next disk that was loaded in the same batch
            if !isShowing && !pendingCatalogs.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    guard !showCatalogBrowser, !pendingCatalogs.isEmpty else { return }
                    currentCatalog = pendingCatalogs.removeFirst()
                    showCatalogBrowser = true
                }
            }
        }
        .onChange(of: appState.openFolderRequest) { oldValue, newValue in
            if let folder = newValue {
                processFilesAndFolders(urls: [folder])
                appState.openFolderRequest = nil
            }
        }
    }
    
    var browserPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Image Browser").font(.headline)
                Spacer()
                let allVisibleSelected = !filteredImages.isEmpty && selectedImages.count == filteredImages.count
                Button(action: { if allVisibleSelected { selectedImages.removeAll() } else { selectedImages = Set(filteredImages.map { $0.id }) } }) {
                    Image(systemName: allVisibleSelected ? "checkmark.square.fill" : "square")
                }.help(allVisibleSelected ? "Deselect All" : "Select All")
                Button(action: { deleteSelectedImages() }) { Image(systemName: "trash") }.help(selectedImages.isEmpty ? "Delete current image" : "Delete \(selectedImages.count) selected image(s)")
            }
            HStack {
                Text("Filter:").font(.caption)
                Picker("", selection: $filterFormat) {
                    Text("All").tag("All"); Text("Apple II").tag("Apple II"); Text("C64").tag("C64"); Text("Amiga").tag("Amiga")
                    Text("Atari ST").tag("Atari ST"); Text("ZX Spectrum").tag("ZX Spectrum"); Text("Amstrad CPC").tag("CPC")
                    Text("Atari 8-bit").tag("Atari 8-bit"); Text("BBC Micro").tag("BBC Micro"); Text("MSX").tag("MSX")
                    Text("Plus/4").tag("Plus/4"); Text("VIC-20").tag("VIC-20"); Text("TRS-80 / CoCo").tag("TRS-80")
                    Text("PC (PCX/BMP)").tag("PC"); Text("Mac").tag("Mac"); Text("Modern (PNG/JPG)").tag("Modern")
                }.labelsHidden()
                Spacer()
            }
            Divider()
            ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbnailSize + 40), spacing: 10)], spacing: 10) {
                    ForEach(filteredImages) { item in
                        ImageThumbnailView(item: item, isSelected: selectedImage?.id == item.id, isChecked: selectedImages.contains(item.id), thumbnailSize: thumbnailSize,
                            onSelect: { selectedImage = item; keyboardFocused = true },
                            onToggleCheck: { if selectedImages.contains(item.id) { selectedImages.remove(item.id) } else { selectedImages.insert(item.id) } })
                            .id(item.id)
                    }
                }.padding(.horizontal, 5)
            }
            .onChange(of: selectedImage?.id) { _, newID in
                // Keep the current image visible when stepping through with the keyboard
                if let newID = newID { scrollProxy.scrollTo(newID) }
            }
            .overlay {
                // Empty-state hint; it ignores clicks so drops still reach the list
                if imageItems.isEmpty {
                    // Import panel like BitPast's: icon, text and an Open button
                    VStack(spacing: 16) {
                        Group {
                            Image(systemName: "photo.stack")
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 64, height: 64)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundColor(Color(NSColor.tertiaryLabelColor))
                            Text("Drag Images Here")
                                .font(.title3)
                                .fontWeight(.medium)
                                .foregroundColor(.secondary)
                            Text("or")
                                .font(.subheadline)
                                .foregroundColor(Color(NSColor.tertiaryLabelColor))
                        }
                        .allowsHitTesting(false)
                        Button(action: { openFiles() }) {
                            Label("Open Images…", systemImage: "folder")
                                .padding(.horizontal, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                    .padding()
                } else if filteredImages.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 32))
                        Text("No pictures for this filter")
                            .font(.callout)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundColor(.secondary)
                    .padding(24)
                    .allowsHitTesting(false)
                }
            }
            }
            .onDrop(of: [.fileURL, .url, .data, .png, .jpeg, .gif, .bmp, .tiff, .pcx, .shr, .pic, .pnt, .twoimg, .dsk, .hdv, .do_disk, .po, .bbc, .adf, .st, .atr, .ssd, .dsd], isTargeted: nil) { providers in loadDroppedFiles(providers); return true }

            Divider()

            // Thumbnail size slider
            HStack(spacing: 8) {
                Image(systemName: "photo")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Slider(value: $thumbnailSize, in: 50...150, step: 10)
                    .frame(maxWidth: 120)
                Image(systemName: "photo.fill")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.top, 4)
        }.padding(8).background(Color(NSColor.controlBackgroundColor))
    }
    
    var previewPanel: some View {
        VStack(spacing: 8) {
            // Crop mode controls (only shown when in crop mode with selection)
            if cropMode && cropStart != nil && cropEnd != nil {
                HStack(spacing: 8) {
                    Spacer()
                    Button(action: { copySelectedArea() }) {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .help("Copy selected area")

                    Button(action: { cropToSelection() }) {
                        Label("Apply Crop", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Crop to selection")

                    Button(action: { clearSelection() }) {
                        Label("Clear", systemImage: "xmark")
                    }
                    .help("Clear selection")
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(NSColor.controlBackgroundColor))
            }

            ZStack {
                Color(NSColor.controlBackgroundColor)
                
                if let selectedImg = selectedImage, let imageToShow = displayImage {
                    GeometryReader { geometry in
                        let fitScale = min(
                            (geometry.size.width - 16) / CGFloat(imageToShow.size.width),
                            (geometry.size.height - 16) / CGFloat(imageToShow.size.height)
                        )
                        let effectiveScale = zoomScale < 0 ? max(1.0, fitScale) : zoomScale

                        ScrollView([.horizontal, .vertical], showsIndicators: true) {
                            ZStack {
                                Image(nsImage: imageToShow)
                                    .resizable()
                                    .interpolation(.none)
                                    .frame(width: CGFloat(imageToShow.size.width) * effectiveScale, height: CGFloat(imageToShow.size.height) * effectiveScale)

                                // Crop overlay
                                if cropMode {
                                    CropOverlayView(
                                        imageSize: imageToShow.size,
                                        imageScale: effectiveScale,
                                        cropStart: $cropStart,
                                        cropEnd: $cropEnd
                                    )
                                    .frame(width: CGFloat(imageToShow.size.width) * effectiveScale, height: CGFloat(imageToShow.size.height) * effectiveScale)
                                }

                                // Scanline tracking overlay for multi-palette images
                                if !cropMode, let paletteInfo = selectedImg.activePalette, paletteInfo.paletteCount > 1 {
                                    ScanlineTrackingOverlay(
                                        imageSize: imageToShow.size,
                                        imageScale: effectiveScale,
                                        paletteCount: paletteInfo.paletteCount,
                                        currentScanline: $currentScanline
                                    )
                                    .frame(width: CGFloat(imageToShow.size.width) * effectiveScale, height: CGFloat(imageToShow.size.height) * effectiveScale)
                                }
                            }
                            .gesture(
                                cropMode ?
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        handleCropDrag(value: value, imageSize: imageToShow.size, scale: effectiveScale)
                                    }
                                    .onEnded { _ in
                                        // Validate selection size
                                        if let start = cropStart, let end = cropEnd {
                                            let width = abs(end.x - start.x) * effectiveScale
                                            let height = abs(end.y - start.y) * effectiveScale
                                            if width < 5 || height < 5 {
                                                clearSelection()
                                            }
                                        }
                                    }
                                : nil
                            )
                            .onHover { hovering in
                                if cropMode {
                                    if hovering {
                                        NSCursor.crosshair.push()
                                    } else {
                                        NSCursor.pop()
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(cropMode ? Color.black.opacity(0.3) : Color.clear)
                    }.padding(8)
                } else if imageItems.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.stack").font(.system(size: 48)).foregroundColor(.secondary)
                        Text("Retro Graphics Converter").font(.headline)
                        Text("Supports Apple II (including disk images: 2IMG, DSK, HDV), Amiga IFF, Atari ST, C64, ZX Spectrum, Amstrad CPC, PCX, BMP, MacPaint, plus modern formats.").multilineTextAlignment(.center).font(.caption).foregroundColor(.secondary).padding(.horizontal, 20)
                        Text("Drag & drop files/folders or click 'Open Files...'").font(.caption).foregroundColor(.secondary)
                    }.padding()
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "hand.tap").font(.system(size: 48)).foregroundColor(.secondary)
                        Text("Select an image from the browser").font(.headline).foregroundColor(.secondary)
                    }
                }
                
                if isProcessing {
                    VStack(spacing: 10) { ProgressView().controlSize(.large); Text(progressString).font(.caption).padding(.top, 10)
                        if let runningImport {
                            Button("Stop") { runningImport.cancel() }.keyboardShortcut(.cancelAction)
                        }
                    }
                        .padding().background(Color(NSColor.windowBackgroundColor).opacity(0.9)).cornerRadius(10)
                }
            }
            .frame(maxHeight: .infinity)
            .onDrop(of: [.fileURL, .url, .data, .png, .jpeg, .gif, .bmp, .tiff, .pcx, .shr, .pic, .pnt, .twoimg, .dsk, .hdv, .do_disk, .po, .bbc, .adf, .st, .atr, .ssd, .dsd], isTargeted: nil) { providers in loadDroppedFiles(providers); return true }

            // Bottom quick actions bar (only show when processing)
            if isProcessing {
                HStack(spacing: 12) {
                    Spacer()
                    ProgressView()
                        .controlSize(.small)
                    Text(progressString)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
        }
        .padding(4)
        // A selection belongs to the picture it was drawn on
        .onChange(of: selectedImage?.id) { _, _ in clearSelection() }
        .onChange(of: selectedImage?.image.size) { _, _ in clearSelection() }
        // Crop works on the current picture, so it must not be drawn on the original
        .onChange(of: cropMode) { _, isOn in
            clearSelection()
            if isOn { showOriginal = false }
        }
        .onChange(of: showOriginal) { _, isOn in
            if isOn { cropMode = false }
        }
    }

    // MARK: - Keyboard and Menu Commands

    private var isAnySheetShowing: Bool {
        showExportSheet || showScreensaverSheet || showMovieSheet || showCatalogBrowser || appState.showHelp
    }

    private func syncMenuState() {
        appState.hasImages = !imageItems.isEmpty
        appState.hasCurrentImage = selectedImage != nil
    }

    /// Menu bar commands (Cmd+O, Cmd+E, Cmd+A, Cmd+Delete, Cmd +/-/0)
    private func perform(_ command: MenuCommand) {
        guard !isAnySheetShowing, !isProcessing || command == .zoomIn || command == .zoomOut || command == .zoomToFit else { return }

        switch command {
        case .importFiles:
            openFiles()
        case .export:
            if !imageItems.isEmpty { showExportSheet = true }
        case .selectAll:
            selectedImages = Set(filteredImages.map { $0.id })
        case .removeSelected:
            deleteSelectedImages()
        case .zoomIn:
            guard selectedImage != nil else { return }
            if zoomScale < 0 { zoomScale = 1.0 }
            zoomScale = min(8.0, zoomScale + 0.25)
        case .zoomOut:
            guard selectedImage != nil else { return }
            if zoomScale < 0 { zoomScale = 1.0 }
            zoomScale = max(0.25, zoomScale - 0.25)
        case .zoomToFit:
            zoomScale = -1.0
        }
    }

    private static let backspaceKey = KeyEquivalent("\u{7F}")

    /// Unmodified keys in the main window: arrows / Home / End move through the browser, Delete removes
    private func handleKeyPress(_ key: KeyEquivalent) -> Bool {
        guard !isAnySheetShowing, !isProcessing else { return false }

        switch key {
        case .upArrow, .leftArrow:
            return selectImage(offset: -1)
        case .downArrow, .rightArrow:
            return selectImage(offset: 1)
        case .home:
            guard let first = filteredImages.first else { return false }
            selectedImage = first
            return true
        case .end:
            guard let last = filteredImages.last else { return false }
            selectedImage = last
            return true
        case .delete, .deleteForward, Self.backspaceKey:
            guard selectedImage != nil || !selectedImages.isEmpty else { return false }
            deleteSelectedImages()
            return true
        default:
            return false
        }
    }

    /// Moves the current image by `offset` positions within the visible (filtered) list
    private func selectImage(offset: Int) -> Bool {
        let visible = filteredImages
        guard !visible.isEmpty else { return false }

        guard let current = selectedImage, let index = visible.firstIndex(where: { $0.id == current.id }) else {
            selectedImage = offset > 0 ? visible.first : visible.last
            return true
        }
        let newIndex = min(max(index + offset, 0), visible.count - 1)
        if newIndex != index { selectedImage = visible[newIndex] }
        return true
    }

    // MARK: - Palette Handling

    func handleColorEdit(paletteIndex: Int, colorIndex: Int, newColor: NSColor) {
        guard let item = selectedImage, let originalPalette = item.paletteInfo else { return }

        var editedPalette = item.modifiedPalette ?? originalPalette
        editedPalette.updateColor(paletteIndex: paletteIndex, colorIndex: colorIndex, newColor: PaletteColor(nsColor: newColor))

        // The color panel reports every step of a drag; together they are one undo step
        let now = Date()
        let continuesDrag = lastColorEdit.map {
            $0.itemID == item.id && $0.paletteIndex == paletteIndex && $0.colorIndex == colorIndex && now.timeIntervalSince($0.time) < 1
        } ?? false
        if applyEditedPalette(editedPalette, successMessage: "Color \(colorIndex) modified - live preview",
                              unusedMessage: "Color \(colorIndex) is not used in this image", isNewStep: !continuesDrag) {
            lastColorEdit = (item.id, paletteIndex, colorIndex, now)
        }
    }

    /// Replaces all palettes at once and redraws once (palette paste and the editor's Reset button)
    func handlePalettesReplace(_ palettes: [[PaletteColor]]) {
        guard let item = selectedImage, let originalPalette = item.paletteInfo else { return }
        guard palettes.count == originalPalette.palettes.count else { return }

        if palettes == originalPalette.palettes {
            // Back to the file's own colors: this is a full reset, not a modification
            if item.modifiedPalette != nil { resetPaletteModification() }
            return
        }

        var editedPalette = item.modifiedPalette ?? originalPalette
        editedPalette.palettes = palettes
        applyEditedPalette(editedPalette, successMessage: "Palette updated - live preview",
                           unusedMessage: "None of the changed colors are used in this image")
    }

    /// Redraws the selected image with an edited palette and stores the palette if that worked
    @discardableResult
    private func applyEditedPalette(_ editedPalette: PaletteInfo, successMessage: String, unusedMessage: String, isNewStep: Bool = true) -> Bool {
        guard var item = selectedImage, item.paletteInfo != nil, item.originalData != nil else { return false }

        guard let redrawn = redraw(item, with: editedPalette) else {
            statusMessage = "Palette editing is not available for this image"
            return false
        }

        if isNewStep { pushUndoStep([undoEntry(for: item)]) }
        if imageHistory[item.id] == nil { imageHistory[item.id] = ImageHistory(original: item.image) }

        item.image = redrawn.image
        item.modifiedPalette = editedPalette
        statusMessage = redrawn.changedPixels == 0 ? unusedMessage : successMessage

        if let index = imageItems.firstIndex(where: { $0.id == item.id }) {
            imageItems[index] = item
            selectedImage = imageItems[index]
        }
        return true
    }

    /// Draws a picture from its clean copy with the given palette, then repeats its crop, rotations
    /// and other edits. `changedPixels` is only known for platforms that are recolored.
    private func redraw(_ item: ImageItem, with palette: PaletteInfo) -> (image: NSImage, changedPixels: Int?)? {
        guard let data = item.originalData, let originalPalette = item.paletteInfo else { return nil }
        let history = imageHistory[item.id]

        var image: NSImage
        var changedPixels: Int?
        if let rendered = PaletteRenderer.rerenderWithPalette(data: data, type: item.type, palette: palette) {
            // Platforms with a dedicated renderer: redraw from the original file data
            image = rendered
        } else if palette.palettes.count == 1,
                  let recolored = PaletteRenderer.remapColors(in: history?.original ?? item.image, from: originalPalette.primaryPalette, to: palette.primaryPalette) {
            // Other single-palette platforms: recolor the clean copy
            image = recolored.image
            changedPixels = recolored.changedPixels
        } else {
            return nil
        }

        for edit in history?.edits ?? [] {
            guard let edited = apply(edit, to: image) else { return nil }
            image = edited
        }
        return (image, changedPixels)
    }

    private func apply(_ edit: ImageEdit, to image: NSImage) -> NSImage? {
        switch edit {
        case .transform(.rotateLeft): return rotateImage(image, clockwise: false)
        case .transform(.rotateRight): return rotateImage(image, clockwise: true)
        case .transform(.flipHorizontal): return flipImage(image, horizontal: true)
        case .transform(.flipVertical): return flipImage(image, horizontal: false)
        case .transform(.invert): return invertImage(image)
        case .crop(let rect): return cropImage(image, to: rect)
        case .adjust(let brightness, let contrast): return image.adjustedImage(brightness: brightness, contrast: contrast)
        }
    }

    /// Applies an edit to a picture in the list and remembers it, so palette edits can repeat it.
    /// The caller pushes the undo step. Returns false if the picture could not be changed.
    private func commit(_ edit: ImageEdit, to item: ImageItem) -> Bool {
        guard let index = imageItems.firstIndex(where: { $0.id == item.id }),
              let newImage = apply(edit, to: item.image) else { return false }

        var history = imageHistory[item.id] ?? ImageHistory(original: item.image)
        history.edits.append(edit)
        imageHistory[item.id] = history

        imageItems[index].image = newImage
        imageItems[index].hasImageModification = true
        if selectedImage?.id == item.id { selectedImage = imageItems[index] }
        return true
    }

    /// Back to the file's own colors; crop, rotation and other edits stay
    func resetPaletteModification() {
        guard var item = selectedImage, let originalPalette = item.paletteInfo else { return }
        guard let redrawn = redraw(item, with: originalPalette) else {
            statusMessage = "The palette could not be reset"
            return
        }

        pushUndoStep([undoEntry(for: item)])
        item.image = redrawn.image
        item.modifiedPalette = nil

        if let index = imageItems.firstIndex(where: { $0.id == item.id }) {
            imageItems[index] = item
            selectedImage = imageItems[index]
        }

        statusMessage = "Palette reset to original"
    }

    // MARK: - Batch Export

    func performBatchExport(formats: Set<ExportFormat>, scale: Int) {
        var itemsToExport: [ImageItem] = []

        if !selectedImages.isEmpty {
            itemsToExport = imageItems.filter { selectedImages.contains($0.id) }
        } else if let current = selectedImage {
            itemsToExport = [current]
        } else {
            itemsToExport = imageItems
        }

        guard !itemsToExport.isEmpty, !formats.isEmpty else { return }

        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.allowsMultipleSelection = false
        openPanel.canCreateDirectories = true
        openPanel.prompt = "Save"

        if openPanel.runModal() == .OK, let outputFolderURL = openPanel.url {
            isProcessing = true

            DispatchQueue.global(qos: .userInitiated).async {
                var totalExported = 0
                var missingOriginal = 0
                var failures: [String] = []
                var usedNames = Set<String>()

                for format in formats {
                    for (index, item) in itemsToExport.enumerated() {
                        DispatchQueue.main.async {
                            self.progressString = "Exporting \(index + 1)/\(itemsToExport.count) as \(format.rawValue)"
                        }

                        if format == .original && item.originalData == nil {
                            missingOriginal += 1
                            continue
                        }

                        let fileExtension = format == .original ? item.originalFileExtension : format.fileExtension
                        let baseName = item.url.deletingPathExtension().lastPathComponent
                        let outputURL = Self.unusedFileURL(in: outputFolderURL, baseName: baseName, fileExtension: fileExtension, usedNames: &usedNames)

                        do {
                            try self.saveImage(image: item.image, to: outputURL, format: format, scale: scale, originalData: item.originalData)
                            totalExported += 1
                        } catch {
                            failures.append("\(outputURL.lastPathComponent): \(error.localizedDescription)")
                        }
                    }
                }

                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.exportedCount += totalExported
                    self.statusMessage = "Exported \(totalExported) file(s) to \(outputFolderURL.lastPathComponent)"
                        + (failures.isEmpty ? "" : ", \(failures.count) failed")
                    self.progressString = ""
                    self.showExportFailures(failures)

                    if missingOriginal > 0 {
                        let alert = NSAlert()
                        alert.messageText = "Original data not available"
                        alert.informativeText = "\(missingOriginal) image(s) were loaded without their original file data and could not be exported in the original format. Choose a different export format for them."
                        alert.alertStyle = .warning
                        alert.addButton(withTitle: "OK")
                        alert.runModal()
                    }
                }
            }
        }
    }

    /// Lists the files that could not be written, if there are any
    private func showExportFailures(_ failures: [String]) {
        guard !failures.isEmpty else { return }
        let more = failures.count > 8 ? "\n…and \(failures.count - 8) more" : ""
        showWarning("\(failures.count) image(s) could not be exported", failures.prefix(8).joined(separator: "\n") + more)
    }

    private func showWarning(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    /// Picks a file name that neither exists in the folder nor was used earlier in this export,
    /// so images that share a name (common for files from different disks) do not overwrite each other
    static func unusedFileURL(in folder: URL, baseName: String, fileExtension: String, usedNames: inout Set<String>) -> URL {
        let safeBase = baseName.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var candidate = "\(safeBase).\(fileExtension)"
        var counter = 2
        while usedNames.contains(candidate.lowercased()) || FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path) {
            candidate = "\(safeBase) \(counter).\(fileExtension)"
            counter += 1
        }
        usedNames.insert(candidate.lowercased())
        return folder.appendingPathComponent(candidate)
    }

    // MARK: - Screensaver Export

    func exportAsScreensaver(name: String, scale: Int, openSettings: Bool) {
        // Determine which images to export
        var itemsToExport: [ImageItem] = []

        if !selectedImages.isEmpty {
            itemsToExport = imageItems.filter { selectedImages.contains($0.id) }
        } else if let current = selectedImage {
            itemsToExport = [current]
        } else {
            itemsToExport = imageItems
        }

        guard !itemsToExport.isEmpty else {
            statusMessage = "No images to export"
            return
        }

        // Create the destination folder
        // The name becomes a folder: keep it to a single safe path component
        var folderName = name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while folderName.hasPrefix(".") { folderName.removeFirst() }
        if folderName.isEmpty { folderName = "Retro Graphics" }

        // In the sandbox the home folder is the app's container; ask for the Pictures folder instead
        // (the container's Pictures links to the real one, which the Pictures entitlement opens)
        let picturesRoot = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        let picturesFolder = picturesRoot.resolvingSymlinksInPath()
            .appendingPathComponent("Retro Screensavers")
            .appendingPathComponent(folderName)

        do {
            try FileManager.default.createDirectory(at: picturesFolder, withIntermediateDirectories: true)
        } catch {
            statusMessage = "Failed to create folder: \(error.localizedDescription)"
            return
        }

        isProcessing = true

        DispatchQueue.global(qos: .userInitiated).async {
            var totalExported = 0
            var failures: [String] = []
            var currentNames = Set<String>()

            for (index, item) in itemsToExport.enumerated() {
                DispatchQueue.main.async {
                    self.progressString = "Creating screensaver \(index + 1)/\(itemsToExport.count)"
                }

                let baseName = item.url.deletingPathExtension().lastPathComponent
                // Add index to ensure unique filenames
                let filename = "\(String(format: "%03d", index + 1))_\(baseName).png"
                let outputURL = picturesFolder.appendingPathComponent(filename)
                currentNames.insert(filename)

                do {
                    try self.saveImage(image: item.image, to: outputURL, format: .png, scale: scale)
                    totalExported += 1
                } catch {
                    failures.append("\(filename): \(error.localizedDescription)")
                }
            }

            // Pictures of an earlier export with this name would still be shown
            if totalExported > 0 { Self.trashOldScreensaverImages(in: picturesFolder, keeping: currentNames) }

            DispatchQueue.main.async {
                self.isProcessing = false
                self.exportedCount += totalExported
                self.statusMessage = "Created screensaver '\(folderName)' with \(totalExported) images"
                    + (failures.isEmpty ? "" : ", \(failures.count) failed")
                self.progressString = ""
                self.showExportFailures(failures)

                // Open System Settings if requested
                if openSettings {
                    self.openScreenSaverSettings()
                }

                // Reveal in Finder
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: picturesFolder.path)
            }
        }
    }

    /// Moves numbered pictures ("012_NAME.png") that are not part of the current export to the
    /// Trash. Anything else in the folder was put there by the user and stays.
    static func trashOldScreensaverImages(in folder: URL, keeping current: Set<String>) {
        let keep = Set(current.map { $0.precomposedStringWithCanonicalMapping.lowercased() })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            guard name.range(of: "^[0-9]{3,}_.*\\.png$", options: .regularExpression) != nil,
                  !keep.contains(name.precomposedStringWithCanonicalMapping.lowercased()) else { continue }
            try? FileManager.default.trashItem(at: folder.appendingPathComponent(name), resultingItemURL: nil)
        }
    }

    private func openScreenSaverSettings() {
        // In macOS Sonoma/Sequoia, Screen Saver is part of Wallpaper settings
        // Open using the 'open' command with the correct URL scheme
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["x-apple.systempreferences:com.apple.Wallpaper-Settings.extension"]
        try? process.run()
    }

    // MARK: - Movie Export

    func exportAsMovie(settings: MovieExportSettings) {
        // Determine which images to export
        var itemsToExport: [ImageItem] = []

        if !selectedImages.isEmpty {
            itemsToExport = imageItems.filter { selectedImages.contains($0.id) }
        } else if let current = selectedImage {
            itemsToExport = [current]
        } else {
            itemsToExport = imageItems
        }

        guard itemsToExport.count >= 2 else {
            // Show alert dialog for better visibility
            let alert = NSAlert()
            alert.messageText = "Not Enough Images"
            alert.informativeText = "You need at least 2 images to create a movie slideshow. Currently you have \(itemsToExport.count) image\(itemsToExport.count == 1 ? "" : "s") selected."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
            statusMessage = "Need at least 2 images to create a movie"
            return
        }

        // Show save panel
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = settings.format == .mov ? [UTType.quickTimeMovie] : [UTType.mpeg4Movie]
        savePanel.nameFieldStringValue = "\(settings.name).\(settings.format.rawValue)"
        savePanel.canCreateDirectories = true

        guard savePanel.runModal() == .OK, let outputURL = savePanel.url else { return }

        isProcessing = true
        statusMessage = "Creating movie..."

        DispatchQueue.global(qos: .userInitiated).async {
            // Scale images
            var scaledImages: [CGImage] = []
            var failures: [String] = []
            for item in itemsToExport {
                if let cgImage = item.image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                   let scaled = SHRDecoder.scaleCGImage(cgImage, to: CGSize(width: cgImage.width * settings.scale, height: cgImage.height * settings.scale)) {
                    scaledImages.append(scaled)
                } else {
                    failures.append("\(item.filename): the picture could not be scaled")
                }
            }

            var movieError: String?
            do {
                guard !scaledImages.isEmpty else { throw ExportError("None of the pictures could be scaled.") }
                try self.createVideoFile(images: scaledImages, outputURL: outputURL, settings: settings)
            } catch {
                movieError = error.localizedDescription
            }

            DispatchQueue.main.async {
                self.isProcessing = false
                self.progressString = ""
                if let movieError {
                    self.statusMessage = "Failed to create movie"
                    self.showWarning("The movie could not be created", movieError)
                } else {
                    self.statusMessage = "Movie saved: \(outputURL.lastPathComponent)"
                        + (failures.isEmpty ? "" : ", \(failures.count) image(s) left out")
                    NSWorkspace.shared.selectFile(outputURL.path, inFileViewerRootedAtPath: outputURL.deletingLastPathComponent().path)
                    self.showExportFailures(failures)
                }
            }
        }
    }

    private func createVideoFile(images: [CGImage], outputURL: URL, settings: MovieExportSettings) throws {
        guard !images.isEmpty else { throw ExportError("There are no pictures to export.") }

        // Use target resolution size directly
        let outputSize = settings.resolution.size

        // Write beside the target first, so a failed export leaves an existing movie alone
        let workFolder = (try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: outputURL, create: true))
            ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: workFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workFolder) }
        let workURL = workFolder.appendingPathComponent(outputURL.lastPathComponent)

        // Create asset writer
        let assetWriter = try AVAssetWriter(outputURL: workURL, fileType: settings.format == .mov ? .mov : .mp4)

        // Select codec based on settings
        let codecType: AVVideoCodecType = settings.codec == .hevc ? .hevc : .h264
        var compressionProperties: [String: Any] = [
            AVVideoAverageBitRateKey: 10_000_000  // 10 Mbps
        ]

        // Add codec-specific settings
        if settings.codec == .hevc {
            compressionProperties[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main_AutoLevel
        } else {
            compressionProperties[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: codecType,
            AVVideoWidthKey: Int(outputSize.width),
            AVVideoHeightKey: Int(outputSize.height),
            AVVideoCompressionPropertiesKey: compressionProperties
        ]

        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        let sourceBufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(outputSize.width),
            kCVPixelBufferHeightKey as String: Int(outputSize.height)
        ]

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: sourceBufferAttributes
        )

        assetWriter.add(writerInput)

        guard assetWriter.startWriting() else {
            throw assetWriter.error ?? ExportError("The movie file could not be started.")
        }
        assetWriter.startSession(atSourceTime: .zero)

        // Use 30fps for broad compatibility
        let fps: Int32 = 30
        let framesPerImage = Int(settings.duration * Double(fps))
        let transitionFrameCount = settings.transition != .none ? 15 : 0
        var frameNumber: Int64 = 0

        // Returns false if the writer failed, so we never wait forever on a dead input
        func waitUntilReady() -> Bool {
            while !writerInput.isReadyForMoreMediaData {
                guard assetWriter.status == .writing else { return false }
                Thread.sleep(forTimeInterval: 0.01)
            }
            return true
        }

        // Stops the export and removes the unfinished file; returns the reason
        func abortWriting() -> Error {
            let reason = assetWriter.error ?? ExportError("Frame \(frameNumber + 1) could not be written.")
            assetWriter.cancelWriting()
            return reason
        }

        func append(_ image: CGImage?) throws {
            guard waitUntilReady(), let image,
                  let pixelBuffer = createPixelBufferFromPool(adaptor: adaptor, image: image, size: outputSize),
                  adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: frameNumber, timescale: fps)) else { throw abortWriting() }
            frameNumber += 1
        }

        for (index, image) in images.enumerated() {
            // Write frames for this image's duration
            let holdFrames = max(1, framesPerImage - (index < images.count - 1 ? transitionFrameCount : 0))

            for _ in 0..<holdFrames {
                try append(image)
            }

            // Add transition to next image
            if settings.transition != .none && index < images.count - 1 {
                let nextImage = images[index + 1]
                // Pick a random transition for each image, or use the selected one
                let currentTransition = settings.transition == .random
                    ? TransitionType.randomTransition()
                    : settings.transition

                for t in 1...transitionFrameCount {
                    let progress = CGFloat(t) / CGFloat(transitionFrameCount)
                    try append(renderTransitionFrame(
                        from: image,
                        to: nextImage,
                        progress: progress,
                        transition: currentTransition,
                        size: outputSize
                    ))
                }
            }

            DispatchQueue.main.async {
                self.progressString = "Processing image \(index + 1)/\(images.count)"
            }
        }

        writerInput.markAsFinished()

        let semaphore = DispatchSemaphore(value: 0)
        assetWriter.finishWriting {
            semaphore.signal()
        }
        semaphore.wait()

        guard assetWriter.status == .completed else {
            throw assetWriter.error ?? ExportError("The movie file could not be finished.")
        }
        try Self.moveIntoPlace(workURL, to: outputURL)
    }

    /// Puts a finished file at its target, replacing what is there
    private static func moveIntoPlace(_ source: URL, to target: URL) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: target.path) else {
            try files.moveItem(at: source, to: target)
            return
        }
        do {
            _ = try files.replaceItemAt(target, withItemAt: source)
        } catch {
            // Some volumes cannot swap files; the new one is complete by now, so copy it over
            try files.removeItem(at: target)
            try files.copyItem(at: source, to: target)
        }
    }

    private func createPixelBufferFromPool(adaptor: AVAssetWriterInputPixelBufferAdaptor, image: CGImage, size: CGSize) -> CVPixelBuffer? {
        guard let pool = adaptor.pixelBufferPool else { return nil }

        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        // Fill with black background
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))

        // Calculate centered position with aspect ratio preservation
        let imageSize = CGSize(width: image.width, height: image.height)
        let scale = min(size.width / imageSize.width, size.height / imageSize.height)
        let scaledSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let origin = CGPoint(
            x: (size.width - scaledSize.width) / 2,
            y: (size.height - scaledSize.height) / 2
        )

        context.interpolationQuality = .none  // Nearest neighbor for pixel art
        context.draw(image, in: CGRect(origin: origin, size: scaledSize))

        return buffer
    }

    private func renderTransitionFrame(
        from image1: CGImage,
        to image2: CGImage,
        progress: CGFloat,
        transition: TransitionType,
        size: CGSize
    ) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.interpolationQuality = .none

        // Calculate centered positions for both images
        let image1Size = CGSize(width: image1.width, height: image1.height)
        let scale1 = min(size.width / image1Size.width, size.height / image1Size.height)
        let scaledSize1 = CGSize(width: image1Size.width * scale1, height: image1Size.height * scale1)
        let origin1 = CGPoint(x: (size.width - scaledSize1.width) / 2, y: (size.height - scaledSize1.height) / 2)

        let image2Size = CGSize(width: image2.width, height: image2.height)
        let scale2 = min(size.width / image2Size.width, size.height / image2Size.height)
        let scaledSize2 = CGSize(width: image2Size.width * scale2, height: image2Size.height * scale2)
        let origin2 = CGPoint(x: (size.width - scaledSize2.width) / 2, y: (size.height - scaledSize2.height) / 2)

        // Fades between the two pictures. Their shares are added up, so the brightness stays the same;
        // drawing them over each other would lose up to a quarter of it halfway.
        func blend(_ rect1: CGRect, _ rect2: CGRect) {
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(origin: .zero, size: size))
            context.setAlpha(1 - progress)
            context.draw(image1, in: rect1)
            context.setBlendMode(.plusLighter)
            context.setAlpha(progress)
            context.draw(image2, in: rect2)
        }

        switch transition {
        case .none, .random:
            // .none should not happen, .random is resolved before calling this function
            // Fallback to crossfade
            blend(CGRect(origin: origin1, size: scaledSize1), CGRect(origin: origin2, size: scaledSize2))

        case .crossfade:
            blend(CGRect(origin: origin1, size: scaledSize1), CGRect(origin: origin2, size: scaledSize2))

        case .fadeBlack:
            // First half: fade to black
            // Second half: fade from black to new image
            if progress < 0.5 {
                let fadeOut = 1 - (progress * 2)
                context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
                context.fill(CGRect(origin: .zero, size: size))
                context.setAlpha(fadeOut)
                context.draw(image1, in: CGRect(origin: origin1, size: scaledSize1))
            } else {
                let fadeIn = (progress - 0.5) * 2
                context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
                context.fill(CGRect(origin: .zero, size: size))
                context.setAlpha(fadeIn)
                context.draw(image2, in: CGRect(origin: origin2, size: scaledSize2))
            }

        case .slideLeft:
            let offset = size.width * progress
            context.draw(image1, in: CGRect(x: origin1.x - offset, y: origin1.y, width: scaledSize1.width, height: scaledSize1.height))
            context.draw(image2, in: CGRect(x: origin2.x + size.width - offset, y: origin2.y, width: scaledSize2.width, height: scaledSize2.height))

        case .slideRight:
            let offset = size.width * progress
            context.draw(image1, in: CGRect(x: origin1.x + offset, y: origin1.y, width: scaledSize1.width, height: scaledSize1.height))
            context.draw(image2, in: CGRect(x: origin2.x - size.width + offset, y: origin2.y, width: scaledSize2.width, height: scaledSize2.height))

        case .slideUp:
            let offset = size.height * progress
            context.draw(image1, in: CGRect(x: origin1.x, y: origin1.y + offset, width: scaledSize1.width, height: scaledSize1.height))
            context.draw(image2, in: CGRect(x: origin2.x, y: origin2.y - size.height + offset, width: scaledSize2.width, height: scaledSize2.height))

        case .slideDown:
            let offset = size.height * progress
            context.draw(image1, in: CGRect(x: origin1.x, y: origin1.y - offset, width: scaledSize1.width, height: scaledSize1.height))
            context.draw(image2, in: CGRect(x: origin2.x, y: origin2.y + size.height - offset, width: scaledSize2.width, height: scaledSize2.height))

        case .wipeLeft:
            // Draw new image, then draw old image clipped from right
            context.draw(image2, in: CGRect(origin: origin2, size: scaledSize2))
            let clipWidth = size.width * (1 - progress)
            context.clip(to: CGRect(x: 0, y: 0, width: clipWidth, height: size.height))
            context.draw(image1, in: CGRect(origin: origin1, size: scaledSize1))

        case .wipeRight:
            // Draw new image, then draw old image clipped from left
            context.draw(image2, in: CGRect(origin: origin2, size: scaledSize2))
            let clipOffset = size.width * progress
            context.clip(to: CGRect(x: clipOffset, y: 0, width: size.width - clipOffset, height: size.height))
            context.draw(image1, in: CGRect(origin: origin1, size: scaledSize1))

        case .zoomIn:
            // Old image zooms in and fades out
            let zoomScale = 1.0 + (progress * 0.5)  // Zoom from 1x to 1.5x
            let zoomedSize1 = CGSize(width: scaledSize1.width * zoomScale, height: scaledSize1.height * zoomScale)
            let zoomedOrigin1 = CGPoint(
                x: (size.width - zoomedSize1.width) / 2,
                y: (size.height - zoomedSize1.height) / 2
            )
            blend(CGRect(origin: zoomedOrigin1, size: zoomedSize1), CGRect(origin: origin2, size: scaledSize2))

        case .zoomOut:
            // Old image shrinks and fades out
            let zoomScale = 1.0 - (progress * 0.5)  // Shrink from 1x to 0.5x
            let zoomedSize1 = CGSize(width: scaledSize1.width * zoomScale, height: scaledSize1.height * zoomScale)
            let zoomedOrigin1 = CGPoint(
                x: (size.width - zoomedSize1.width) / 2,
                y: (size.height - zoomedSize1.height) / 2
            )
            blend(CGRect(origin: zoomedOrigin1, size: zoomedSize1), CGRect(origin: origin2, size: scaledSize2))
        }

        return context.makeImage()
    }

    // MARK: - File Handling
    
    func importCatalogEntries(_ entries: [DiskCatalogEntry]) {
        let files = entries.filter { !$0.isDirectory }
        guard !files.isEmpty else {
            statusMessage = "Only folders were selected - open a folder and select the pictures in it"
            return
        }
        isProcessing = true; statusMessage = "Importing \(files.count) file(s)..."
        DispatchQueue.global(qos: .userInitiated).async {
            var newItems: [ImageItem] = []
            var skipped: [String] = []
            for (index, entry) in files.enumerated() {
                DispatchQueue.main.async { self.progressString = "Importing \(index + 1) of \(files.count): \(entry.name)" }
                // Check if the entry already has a specific platform type (e.g., AmstradCPC from DSK reader)
                var finalType: AppleIIImageType = entry.imageType
                var cgImage: CGImage? = nil
                var decodeFilename: String? = nil  // name that produced the image, for later re-decoding

                // For AmstradCPC types, use the CPC decoder directly to preserve the type
                if case .AmstradCPC = entry.imageType {
                    let cpcResult = RetroDecoder.decodeAmstradCPC(data: entry.data)
                    cgImage = cpcResult.image
                    if cpcResult.image != nil {
                        finalType = cpcResult.type  // Use detailed CPC type from decoder
                    }
                } else if case .MSX = entry.imageType {
                    // For MSX types, use MSXDecoder directly with original filename
                    let msxResult = MSXDecoder.decode(data: entry.data, filename: entry.name)
                    cgImage = msxResult.image
                    if msxResult.image != nil {
                        finalType = msxResult.type
                    }
                } else if case .TRS80 = entry.imageType {
                    // Use the original filename: nameWithTypeInfo would hide the extension
                    // and skip the 320x200 / 640x200 mode detection for CoCo 3 files
                    let cocoResult = TRS80Decoder.decode(data: entry.data, filename: entry.name)
                    cgImage = cocoResult.image
                    if cocoResult.image != nil {
                        finalType = cocoResult.type
                    }
                } else if case .BBCMicro = entry.imageType {
                    // Use decode() which handles embedded palettes from BitPast
                    // It checks for embedded palette first, then falls back to filename/size detection
                    let bbcResult = BBCMicroDecoder.decode(data: entry.data, filename: entry.name)
                    cgImage = bbcResult.image
                    finalType = bbcResult.type
                } else {
                    // nameWithTypeInfo ("NAME#ttaaaa") only for ProDOS and DOS 3.3 files, whose type and
                    // aux type say what the file is. Other disks (C64 PRG = type 2 ...) keep the plain
                    // name: the tag would hide the extension and turn off C64 detection by size and
                    // load address, so most C64 pictures did not import (and .cle came out as Hi-Res)
                    let hasAppleIIType: Bool
                    switch entry.fileSystem {
                    case .prodos, .dos33: hasAppleIIType = true
                    case .other: hasAppleIIType = false
                    }
                    let filename = hasAppleIIType && entry.fileType != 0 ? entry.nameWithTypeInfo : entry.name
                    decodeFilename = filename
                    let decodeResult = SHRDecoder.decode(data: entry.data, filename: filename)
                    cgImage = decodeResult.image
                    finalType = decodeResult.type
                }

                // The user picked these files, so anything that decodes is imported, marked as a picture or not
                if finalType.isKnown, let image = cgImage {
                    let url = URL(fileURLWithPath: "/catalog/\(entry.name)")
                    let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                    // Extract palette info
                    let paletteInfo = PaletteExtractor.extractPalette(from: entry.data, type: finalType, filename: entry.name)
                    var newItem = ImageItem(url: url, image: nsImage, type: finalType, originalData: entry.data, paletteInfo: paletteInfo)
                    newItem.decodeFilename = decodeFilename
                    newItems.append(newItem)
                } else {
                    skipped.append(entry.name)
                }
            }
            DispatchQueue.main.async {
                self.imageItems.append(contentsOf: newItems)
                if !newItems.isEmpty { self.showBrowser = true; if self.selectedImage == nil { self.selectedImage = newItems.first } }
                self.isProcessing = false; self.progressString = ""
                self.statusMessage = "Imported \(newItems.count) image(s) from catalog"
                    + (skipped.isEmpty ? "" : " - not a picture: \(Self.shortList(skipped))")
            }
        }
    }
    
    private static let maxQueuedCatalogs = 20

    /// Shows a disk catalog, or queues it if another disk's browser is already open.
    /// Returns false if the queue is full.
    func presentCatalog(_ catalog: DiskCatalog) -> Bool {
        if showCatalogBrowser {
            guard pendingCatalogs.count < Self.maxQueuedCatalogs else { return false }
            pendingCatalogs.append(catalog)
        } else {
            currentCatalog = catalog
            showCatalogBrowser = true
        }
        return true
    }

    /// "A, B, C and 4 more"
    private static func shortList(_ names: [String]) -> String {
        names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " and \(names.count - 3) more" : "")
    }

    func deleteSelectedImages() {
        defer {
            let remaining = Set(imageItems.map { $0.id })
            imageHistory = imageHistory.filter { remaining.contains($0.key) }
        }
        // Where the current image sits in the browser, so the selection can stay in that spot
        let visibleBefore = filteredImages
        let currentIndex = selectedImage.flatMap { current in visibleBefore.firstIndex { $0.id == current.id } }

        if selectedImages.isEmpty {
            if let current = selectedImage {
                imageItems.removeAll { $0.id == current.id }
                removedCount += 1
                statusMessage = "Image deleted."
            }
        } else {
            let count = selectedImages.count
            imageItems.removeAll { selectedImages.contains($0.id) }
            selectedImages.removeAll()
            removedCount += count
            statusMessage = "Deleted \(count) image(s)."
        }

        if imageItems.isEmpty {
            selectedImage = nil
            showBrowser = false
        } else if let current = selectedImage, !imageItems.contains(where: { $0.id == current.id }) {
            // Take the next image that is still there, else the nearest one before it
            let remaining = Set(imageItems.map { $0.id })
            let start = currentIndex ?? 0
            let next = visibleBefore[start...].first { remaining.contains($0.id) }
                ?? visibleBefore[..<start].last { remaining.contains($0.id) }
            selectedImage = next.flatMap { item in imageItems.first { $0.id == item.id } } ?? imageItems.first
        }
    }
    
    func openFiles() {
        let openPanel = NSOpenPanel()
        openPanel.allowsOtherFileTypes = true; openPanel.allowsMultipleSelection = true; openPanel.canChooseDirectories = true; openPanel.canChooseFiles = true
        openPanel.prompt = "Open Files or Folders"
        // .folder lets a folder be chosen (with only file types listed, the Open button stays disabled for folders)
        openPanel.allowedContentTypes = [.folder, .png, .jpeg, .gif, .bmp, .tiff, .pcx, .shr, .pic, .pnt, .scr, .twoimg, .dsk, .hdv, .do_disk, .po, .st, .data]
        if openPanel.runModal() == .OK {
            // Add folders to recent folders
            for url in openPanel.urls {
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    appState.addRecentFolder(url)
                }
            }
            processFilesAndFolders(urls: openPanel.urls)
        }
    }
    
    /// Something to import: a file or folder on disk, or data dropped without a file (from a browser)
    enum ImportSource {
        case file(URL)
        case data(Data, name: String)
    }

    func loadDroppedFiles(_ providers: [NSItemProvider]) {
        isProcessing = true; statusMessage = "Loading dropped files..."
        var sources = [ImportSource?](repeating: nil, count: providers.count)
        let sourcesLock = NSLock()  // provider callbacks arrive on arbitrary threads
        let dispatchGroup = DispatchGroup()

        for (index, provider) in providers.enumerated() {
            dispatchGroup.enter()
            let finish = { (source: ImportSource?) in
                sourcesLock.lock()
                sources[index] = source
                sourcesLock.unlock()
                dispatchGroup.leave()
            }

            // Files and folders from the Finder come with their address. Folders have no data of
            // their own, so asking for that first would lose them.
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url, url.isFileURL, FileManager.default.isReadableFile(atPath: url.path) {
                        finish(.file((url as NSURL).filePathURL ?? url))
                    } else {
                        Self.loadDroppedData(provider, index: index, completion: finish)
                    }
                }
            } else {
                Self.loadDroppedData(provider, index: index, completion: finish)
            }
        }

        dispatchGroup.notify(queue: .main) {
            let received = sources.compactMap { $0 }
            if received.isEmpty { self.isProcessing = false; self.statusMessage = "No files received"; return }
            self.importSources(received)
        }
    }

    /// Reads the contents of a dropped item that has no usable file address
    private static func loadDroppedData(_ provider: NSItemProvider, index: Int, completion: @escaping (ImportSource?) -> Void) {
        provider.loadFileRepresentation(forTypeIdentifier: UTType.data.identifier) { url, _ in
            // The file is only there until this callback returns
            if let url, let data = try? Data(contentsOf: url) {
                completion(.data(data, name: url.lastPathComponent))
                return
            }
            guard let typeIdentifier = provider.registeredTypeIdentifiers.first else { completion(nil); return }
            provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, _ in
                completion(data.map { .data($0, name: "dropped_file_\(index).\(typeIdentifier.split(separator: ".").last ?? "bin")") })
            }
        }
    }

    func processFilesAndFolders(urls: [URL]) {
        importSources(urls.map { .file($0) })
    }

    private static let diskImageExtensions: Set<String> = ["po", "do", "dsk", "2mg", "hdv", "img", "d64", "d71", "d81",
                                                           "adf", "st", "atr", "ssd", "dsd", "trd"]

    /// Imports files, the contents of folders, and dropped data. Pictures go to the browser, disk
    /// images open their catalogs once everything is read.
    func importSources(_ requested: [ImportSource]) {
        guard !requested.isEmpty else { isProcessing = false; return }
        isProcessing = true; statusMessage = "Scanning files and folders..."
        let cancellation = ImportCancellation()
        runningImport = cancellation
        DispatchQueue.global(qos: .userInitiated).async {
            var sources: [ImportSource] = []
            var tooLarge = 0
            for source in requested {
                var isDirectory: ObjCBool = false
                if case .file(let url) = source, FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    let found = Self.scanFolder(url: url, cancellation: cancellation)
                    sources += found.files.map { .file($0) }
                    tooLarge += found.tooLarge
                } else {
                    sources.append(source)
                }
            }

            var newItems: [ImageItem] = []
            var catalogs: [DiskCatalog] = []
            var unreadable: [String] = []       // files that could not be read at all
            var unreadableDisks: [String] = []  // disk images without a catalog we know
            var disksNotOpened = 0

            for (index, source) in sources.enumerated() {
                if cancellation.isCancelled { break }
                let name: String
                var data: Data?
                var url: URL
                switch source {
                case .file(let fileURL):
                    name = fileURL.lastPathComponent; url = fileURL
                case .data(let dropped, let droppedName):
                    name = droppedName; url = URL(fileURLWithPath: "/\(droppedName)"); data = dropped
                }
                DispatchQueue.main.async { self.progressString = "Processing \(index + 1) of \(sources.count): \(name)" }

                let isDiskImage = Self.diskImageExtensions.contains(url.pathExtension.lowercased())
                if isDiskImage && catalogs.count > Self.maxQueuedCatalogs {
                    disksNotOpened += 1  // more than the browser queue holds, so do not even read it
                    continue
                }
                if data == nil { data = try? Data(contentsOf: url) }
                guard let data else { unreadable.append(name); continue }

                if isDiskImage {
                    if let catalog = DiskImageReader.readDiskCatalog(data: data, filename: name) {
                        catalogs.append(catalog)
                        continue
                    }
                    if !Self.hasPictureSignature(data) {
                        unreadableDisks.append(name)
                        continue
                    }
                }

                let result = SHRDecoder.decode(data: data, filename: name)
                if let cgImage = result.image, result.type.isKnown {
                    let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                    let paletteInfo = PaletteExtractor.extractPalette(from: data, type: result.type, filename: name)
                    newItems.append(ImageItem(url: url, image: nsImage, type: result.type, originalData: data, paletteInfo: paletteInfo))
                }
            }

            DispatchQueue.main.async {
                self.isProcessing = false; self.progressString = ""
                if self.runningImport === cancellation { self.runningImport = nil }
                self.imageItems.append(contentsOf: newItems)
                if !newItems.isEmpty { self.showBrowser = true; if self.selectedImage == nil { self.selectedImage = newItems.first } }

                var disksOpened = 0
                for catalog in catalogs {
                    if self.presentCatalog(catalog) { disksOpened += 1 } else { disksNotOpened += 1 }
                }

                // One message for everything that happened
                var parts: [String] = cancellation.isCancelled ? ["Stopped"] : []
                if sources.isEmpty {
                    parts.append("No files found")
                } else if !newItems.isEmpty {
                    parts.append("Loaded \(newItems.count) image(s) from \(sources.count) file(s)")
                } else if disksOpened == 0 && unreadable.isEmpty && unreadableDisks.isEmpty {
                    parts.append("No pictures found in \(sources.count) file(s)")
                }
                if disksOpened > 0 { parts.append(disksOpened == 1 ? "Opened 1 disk image" : "Opened \(disksOpened) disk images, one after the other") }
                if disksNotOpened > 0 { parts.append("Too many disk images at once, \(disksNotOpened) skipped") }
                if tooLarge > 0 { parts.append("\(tooLarge) file(s) over 100 MB skipped") }
                if !unreadableDisks.isEmpty { parts.append("Could not read disk image: \(Self.shortList(unreadableDisks))") }
                if !unreadable.isEmpty { parts.append("Could not read file: \(Self.shortList(unreadable))") }
                self.statusMessage = parts.joined(separator: " - ")
            }
        }
    }

    /// PNG, JPEG, GIF or BMP, whatever the file is called
    private static func hasPictureSignature(_ data: Data) -> Bool {
        let start = [UInt8](data.prefix(4))
        return [[0x89, 0x50, 0x4E, 0x47], [0xFF, 0xD8], [0x47, 0x49, 0x46], [0x42, 0x4D]].contains { start.starts(with: $0) }
    }

    /// No retro picture or disk image comes near this size; without a limit a scan would read videos
    /// and archives whole. Files the user picks one by one have no limit.
    private static let maxScannedFileSize = 100_000_000

    /// All files in a folder and its subfolders, without empty and very large ones
    private static func scanFolder(url: URL, cancellation: ImportCancellation) -> (files: [URL], tooLarge: Int) {
        var files: [URL] = []
        var tooLarge = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return ([], 0) }
        for case let fileURL as URL in enumerator {
            if cancellation.isCancelled { break }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  let size = values.fileSize, size > 0 else { continue }
            if size > maxScannedFileSize { tooLarge += 1 } else { files.append(fileURL) }
        }
        return (files, tooLarge)
    }

    // MARK: - Export Functions
    
    /// Writes one image. Safe to call off the main thread: it reads no view state.
    func saveImage(image: NSImage, to outputURL: URL, format: ExportFormat, scale: Int, originalData: Data? = nil) throws {
        // For "Original" format, save the original data directly
        if format == .original {
            guard let data = originalData else { throw ExportError("The original file data is not available.") }
            try data.write(to: outputURL)
            return
        }

        // For other formats: convert the image
        var finalImage = image
        if scale > 1 {
            guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let upscaled = SHRDecoder.upscaleCGImage(cgImage, factor: scale) else {
                throw ExportError("The picture could not be scaled to \(scale)x.")
            }
            finalImage = NSImage(cgImage: upscaled, size: NSSize(width: upscaled.width, height: upscaled.height))
        }
        guard let tiffData = finalImage.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiffData) else {
            throw ExportError("The picture could not be converted.")
        }

        var outputData: Data? = nil
        switch format {
        case .png: outputData = bitmap.representation(using: .png, properties: [:])
        case .jpeg: outputData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
        case .tiff: outputData = bitmap.representation(using: .tiff, properties: [:])
        case .gif: outputData = bitmap.representation(using: .gif, properties: [.ditherTransparency: true])
        case .heic:
            if let cgImage = finalImage.cgImage(forProposedRect: nil, context: nil, hints: nil) { outputData = HEICConverter.convert(cgImage: cgImage) }
        case .original:
            break // handled above
        }
        guard let finalData = outputData else { throw ExportError("The picture could not be converted to \(format.rawValue).") }
        try finalData.write(to: outputURL)
    }

    // MARK: - Crop Tool Functions
    
    func clearSelection() {
        cropStart = nil
        cropEnd = nil
    }
    
    func handleCropDrag(value: DragGesture.Value, imageSize: CGSize, scale: CGFloat) {
        // View position to image pixels, kept inside the image
        func imagePoint(_ point: CGPoint) -> CGPoint {
            CGPoint(
                x: max(0, min(point.x / scale, imageSize.width)),
                y: max(0, min(point.y / scale, imageSize.height))
            )
        }

        // Every drag starts a new selection
        cropStart = imagePoint(value.startLocation)
        cropEnd = imagePoint(value.location)
    }
    
    func copySelectedArea() {
        guard let selectedImg = selectedImage,
              let start = cropStart,
              let end = cropEnd else { return }
        
        if let cropped = cropImage(selectedImg.image, to: cropPixelRect(from: start, to: end)) {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([cropped])
            statusMessage = "Selection copied to clipboard (\(Int(cropped.size.width))×\(Int(cropped.size.height)))"
        }
    }
    
    func cropToSelection() {
        guard let item = selectedImage, let start = cropStart, let end = cropEnd else { return }

        let undo = undoEntry(for: item)
        guard commit(.crop(cropPixelRect(from: start, to: end)), to: item) else {
            statusMessage = "This image could not be cropped"
            return
        }
        pushUndoStep([undo])

        let size = selectedImage?.image.size ?? .zero
        statusMessage = "Image cropped to \(Int(size.width))×\(Int(size.height)) (⌘Z to undo)"

        // Exit crop mode
        cropMode = false
        clearSelection()
    }
    
    private func undoEntry(for item: ImageItem) -> UndoEntry {
        UndoEntry(item: item, history: imageHistory[item.id])
    }

    private func pushUndoStep(_ step: [UndoEntry]) {
        lastColorEdit = nil
        undoStack.append(step)
        while undoStack.count > maxUndoSteps {
            undoStack.removeFirst()
        }
        appState.setCanUndo(true)
    }

    func undoLastAction() {
        lastColorEdit = nil
        guard let lastStep = undoStack.popLast() else {
            statusMessage = "Nothing to undo"
            appState.setCanUndo(false)
            return
        }

        var restoredCount = 0
        for lastAction in lastStep {
            // Find and restore the image (it may have been deleted since)
            guard let index = imageItems.firstIndex(where: { $0.id == lastAction.item.id }) else { continue }

            imageItems[index] = lastAction.item
            imageHistory[lastAction.item.id] = lastAction.history

            if selectedImage?.id == lastAction.item.id {
                selectedImage = imageItems[index]
            }
            restoredCount += 1
        }

        statusMessage = restoredCount > 1 ? "Undo successful (\(restoredCount) images)" :
                        restoredCount == 1 ? "Undo successful" : "Nothing to undo - the image was removed"
        appState.setCanUndo(!undoStack.isEmpty)
    }

    private func rotateImage(_ image: NSImage, clockwise: Bool) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height

        // Create a new bitmap context with swapped dimensions
        guard let context = ImageHelpers.makeBitmapContext(matching: cgImage, width: height, height: width) else {
            return nil
        }

        // Apply rotation transform
        if clockwise {
            // Rotate 90° clockwise
            context.translateBy(x: CGFloat(height), y: 0)
            context.rotate(by: .pi / 2)
        } else {
            // Rotate 90° counter-clockwise
            context.translateBy(x: 0, y: CGFloat(width))
            context.rotate(by: -.pi / 2)
        }

        // Draw the original image
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Create the rotated image
        guard let rotatedCGImage = context.makeImage() else {
            return nil
        }

        return NSImage(cgImage: rotatedCGImage, size: NSSize(width: height, height: width))
    }

    private func flipImage(_ image: NSImage, horizontal: Bool) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height

        // Create a new bitmap context
        guard let context = ImageHelpers.makeBitmapContext(matching: cgImage, width: width, height: height) else {
            return nil
        }

        // Apply flip transform
        if horizontal {
            // Flip horizontally
            context.translateBy(x: CGFloat(width), y: 0)
            context.scaleBy(x: -1, y: 1)
        } else {
            // Flip vertically
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
        }

        // Draw the original image
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Create the flipped image
        guard let flippedCGImage = context.makeImage() else {
            return nil
        }

        return NSImage(cgImage: flippedCGImage, size: NSSize(width: width, height: height))
    }

    // MARK: - Batch Transform Support

    enum TransformType {
        case rotateLeft
        case rotateRight
        case flipHorizontal
        case flipVertical
        case invert
    }

    func transformImages(transform: TransformType) {
        // Determine which images to transform
        var itemsToTransform: [ImageItem] = []

        if !selectedImages.isEmpty {
            // Batch mode: transform all selected images
            itemsToTransform = imageItems.filter { selectedImages.contains($0.id) }
        } else if let current = selectedImage {
            // Single mode: transform current image
            itemsToTransform = [current]
        }

        guard !itemsToTransform.isEmpty else { return }

        var undoStep: [UndoEntry] = []

        for item in itemsToTransform {
            let undo = undoEntry(for: item)
            if commit(.transform(transform), to: item) {
                undoStep.append(undo)  // only images that actually changed
            }
        }

        guard !undoStep.isEmpty else {
            statusMessage = "This image could not be transformed"
            return
        }
        pushUndoStep(undoStep)

        // Status message
        let transformName: String
        switch transform {
        case .rotateLeft: transformName = "Rotated left"
        case .rotateRight: transformName = "Rotated right"
        case .flipHorizontal: transformName = "Flipped horizontally"
        case .flipVertical: transformName = "Flipped vertically"
        case .invert: transformName = "Inverted colors"
        }

        if undoStep.count > 1 {
            statusMessage = "\(transformName) \(undoStep.count) images (⌘Z to undo)"
        } else {
            statusMessage = "\(transformName) (⌘Z to undo)"
        }
    }

    private func invertImage(_ image: NSImage) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height

        // Create a new bitmap context with RGBA format for inversion
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        // Draw the original image
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Get the pixel data
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)

        // Invert each pixel (but not alpha)
        for i in 0..<(width * height) {
            let offset = i * 4
            pixels[offset] = 255 - pixels[offset]         // R
            pixels[offset + 1] = 255 - pixels[offset + 1] // G
            pixels[offset + 2] = 255 - pixels[offset + 2] // B
            // Alpha (offset + 3) stays the same
        }

        // Create the inverted image
        guard let invertedCGImage = context.makeImage() else {
            return nil
        }

        return NSImage(cgImage: invertedCGImage, size: NSSize(width: width, height: height))
    }

    func copyImageToClipboard() {
        guard let current = selectedImage else {
            statusMessage = "No image selected"
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([current.image])

        statusMessage = "Image copied to clipboard (\(Int(current.image.size.width))×\(Int(current.image.size.height)))"
    }

    // MARK: - Adjustments

    func applyAdjustments() {
        guard let current = selectedImage,
              !currentAdjustments.isIdentity else {
            previewAdjustments = nil
            return
        }

        let undo = undoEntry(for: current)
        if commit(.adjust(brightness: currentAdjustments.brightness, contrast: currentAdjustments.contrast), to: current) {
            pushUndoStep([undo])
            statusMessage = "Adjustments applied"
        } else {
            statusMessage = "This image could not be adjusted"
        }

        // Reset state
        previewAdjustments = nil
        currentAdjustments = ImageAdjustments()
    }

    func resetAdjustmentsPreview() {
        previewAdjustments = nil
        currentAdjustments = ImageAdjustments()
    }

    private func cropImage(_ image: NSImage, to rect: CGRect) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cropped = cgImage.cropping(to: rect) else {
            return nil
        }
        return NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
    }
}

// MARK: - Import Cancellation

/// Tells a running import to stop; set on the main thread, read on the import's own
nonisolated final class ImportCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}

// MARK: - Image Edits

/// A change to a picture that can be repeated on a freshly drawn copy
enum ImageEdit {
    case transform(ContentView.TransformType)
    case crop(CGRect)
    case adjust(brightness: Double, contrast: Double)
}

/// A changed picture's clean copy (as decoded, with the file's own colors) and the edits made since
struct ImageHistory {
    let original: NSImage
    var edits: [ImageEdit] = []
}

/// Why an export failed, in words for the user
struct ExportError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// The whole pixels a crop selection touches; the frame on screen and the crop both use it
func cropPixelRect(from start: CGPoint, to end: CGPoint) -> CGRect {
    CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
           width: abs(end.x - start.x), height: abs(end.y - start.y)).integral
}

// MARK: - Display Image Cache

/// Holds the last computed preview/original image. A class so the view body can update it
/// without triggering another view update.
final class DisplayImageCache {
    struct Key: Equatable {
        let itemID: UUID
        let source: ObjectIdentifier   // the item's current NSImage; changes when the image is edited
        let showOriginal: Bool
        let adjustments: ImageAdjustments?
    }
    var key: Key?
    var image: NSImage?
}

// MARK: - Crop Overlay View

struct CropOverlayView: View {
    let imageSize: CGSize
    let imageScale: CGFloat
    @Binding var cropStart: CGPoint?
    @Binding var cropEnd: CGPoint?
    
    /// The selection in view coordinates
    var selectionRect: CGRect? {
        guard let start = cropStart, let end = cropEnd else { return nil }
        let rect = cropPixelRect(from: start, to: end)
        return CGRect(x: rect.minX * imageScale, y: rect.minY * imageScale,
                      width: rect.width * imageScale, height: rect.height * imageScale)
    }
    
    var body: some View {
        ZStack {
            if let rect = selectionRect {
                // Dimmed area outside selection
                GeometryReader { geo in
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: geo.size))
                        path.addRect(rect)
                    }
                    .fill(style: FillStyle(eoFill: true))
                    .foregroundColor(Color.black.opacity(0.5))
                }
                
                // Selection border
                Rectangle()
                    .stroke(Color.white, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                
                // Selection info with better contrast
                let pixelWidth = Int((rect.width / imageScale).rounded())
                let pixelHeight = Int((rect.height / imageScale).rounded())
                Text("\(pixelWidth)×\(pixelHeight)")
                    .font(.system(.caption, design: .monospaced))
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.black.opacity(0.85))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(Color.white.opacity(0.5), lineWidth: 1)
                            )
                    )
                    .position(x: rect.midX, y: rect.minY - 18)
                
                // Corner handles
                ForEach(0..<4, id: \.self) { corner in
                    Circle()
                        .fill(Color.white)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.black, lineWidth: 1))
                        .position(
                            x: corner % 2 == 0 ? rect.minX : rect.maxX,
                            y: corner < 2 ? rect.minY : rect.maxY
                        )
                }
            } else {
                Text("Drag to select area")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.black.opacity(0.85))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.white.opacity(0.5), lineWidth: 1)
                            )
                    )
            }
        }
    }
}

// MARK: - Scanline Tracking Overlay

struct ScanlineTrackingOverlay: NSViewRepresentable {
    let imageSize: CGSize
    let imageScale: CGFloat
    let paletteCount: Int
    @Binding var currentScanline: Int?

    func makeNSView(context: Context) -> ScanlineTrackingNSView {
        let view = ScanlineTrackingNSView()
        view.imageSize = imageSize
        view.imageScale = imageScale
        view.paletteCount = paletteCount
        view.onScanlineChanged = { scanline in
            DispatchQueue.main.async {
                self.currentScanline = scanline
            }
        }
        return view
    }

    func updateNSView(_ nsView: ScanlineTrackingNSView, context: Context) {
        nsView.imageSize = imageSize
        nsView.imageScale = imageScale
        nsView.paletteCount = paletteCount
    }
}

class ScanlineTrackingNSView: NSView {
    var imageSize: CGSize = .zero
    var imageScale: CGFloat = 1.0
    var paletteCount: Int = 200
    var onScanlineChanged: ((Int) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var currentLine: Int = -1

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let existing = trackingArea {
            removeTrackingArea(existing)
        }

        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea!)
    }

    override func mouseMoved(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)

        // Calculate scanline based on Y position
        // Note: NSView coordinates have origin at bottom-left, so we flip
        let flippedY = bounds.height - location.y
        let imageY = flippedY / imageScale

        // Clamp to the image's rows. (Clamping to the palette count is wrong for pictures with
        // 16 palettes shared by 200 lines: only the top 16 lines could ever be reported.)
        let lastRow = max(0, Int(imageSize.height) - 1)
        let scanline = max(0, min(lastRow, Int(imageY)))

        if scanline != currentLine {
            currentLine = scanline
            onScanlineChanged?(scanline)
        }
    }

    override func mouseExited(with event: NSEvent) {
        // Keep the last scanline when mouse exits (don't reset)
    }
}


