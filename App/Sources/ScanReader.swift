// ScanReader.swift — Scan and Read, like SuperNova's camera reading: hold a
// letter, label or menu up to the camera and hear its text, with spoken guidance
// to get the page into view. Also reads the text in image files and PDFs
// (including scanned ones). Text recognition runs on the Mac with Apple's
// Vision framework; nothing is sent anywhere.

import AVFoundation
import os
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox
import Vision

enum TextRecognition {
    /// A request to recognize text, the same for every tool that does. The language is told
    /// from the text itself: without that, Japanese, Chinese, Korean, Arabic and Thai were
    /// not found at all; for English, German, French, Spanish and Russian it changes
    /// nothing (measured on 28 December 2026).
    static func request() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        return request
    }

    /// Text is taken for right only above this confidence, where it is spoken as a fact.
    static let sure = 0.5

    /// Recognized lines of text in reading order, with their boxes (normalised, origin bottom
    /// left): columns one after the other, a row from left to right. By their height alone,
    /// a letter in two columns came out as left line 1, right line 1, left line 2.
    static func lines(in image: CGImage) -> [(text: String, box: CGRect)] {
        let request = request()
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let found = (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first.map { AccessiblePDF.Line(text: $0.string, box: observation.boundingBox) }
        }
        return AccessiblePDF.readingOrder(found).map { ($0.text, $0.box) }
    }

    static func text(in image: CGImage) -> String {
        lines(in: image).map(\.text).joined(separator: "\n")
    }

    /// Spoken advice to get a page fully in view, or nil when it is well placed.
    /// The camera image is not mirrored: text cut off at the image's left edge
    /// means the page sticks out to the user's right.
    static func guidance(for boxes: [CGRect]) -> String? {
        guard !boxes.isEmpty else { return String(localized: "No text yet. Hold the page in front of the camera, about a foot away.") }
        let area = boxes.reduce(CGRect.null) { $0.union($1) }
        var advice: [String] = []
        let left = area.minX < 0.02, right = area.maxX > 0.98, top = area.maxY > 0.98, bottom = area.minY < 0.02
        // Cut off on two opposite sides, the page is too close: "move it left and move it
        // right" can't be followed, and the scan never got as far as reading.
        if (left && right) || (top && bottom) {
            advice.append(String(localized: "hold the page further away"))
        } else {
            if left { advice.append(String(localized: "move the page to your left")) }
            if right { advice.append(String(localized: "move the page to your right")) }
            if top { advice.append(String(localized: "move the page down")) }
            if bottom { advice.append(String(localized: "move the page up")) }
        }
        if advice.isEmpty && area.width * area.height < 0.12 { advice.append(String(localized: "hold the page closer")) }
        guard !advice.isEmpty else { return nil }
        let fix = ListFormatter.localizedString(byJoining: advice).capitalizedFirst
        return String(localized: "Text is cut off. \(fix)")
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

final class ScanReader: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = ScanReader()

    @Published private(set) var scanning = false
    @Published private(set) var status = String(localized: "Press Start Scanning, then hold a page up to the camera.")
    @Published private(set) var text = ""

    private let queue = DispatchQueue(label: "VoiceOverAudioSplit.scan")
    private var session: AVCaptureSession?
    /// Camera queue: the session running now, so results from an earlier one are dropped.
    private var running: AVCaptureSession?
    private var frames = 0
    private var lastGuidance = Date.distantPast
    private var previousText = ""

    // MARK: Camera

    /// Waiting for the camera permission answer: a second press mustn't start a second camera.
    private var asking = false
    private let limits = CameraLimit()
    /// Scanning without finding a page ends after this long.
    static let limit: TimeInterval = 120

    func start() {
        guard !scanning, !asking else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: begin()
        case .notDetermined:
            asking = true
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    guard self.asking else { return } // Stopped while the question was open.
                    self.asking = false
                    granted ? self.begin() : self.report(String(localized: "Camera access was not allowed"))
                }
            }
        default:
            report(String(localized: "Camera access is off. Turn on VoiceOver Audio Split in System Settings, Privacy and Security, Camera."))
        }
    }

    private func begin() {
        guard session == nil else { return }
        endReading()
        let session = AVCaptureSession()
        self.session = session
        scanning = true
        limits.start(seconds: Self.limit, session: session) { [weak self] reason in
            guard let self, self.session === session else { return }
            self.stop()
            self.report(CameraLimit.message(for: reason, timeUp: String(localized: "No text could be read in two minutes, so scanning stopped. Press Start Scanning to try again.")))
        }
        queue.async {
            // Found and opened here, not on the main thread (see `CameraChoice.open`).
            let opened = CameraChoice.open(session, preset: .high, delegate: self, queue: self.queue)
            DispatchQueue.main.async {
                guard self.session === session else { return }
                switch opened {
                case .failure(let problem):
                    self.stop()
                    self.report(problem.message)
                case .success:
                    self.report(String(localized: "Scanning. Hold the page up to the camera."))
                }
            }
            guard case .success = opened else { return }
            // Counters are used on the camera queue, so reset them there, before it starts.
            self.frames = 0
            self.previousText = ""
            self.running = session
            session.startRunning()
        }
    }

    /// Stops on the camera queue, after any start still waiting there, so the camera is always left off.
    func stop() {
        // Closed in the middle of a file: opened again, the window still said "Reading" it.
        if reading != nil { status = String(localized: "Stopped before the end of the file.") }
        endReading()
        asking = false
        limits.cancel()
        guard let session else { return }
        self.session = nil
        scanning = false
        queue.async { session.stopRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        frames += 1
        // Check about twice a second, after the camera has had time to adjust.
        guard frames > 20, frames % 15 == 0, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &image)
        guard let image else { return }
        let lines = TextRecognition.lines(in: image)
        let found = lines.map(\.text).joined(separator: "\n")

        if let advice = TextRecognition.guidance(for: lines.map(\.box)) {
            guard Date().timeIntervalSince(lastGuidance) > 3, !Announcer.isStillSpeaking else { return }
            lastGuidance = Date()
            DispatchQueue.main.async { if self.scanning { self.report(advice) } }
            return
        }
        // Read once the same text is seen twice in a row, so the page has stopped moving.
        guard found.count >= 15, found == previousText else {
            previousText = found
            return
        }
        let thisSession = running
        DispatchQueue.main.async {
            // Stopped meanwhile, or a newer scan has started.
            guard self.scanning, thisSession != nil, self.session === thisSession else { return }
            self.stop()
            self.text = found
            self.status = String(localized: "Text found.")
            Announcer.say(found)
        }
    }

    // MARK: Files

    /// The file being read, so that a long one doesn't go on after the window is closed, a
    /// scan is started or another file is chosen: "Still reading" was said until its last
    /// page, and then its whole text, over whatever the user was doing by then.
    private var reading: Reading?

    /// The reading of one file: ended here, noticed before each page.
    private final class Reading: Sendable {
        private let wanted = OSAllocatedUnfairLock(initialState: true)
        var isWanted: Bool { wanted.withLock { $0 } }
        func end() { wanted.withLock { $0 = false } }
    }
    private var notice: StillWorking?

    private func endReading() {
        reading?.end()
        reading = nil
        notice?.done()
        notice = nil
    }

    /// Text longer than this is not said in one announcement: a 200-page scan went to
    /// VoiceOver whole. Its length is said, and where to hear it.
    static let mostSaidAtOnce = 20_000

    /// What the window shows: all of a text of ordinary length, the start of a very long
    /// one (a book in one text element stalls the window; Copy, Save and the Doc Reader
    /// still get all of it).
    static func shown(_ text: String) -> String {
        guard text.count > mostSaidAtOnce else { return text }
        return String(text.prefix(mostSaidAtOnce)) + "\n\n" + String(localized: "The rest is not shown here. Copy it, save it, or open it in the Doc Reader to have all of it.")
    }

    /// What is said when a file has been read.
    static func spoken(found: String, name: String) -> String {
        guard !found.isEmpty else { return String(localized: "No text found in \(name)") }
        guard found.count > mostSaidAtOnce else { return found }
        let words = found.split(whereSeparator: \.isWhitespace).count
        return String(localized: "Text found: about \(words) words. That is too long to say at once. Press Open in Doc Reader to listen to it, or Read Again to hear all of it.")
    }

    /// Reads the text in an image file or PDF; scanned PDF pages are recognized like photos.
    func read(_ url: URL) {
        // Ends the camera's scan as well as another file's: the text of only one is shown.
        stop()
        report(String(localized: "Reading \(url.lastPathComponent)"))
        let thisRead = Reading()
        reading = thisRead
        // Every page of a scanned PDF is recognized, which takes minutes for a long one.
        notice = StillWorking(String(localized: "Still reading…"), after: 4, every: 20)
        DispatchQueue.global(qos: .userInitiated).async {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let locked = PDFPages.isLocked(url)
            let found = locked ? "" : Self.text(in: url) { thisRead.isWanted }
            DispatchQueue.main.async {
                guard self.reading === thisRead else { return }
                self.endReading()
                guard !locked else { return self.report(PDFPages.lockedMessage) }
                self.text = found
                self.status = found.isEmpty ? String(localized: "No text found.") : String(localized: "Text found.")
                Announcer.say(Self.spoken(found: found, name: url.lastPathComponent))
            }
        }
    }

    /// The text of a file, page after page, for as long as it is `wanted`.
    static func text(in url: URL, while wanted: () -> Bool = { true }) -> String {
        if url.pathExtension.lowercased() == "pdf", let pdf = PDFDocument(url: url) {
            return (0..<pdf.pageCount).compactMap { index -> String? in autoreleasepool {
                // Each scanned page is a large picture; free it before the next one.
                guard wanted(), let page = pdf.page(at: index) else { return nil }
                let own = page.string ?? ""
                guard PDFPages.isLikelyScan(page) else { return own }
                // A scanned page: render it and recognize the text. A stamp or "Scanned
                // with ..." as its only real text was read out for the whole page.
                let recognized = PDFPages.picture(of: page).map(TextRecognition.text) ?? ""
                return PDFPages.letters(in: recognized) > PDFPages.letters(in: own) ? recognized : own
            } }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "\n\n")
        }
        return PictureFile.each(in: url, while: wanted, TextRecognition.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private func report(_ message: String) {
        status = message
        Announcer.say(message)
    }
}

