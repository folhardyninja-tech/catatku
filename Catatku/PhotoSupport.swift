import SwiftUI
import PhotosUI
import UIKit

/// Foto yang sedang diedit di form transaksi (sudah tersimpan atau baru ditambah).
struct PhotoItem: Identifiable, Equatable {
    let id: UUID
    let data: Data
    /// nil kalau foto baru yang belum disimpan.
    let storedID: UUID?

    static func == (a: PhotoItem, b: PhotoItem) -> Bool { a.id == b.id }
}

enum ImageTools {
    /// Perkecil & kompres supaya database tidak membengkak (nota tetap terbaca jelas).
    static func jpeg(from image: UIImage, maxSide: CGFloat = 1800, quality: CGFloat = 0.72) -> Data? {
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: quality)
    }

    static func jpeg(from data: Data) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        return jpeg(from: img)
    }
}

/// Kamera bawaan (UIImagePickerController).
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let vc = UIImagePickerController()
        vc.sourceType = .camera
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// Kartu "Foto nota" di form transaksi.
struct PhotoAttachmentSection: View {
    @Binding var photos: [PhotoItem]

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var viewing: PhotoItem?
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Foto nota").font(.subheadline.weight(.semibold))
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                if !photos.isEmpty {
                    Text("\(photos.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(photos) { p in
                        Thumbnail(data: p.data)
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    withAnimation(.snappy) { photos.removeAll { $0.id == p.id } }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.title3)
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black.opacity(0.55))
                                }
                                .padding(4)
                            }
                            .onTapGesture { viewing = p }
                    }

                    if CameraPicker.isAvailable {
                        addTile(icon: "camera", title: "Kamera") { showCamera = true }
                    }
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 10, matching: .images) {
                        tileLabel(icon: "photo.on.rectangle", title: "Galeri")
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }
        }
        .card()
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            loading = true
            Task {
                var added: [PhotoItem] = []
                for item in items {
                    if let raw = try? await item.loadTransferable(type: Data.self),
                       let jpg = ImageTools.jpeg(from: raw) {
                        added.append(PhotoItem(id: UUID(), data: jpg, storedID: nil))
                    }
                }
                await MainActor.run {
                    withAnimation(.snappy) { photos.append(contentsOf: added) }
                    pickerItems = []
                    loading = false
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { img in
                if let jpg = ImageTools.jpeg(from: img) {
                    photos.append(PhotoItem(id: UUID(), data: jpg, storedID: nil))
                }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $viewing) { p in
            PhotoViewer(photos: photos, startID: p.id) { removedID in
                photos.removeAll { $0.id == removedID }
            }
        }
    }

    private func addTile(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { tileLabel(icon: icon, title: title) }
            .buttonStyle(.plain)
    }

    private func tileLabel(icon: String, title: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title3)
            Text(title).font(.caption2.weight(.medium))
        }
        .foregroundStyle(Theme.accent)
        .frame(width: 84, height: 84)
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct Thumbnail: View {
    let data: Data
    var body: some View {
        if let img = UIImage(data: data) {
            Image(uiImage: img).resizable().scaledToFill()
        } else {
            Color.gray.opacity(0.2).overlay(Image(systemName: "photo"))
        }
    }
}

/// Lihat foto layar penuh, geser antarfoto, cubit untuk zoom.
struct PhotoViewer: View {
    let photos: [PhotoItem]
    let startID: UUID
    var onDelete: ((UUID) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var current: UUID?
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            TabView(selection: $current) {
                ForEach(photos) { p in
                    ZoomableImage(data: p.data)
                        .tag(Optional(p.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .automatic : .never))
            .background(Color.black)
            .ignoresSafeArea(edges: .bottom)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
                if let current, let item = photos.first(where: { $0.id == current }),
                   let img = UIImage(data: item.data) {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: Image(uiImage: img), preview: SharePreview("Foto nota", image: Image(uiImage: img)))
                    }
                }
                if onDelete != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .preferredColorScheme(.dark)
            .confirmationDialog("Hapus foto ini?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Hapus", role: .destructive) {
                    if let id = current { onDelete?(id) }
                    dismiss()
                }
            }
        }
        .onAppear { current = startID }
    }
}

struct ZoomableImage: View {
    let data: Data
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        Group {
            if let img = UIImage(data: data) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { v in scale = max(1, min(5, lastScale * v.magnification)) }
                            .onEnded { _ in lastScale = scale }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.snappy) {
                            scale = scale > 1 ? 1 : 2.5
                            lastScale = scale
                        }
                    }
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
