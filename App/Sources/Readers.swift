// Readers.swift — camera readers for everyday things:
//   * Barcode and QR code reader: reads QR codes (links, Wi-Fi details, text) and
//     looks up product barcodes in Open Food Facts, a free product database
//   * Medicine label reader: reads the largest text first (usually the medicine's
//     name), then the rest, and keeps reading new text as you turn the bottle
//   * Money identifier: asks Claude which banknote or coins are in the picture
// Codes and labels are read on the Mac. Only a product's barcode number is sent
// (to Open Food Facts); only the money reader sends a picture (to Anthropic), and
// only when image descriptions are allowed.

import AppKit
import AVFoundation
import CoreImage
import Vision

// MARK: - Barcodes and QR codes

enum CodeReader {
    private static let feed = CameraFeed()
    private static var timeout: DispatchWorkItem?
    private static var reminder: DispatchWorkItem?
    /// Counts runs, so a code found just as one run stops can't stop the next.
    private static var run = 0

    static var isRunning: Bool { feed.isRunning }

    static func toggle() {
        if isRunning { return stop(saying: String(localized: "Code reader off")) }
        timeout?.cancel()
        reminder?.cancel()
        run += 1
        let thisRun = run
        Tones.play(.status)
        Announcer.say(String(localized: "Looking for a code. Hold it about 20 centimeters from the camera and turn it slowly."))
        var frame = 0
        nonisolated(unsafe) var found = false
        feed.start({ pixels in
            frame += 1
            guard !found, frame % 6 == 0 else { return }
            let request = VNDetectBarcodesRequest()
            try? VNImageRequestHandler(cvPixelBuffer: pixels).perform([request])
            guard let code = request.results?.first(where: { $0.payloadStringValue?.isEmpty == false }),
                  let payload = code.payloadStringValue else { return }
            found = true
            DispatchQueue.main.async { if run == thisRun, isRunning { handle(payload, symbology: code.symbology) } }
        }, failed: { message in
            timeout?.cancel()
            reminder?.cancel()
            Announcer.say(message)
        })
        let remind = DispatchWorkItem {
            if isRunning { Announcer.say(String(localized: "Still looking. On packages, the barcode is often on the bottom or the back.")) }
        }
        reminder = remind
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: remind)
        let work = DispatchWorkItem { if isRunning { stop(saying: String(localized: "No code found. Try again with more light.")) } }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 40, execute: work)
    }

    private static func stop(saying text: String?) {
        timeout?.cancel()
        reminder?.cancel()
        feed.stop()
        if let text { Announcer.say(text) }
    }

    private static func handle(_ payload: String, symbology: VNBarcodeSymbology) {
        stop(saying: nil)
        Tones.play(.device)
        let product: Set<VNBarcodeSymbology> = [.ean13, .ean8, .upce, .itf14]
        if product.contains(symbology), payload.allSatisfy(\.isNumber) {
            // Now, while the number is being said. Copied with the answer, up to 15 seconds
            // later, it took the place of whatever had been copied meanwhile.
            copy(payload)
            Announcer.say(String(localized: "Barcode \(spaced(payload)). Looking it up."))
            lookUp(payload)
            return
        }
        copy(payload)
        Announcer.say(describe(payload))
    }

    /// What a QR code holds, in words.
    static func describe(_ payload: String) -> String {
        if payload.hasPrefix("WIFI:") {
            func field(_ key: String) -> String {
                payload.components(separatedBy: ";").first { $0.hasPrefix(key + ":") || $0.hasPrefix("WIFI:" + key + ":") }?
                    .components(separatedBy: key + ":").last ?? ""
            }
            return String(localized: "Wi-Fi network \(field("S")). The details are copied to the clipboard.")
        }
        if let url = URL(string: payload), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
           let host = url.host() {
            return String(localized: "Link to \(SitePresets.normalize(host)). Copied to the clipboard.")
        }
        if payload.lowercased().hasPrefix("mailto:") {
            return String(localized: "Email address \(String(payload.dropFirst(7))). Copied to the clipboard.")
        }
        if payload.lowercased().hasPrefix("tel:") {
            return String(localized: "Phone number \(String(payload.dropFirst(4))). Copied to the clipboard.")
        }
        return String(localized: "Code says: \(payload). Copied to the clipboard.")
    }

    /// Digits read in groups, so a long number is easy to follow.
    private static func spaced(_ digits: String) -> String {
        stride(from: 0, to: digits.count, by: 4).map {
            let start = digits.index(digits.startIndex, offsetBy: $0)
            return String(digits[start..<(digits.index(start, offsetBy: 4, limitedBy: digits.endIndex) ?? digits.endIndex)])
        }.joined(separator: " ")
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func lookUp(_ code: String) {
        guard let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=product_name,brands,quantity") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("VoiceOverAudioSplit/1.0 (https://github.com/amenathomas1997/voiceover-audio-split)", forHTTPHeaderField: "User-Agent")
        Task {
            let answer = try? await Net.data(for: request)
            let text = spoken(lookedUp(status: (answer?.1 as? HTTPURLResponse)?.statusCode, data: answer?.0))
            DispatchQueue.main.async { Announcer.say(text) }
        }
    }

    enum Lookup: Equatable {
        case found(String), unknown, unreachable
    }

    /// What an answer from the product database means. No connection, a timeout and an
    /// error on their side all ended as "the product isn't in the database", and the tin
    /// was taken for unknown when trying again would have named it.
    static func lookedUp(status: Int?, data: Data?) -> Lookup {
        guard let status, let data else { return .unreachable }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if status == 200, let text = productDescription(json?["product"] as? [String: Any]) { return .found(text) }
        // Their answer for a number they don't have: 404, or 200 with no product in it.
        if status == 404 || (status == 200 && json != nil) { return .unknown }
        return .unreachable
    }

    static func spoken(_ lookup: Lookup) -> String {
        switch lookup {
        case .found(let text): text
        case .unknown: String(localized: "The product isn't in the database. The barcode number is copied to the clipboard.")
        case .unreachable: String(localized: "Couldn't reach the product database, so try again later. The barcode number is copied to the clipboard.")
        }
    }

    /// "Wholegrain oats by Quaker, 500 g", from Open Food Facts.
    static func productDescription(_ product: [String: Any]?) -> String? {
        guard let product, let name = (product["product_name"] as? String)?.trimmingCharacters(in: .whitespaces), !name.isEmpty
        else { return nil }
        let brand = (product["brands"] as? String)?.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces) ?? ""
        // European packs add an "e" (estimated weight) after the quantity.
        let quantity = ((product["quantity"] as? String) ?? "").replacingOccurrences(of: #"\s*(e|℮)$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        var text = brand.isEmpty || name.localizedCaseInsensitiveContains(brand) ? name : String(localized: "\(name) by \(brand)")
        if !quantity.isEmpty { text += ", " + quantity }
        return text
    }
}

// MARK: - Medicine labels

enum LabelReader {
    private static let feed = CameraFeed()
    private static var stopWork: DispatchWorkItem?
    nonisolated(unsafe) private static var heard: [String] = []
    nonisolated(unsafe) private static var waiting: [String] = []
    nonisolated(unsafe) private static var lastSpoken = Date.distantPast
    private static let lock = NSLock()

    static var isRunning: Bool { feed.isRunning }

    static func toggle() {
        isRunning ? stop() : start()
    }

    private static func start() {
        stopWork?.cancel()
        lock.withLock { heard = []; waiting = [] }
        Tones.play(.status)
        Announcer.say(String(localized: "Label reader on. Hold the label about 20 centimeters from the camera and turn the bottle slowly. Run it again to stop."))
        lastSpoken = Date()
        var frame = 0
        feed.start(preset: .high, { pixels in
            frame += 1
            guard frame % 20 == 0 else { return }
            let request = TextRecognition.request()
            try? VNImageRequestHandler(cvPixelBuffer: pixels).perform([request])
            let lines = (request.results ?? []).compactMap { observation -> (String, CGRect)? in
                guard let best = observation.topCandidates(1).first, Double(best.confidence) > TextRecognition.sure,
                      best.string.trimmingCharacters(in: .whitespaces).count >= 3 else { return nil }
                return (best.string, observation.boundingBox)
            }
            add(ordered(lines))
        }, failed: { message in
            stopWork?.cancel()
            Announcer.say(message)
        })
        let work = DispatchWorkItem { if isRunning { stop() } }
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: work)
    }

    /// The largest text first (usually the name and strength), then the rest from top to bottom.
    static func ordered(_ lines: [(String, CGRect)]) -> [String] {
        guard !lines.isEmpty else { return [] }
        let largest = lines.max { $0.1.height < $1.1.height }!
        let rest = lines.filter { $0.0 != largest.0 }.sorted { $0.1.midY > $1.1.midY }
        return [largest.0] + rest.map(\.0)
    }

    /// Queues text not heard yet, and speaks it in batches so speech isn't cut off.
    private static func add(_ lines: [String]) {
        let text: String? = lock.withLock {
            for line in lines where !isHeard(line) {
                // Which of the two readings is right can't be told, so both are said, and that they differ.
                waiting.append(differsOnlyInNumbers(line, from: heard) ? String(localized: "Read again with another number: \(line)") : line)
                heard.append(line)
            }
            // Not over the lines before: a dose cut off by a warning was not said again.
            guard !waiting.isEmpty, Date().timeIntervalSince(lastSpoken) > 5, !Announcer.isStillSpeaking else { return nil }
            lastSpoken = Date()
            defer { waiting = [] }
            return waiting.joined(separator: ". ")
        }
        // A frame read just as it stopped isn't spoken after "Label reader off".
        if let text { DispatchQueue.main.async { if isRunning { Announcer.say(text) } } }
    }

    /// The same line read again, or a slightly longer or shorter reading of it, counts
    /// as heard. A new line that only contains a short one heard before ("5 mg" inside
    /// "Take 5 mg twice daily") is new.
    static func isRepeat(_ line: String, of heard: [String]) -> Bool {
        let key = normalized(line)
        return heard.contains { earlier in
            let other = normalized(earlier)
            guard other.contains(key) || key.contains(other) else { return false }
            // The numbers must be the same, as written. A partial reading "50 mg tablets" made
            // the full "250 mg tablets" a repeat of it, so the real dose was never spoken; and
            // with the digits alone compared, "2.5 mg" was a repeat of a misread "25 mg".
            guard numbers(in: line) == numbers(in: earlier) else { return false }
            return Double(min(key.count, other.count)) >= 0.8 * Double(max(key.count, other.count))
        }
    }

    private static func isHeard(_ line: String) -> Bool { isRepeat(line, of: heard) }

    static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The numbers as written, in order: "2.5" and "2,5" are one number, "1-2" is two.
    static func numbers(in text: String) -> [String] {
        text.matches(of: /[0-9]+(?:[.,][0-9]+)?/).map { $0.output.replacingOccurrences(of: ",", with: ".") }
    }

    /// Whether this is a line heard before with another number in it: a dose read in two ways.
    static func differsOnlyInNumbers(_ line: String, from heard: [String]) -> Bool {
        func words(_ text: String) -> String { text.lowercased().filter(\.isLetter) }
        let own = numbers(in: line)
        return !own.isEmpty && words(line).count >= 4
            && heard.contains { words($0) == words(line) && !numbers(in: $0).isEmpty && numbers(in: $0) != own }
    }

    private static func stop() {
        stopWork?.cancel()
        feed.stop()
        let (all, unsaid) = lock.withLock { (heard, waiting) }
        guard !all.isEmpty else { return Announcer.say(String(localized: "Label reader off. No text was found.")) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(all.joined(separator: "\n"), forType: .string)
        // What was read and not said yet comes first.
        Announcer.say((unsaid + [String(localized: "Label reader off. Everything it read is copied to the clipboard.")]).joined(separator: ". "))
    }
}

// MARK: - Money

enum MoneyReader {
    private static let feed = CameraFeed()
    /// Counts the pieces of money held up: the answer about one is not said once the next
    /// is in front of the camera, where it was taken for the answer about that. Main thread.
    private static var piece = 0

    static func identify() {
        guard !feed.isRunning else { return }
        guard AI.isReady else { return Announcer.say(AI.notReadyMessage) }
        guard Preferences.shared.allowImageUpload || AI.usesOnDevice else {
            return Announcer.say(String(localized: "Identifying money sends a camera picture to Anthropic. Allow image descriptions first: describe any image once and choose Allow."))
        }
        piece += 1
        Tones.play(.status)
        Announcer.say(String(localized: "Hold the banknote flat, about 20 centimeters from the camera."))
        var frames = 0
        var sent = false
        // A picture is sent after about three seconds. If none can be made, the camera
        // isn't left on: it had no limit, and the same command couldn't stop it either.
        let limit = (seconds: 30.0, message: String(localized: "The camera couldn't get a picture of the money, so it was turned off. Try again."))
        feed.start(preset: .high, limit: limit, { pixels in
            frames += 1
            // Give the person time to hold it up after the instruction. If a picture
            // can't be made, try the next one.
            guard frames >= 90, !sent, let jpeg = jpeg(pixels) else { return }
            sent = true
            DispatchQueue.main.async {
                feed.stop()
                Announcer.say(String(localized: "Identifying"))
                ask(jpeg)
            }
        }, failed: { Announcer.say($0) })
    }

    /// Made once: a context is costly to set up, and a frame that can't be encoded is retried.
    private static let imageContext = CIContext()

    private static func jpeg(_ pixels: CVPixelBuffer) -> Data? {
        imageContext.jpegRepresentation(of: CIImage(cvPixelBuffer: pixels), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                       options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.8])
    }

    /// Whether the value in an answer stands in the picture: every value the answer names is
    /// among the numbers read there. True for an answer without one ("no money to be seen").
    /// The AI on this Mac makes up writing it can't make out, and what a note is worth is
    /// writing (see PictureWords.swift). The numbers may be written out on either side.
    /// How many there are ("two 20 euro notes") and what they come to ("40 in total") stand
    /// on no note: the count is left out, and the total has to be that of the ones named.
    static func isBorneOut(_ answer: String, by lines: [String], locale: Locale = .current) -> Bool {
        let read = lines.reduce(into: Set<Int>()) { found, line in
            for number in numbers(in: line, locale: locale) where !number.isOnlyACount { found.insert(number.value) }
        }
        var pieces = 1, total = 0
        for number in numbers(in: answer, locale: locale) {
            if number.isCount { pieces = max(1, number.value); continue }
            if number.isOnlyACount { continue }
            if read.contains(number.value) {
                total += pieces * number.value
                pieces = 1
            } else if total == 0 || number.value != total {
                return false
            }
        }
        return true
    }

    /// A number in a text, in figures or as a word.
    struct Number: Equatable {
        var value: Int
        /// It says how many there are: "2 notes", "two 20 euro notes", "2 x 20".
        var isCount = false
        /// A word that no note or coin has on it ("three"): never a value.
        var isOnlyACount = false
    }

    /// What notes and coins are called when they are counted, in the app's languages.
    private static let piecesOfMoney: Set<String> = [
        "notes", "banknotes", "bills", "coins", "billets", "pièces", "billetes", "monedas", "scheine", "geldscheine", "banknoten", "münzen",
    ]

    /// The numbers in a text, in order. "1,000", "1.000" and "1 000" are a thousand.
    static func numbers(in text: String, locale: Locale) -> [Number] {
        let words = numberWords(for: locale)
        // Each token, and whether nothing but a space, a hyphen, an "x" or a currency sign
        // stands between it and the one before.
        var tokens: [(text: String, value: Int?, isWord: Bool, joined: Bool, priced: Bool)] = []
        var end = text.startIndex
        for match in text.matches(of: /[0-9]{1,3}(?:[.,\u{A0}\u{202F}\ ][0-9]{3})+(?![0-9])|[0-9]+|\p{L}+/) {
            let token = String(match.output), between = text[end..<match.range.lowerBound]
            let joined = between.allSatisfy { $0.isWhitespace || "-×€$£¥".contains($0) }
            end = match.range.upperBound
            // "$20 bills": with the sign before it, it is what they are worth.
            let priced = between.last.map { "€$£¥".contains($0) } ?? false
            if token.first?.isNumber == true {
                // (Nought, as in "0.50 euros", is no value of its own.)
                let value = Int(token.filter(\.isNumber)).flatMap { $0 == 0 ? nil : $0 }
                tokens.append((token, value, false, joined, priced))
            } else {
                let word = token.lowercased()
                tokens.append((word, words[word], true, joined, priced))
            }
        }
        var found: [Number] = []
        for (index, token) in tokens.enumerated() {
            guard let value = token.value else { continue }
            var next = index + 1
            // "2 x 20", "two times 20"
            if tokens.indices.contains(next), ["x", "times", "fois", "mal", "por"].contains(tokens[next].text), tokens[next].joined { next += 1 }
            let after = tokens.indices.contains(next) ? tokens[next] : nil
            // Not how far away to hold it ("about 20 centimeters from the camera").
            if !token.isWord, let after, after.joined, ["cm", "centi", "zenti", "centí", "inch", "pouce", "pulgada", "zoll"].contains(where: after.text.hasPrefix) { continue }
            let counts = value < 100 && !token.priced && !(token.joined && found.last?.isCount == true) && after.map { $0.joined && ($0.value != nil || piecesOfMoney.contains($0.text)) } == true
            found.append(Number(value: value, isCount: counts, isOnlyACount: token.isWord && ![2, 5, 10, 20, 50, 100].contains(value)))
        }
        return found
    }

    /// The numbers written out, in the user's language and in English: what notes and coins
    /// are worth, and how many there may be.
    private static func numberWords(for locale: Locale) -> [String: Int] {
        var words: [String: Int] = [:]
        for language in [locale, Locale(identifier: "en_US")] {
            let format = NumberFormatter()
            format.locale = language
            format.numberStyle = .spellOut
            // Not "one": in many languages that is "a" as well.
            for value in Array(2...10) + [20, 50] {
                if let word = format.string(from: value as NSNumber)?.lowercased() { words[word] = value }
            }
        }
        words["hundred"] = 100
        // Not "cent" in English, where it is a coin.
        switch locale.language.languageCode?.identifier {
        case "fr": words["cent"] = 100
        case "es": words["cien"] = 100
        case "de": words["hundert"] = 100; words["einhundert"] = 100
        default: break
        }
        return words
    }

    private static func ask(_ jpeg: Data) {
        let mine = piece
        let onThisMac = AI.usesOnDevice
        Task {
            let content: [[String: Any]] = [
                ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]],
                // (The AI on this Mac is not asked for the total: its answer is checked against
                // what can be read on the money, and a sum stands nowhere on it.)
                ["type": "text", "text": "Identify the money in this camera picture: the currency and the value of each banknote or coin\(onThisMac ? "" : ", and the total if there are several"). Answer in one short sentence. Write each value in figures. If no money is visible or you're not sure, say so and suggest how to hold it."],
            ]
            var answer: String
            do {
                answer = try await Claude.send([["role": "user", "content": content]]).text
                if onThisMac {
                    let read = await Task.detached { () -> [String] in
                        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
                              let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return [] }
                        return TextRecognition.lines(in: picture).map(\.text)
                    }.value
                    if !isBorneOut(answer, by: read) {
                        log("Money: the value named isn't among the numbers that could be read.")
                        answer = String(localized: "Not sure: \(answer) I can't read that number on it, so don't rely on this. Hold it closer and flatter, with more light, and try again.")
                    }
                }
            } catch let failure as Claude.Failure {
                answer = failure.message
            } catch {
                answer = String(localized: "The request failed.")
            }
            let said = answer
            await MainActor.run { if piece == mine { Announcer.say(said) } }
        }
    }
}