struct ScanView: View {
    @ObservedObject var reader = ScanReader.shared
    @State private var choosingFile = false

    var body: some View {
        Form {
            Section {
                Text(reader.status)
                HStack {
                    Button(reader.scanning ? String(localized: "Stop Scanning") : String(localized: "Start Scanning")) {
                        reader.scanning ? reader.stop() : reader.start()
                    }
                    .keyboardShortcut(.defaultAction)
                    Button(String(localized: "Read a File…")) { choosingFile = true }
                }
            }
            if !reader.text.isEmpty {
                Section(String(localized: "Text")) {
                    Text(ScanReader.shown(reader.text)).textSelection(.enabled)
                    // Two rows: in one, the names were cut short (five buttons in a
                    // window 560 points wide, and longer names in other languages).
                    HStack {
                        Button(String(localized: "Read Again")) { Announcer.say(reader.text) }
                        Button(String(localized: "Stop Speaking")) { Announcer.stop() }
                        Button(String(localized: "Copy")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(reader.text, forType: .string)
                            Announcer.say(String(localized: "Copied"))
                        }
                    }
                    WrappingRow {
                        Button(String(localized: "Save as Text…")) { TextExport.save(reader.text, as: .text) }
                        Button(String(localized: "Save as Word…")) { TextExport.save(reader.text, as: .word) }
                        Button(String(localized: "Open in Doc Reader")) {
                            DocReaderModel.shared.load(reader.text)
                            (NSApp.delegate as? AppDelegate)?.showDocReader()
                        }
                    }
                }
            }
            Section {
                Text(String(localized: "Text is recognized on your Mac. Pictures are never saved or sent anywhere."))
                    .helpText()
            }
        }
        .formStyle(.grouped)
        .windowSize(width: 560, height: 520)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.image, .pdf]) {
            if case .success(let url) = $0 { reader.read(url) }
        }
        .onDisappear { reader.stop() }
    }
}
