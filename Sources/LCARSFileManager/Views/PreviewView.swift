import SwiftUI
import LCARSControls

struct PreviewView: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var media: MediaSessionStore
    @EnvironmentObject private var preview: PreviewContentCoordinator
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @Environment(\.lcarsMetrics) private var metrics

    private var galleryEntries: [FileEntry] {
        navigation.displayedEntries(for: navigation.activePane)
            .filter { !$0.isDirectory && PreviewLoader.isImageFile($0.url) }
    }

    private var isImageGalleryActive: Bool {
        preview.isImageGalleryActive(galleryCount: galleryEntries.count)
    }

    private var previewImagePositionLabel: String {
        preview.imagePositionLabel(galleryCount: galleryEntries.count)
    }

    private var isAudioPreviewActive: Bool {
        preview.showingPreview && media.previewAudioURL != nil
    }

    private var isVideoPreviewActive: Bool {
        preview.showingPreview && media.previewVideoURL != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: metrics.scaled(6)) {
                if isImageGalleryActive {
                    Button("◀") { browser.previewAdjacentImage(offset: -1) }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                        .disabled(!browser.canNavigatePreviewImages(offset: -1))
                        .help("Previous image")

                    Text(previewImagePositionLabel)
                        .font(metrics.font(9, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, metrics.scaled(8))
                        .padding(.vertical, metrics.scaled(3))
                        .background(LCARSColors.amber, in: Capsule())
                } else if media.isMediaQueueActive {
                    Button("◀") { browser.advanceMediaQueue(offset: -1) }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                        .disabled(!browser.canNavigateMediaQueue(offset: -1))
                        .help("Previous track")

                    Text(media.mediaQueuePositionLabel)
                        .font(metrics.font(9, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, metrics.scaled(8))
                        .padding(.vertical, metrics.scaled(3))
                        .background(LCARSColors.amber, in: Capsule())

                    Button(media.mediaQueueShuffleEnabled ? "SHUFFLE ✓" : "SHUFFLE") {
                        browser.toggleMediaQueueShuffle()
                    }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                    .help("Shuffle queue playback order")

                    Button(media.mediaQueueRepeatMode.label) {
                        browser.cycleMediaQueueRepeatMode()
                    }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                    .help("Cycle repeat mode: off, all, one")

                    Button(media.mediaQueueAutoAdvance ? "QUEUE ✓" : "QUEUE") {
                        browser.toggleMediaQueueAutoAdvance()
                    }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                    .help("Toggle auto-advance through queue")
                }

                Text(preview.previewTitle)
                    .font(metrics.font(9, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isImageGalleryActive {
                    Button("▶") { browser.previewAdjacentImage(offset: 1) }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                        .disabled(!browser.canNavigatePreviewImages(offset: 1))
                        .help("Next image")
                } else if media.isMediaQueueActive {
                    Button("▶") { browser.advanceMediaQueue(offset: 1) }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                        .disabled(!browser.canNavigateMediaQueue(offset: 1))
                        .help("Next track")
                }

                if isVideoPreviewActive || isAudioPreviewActive {
                    AudioToolbarStatus(player: media.audioPlayer, metrics: metrics)
                }

                Button("INFO") { browser.showFileInfoForSelection() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach))
                    .help("File information")

                if isAudioPreviewActive || isVideoPreviewActive {
                    Button("MINI") { browser.minimizePreview() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                        .help("Open mini player and keep browsing")

                    Button("DETACH") { browser.detachMediaPlayer() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue))
                        .disabled(media.mediaPlayerDetached)
                        .help("Open media in a separate window")
                }

                Button("CLOSE") { browser.closePreview() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.purple))
            }
            .padding(.horizontal, metrics.scaled(10))
            .frame(height: metrics.rowHeight + 2)
            .background(LCARSColors.purple)

            if !preview.previewNote.isEmpty {
                Text(preview.previewNote)
                    .font(metrics.font(8, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(LCARSColors.amber)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(4))
                    .background(Color(red: 0.12, green: 0.08, blue: 0.02))
            }

            GeometryReader { geo in
                Group {
                    if preview.isArchivePreviewActive {
                        ArchivePreviewPanel()
                    } else if isVideoPreviewActive {
                        VideoPreviewPanel()
                            .contentShape(Rectangle())
                            .gesture(mediaQueueSwipeGesture)
                    } else if isAudioPreviewActive {
                        AudioPreviewPanel()
                            .contentShape(Rectangle())
                            .gesture(mediaQueueSwipeGesture)
                    } else if let image = preview.previewImage {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .padding(metrics.scaled(10))
                            .contentShape(Rectangle())
                            .gesture(gallerySwipeGesture)
                    } else {
                        DocumentPreviewPanel()
                    }
                }
                .id(preview.contentID(
                    selectedURL: navigation.selectedEntry(for: navigation.activePane)?.url,
                    audioURL: media.previewAudioURL,
                    videoURL: media.previewVideoURL
                ))
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LCARS.panel)
        .clipShape(LCARSLeftPanelShape(radius: metrics.cornerRadius))
        .overlay(
            LCARSLeftPanelShape(radius: metrics.cornerRadius)
                .stroke(LCARSColors.purple, lineWidth: 2)
        )
        .padding(.trailing, metrics.scaled(8))
        .textCase(nil)
        .background {
            if isImageGalleryActive {
                ImageGalleryInputHandler()
            } else if media.isMediaQueueActive {
                MediaQueueInputHandler()
            }
        }
    }

    private var gallerySwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard isImageGalleryActive else { return }
                if value.translation.width < -24 {
                    browser.previewAdjacentImage(offset: 1)
                } else if value.translation.width > 24 {
                    browser.previewAdjacentImage(offset: -1)
                }
            }
    }

    private var mediaQueueSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard media.isMediaQueueActive else { return }
                if value.translation.width < -24 {
                    guard browser.canNavigateMediaQueue(offset: 1) else { return }
                    browser.advanceMediaQueue(offset: 1)
                } else if value.translation.width > 24 {
                    guard browser.canNavigateMediaQueue(offset: -1) else { return }
                    browser.advanceMediaQueue(offset: -1)
                }
            }
    }
}