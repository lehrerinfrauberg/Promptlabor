// Nimmt das Erklärvideo auf: Sprecher (say) -> Szenenlängen -> Bilder (WKWebView) -> MP4 mit Ton.
// Aufruf: aufnahme <Video-Bau-Ordner> <Promptlabor.html> <Beispielspiel.html> <ausgabe.mp4> <Arbeitsordner> [Bildanzahl zum Testen]
import Cocoa
import WebKit
import AVFoundation

struct Szene: Codable { let id: String; let sprecher: String; let text: String; let min: Double }

let args = CommandLine.arguments
let base = URL(fileURLWithPath: args[1])
let toolURL = URL(fileURLWithPath: args[2])
let spielURL = URL(fileURLWithPath: args[3])
let outURL = URL(fileURLWithPath: args[4])
let work = URL(fileURLWithPath: args[5])
let testFrames: Int? = args.count > 6 ? Int(args[6]) : nil
let fps: Int32 = 25
let OW = 1920, OH = 1080

func sprich(_ text: String, nach url: URL) throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    p.arguments = ["-v", "Anna", "-r", "178", "-o", url.path, text]
    try p.run(); p.waitUntilExit()
}

/// Eigene Aufnahmen zuordnen: Dateiname beginnt mit der Szenennummer ("01 …", "2.m4a"),
/// sonst – wenn genau so viele Dateien wie Szenen da sind – nach Aufnahmezeit sortiert.
func findeAufnahmen(_ ordner: URL, anzahl: Int) -> [URL?] {
    var ergebnis = [URL?](repeating: nil, count: anzahl)
    let endungen: Set<String> = ["qta", "m4a", "mp3", "wav", "aif", "aiff", "caf", "aac", "mp4", "mov"]
    let keys: [URLResourceKey] = [.creationDateKey]
    guard let alle = try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: keys) else { return ergebnis }
    let dateien = alle.filter { endungen.contains($0.pathExtension.lowercased()) }
    if dateien.isEmpty { print("Keine eigenen Aufnahmen gefunden – Computerstimme wird benutzt."); return ergebnis }
    var nummeriert = false
    for f in dateien {
        let ziffern = f.lastPathComponent.prefix { $0.isNumber }
        if let n = Int(ziffern), n >= 1, n <= anzahl { ergebnis[n - 1] = f; nummeriert = true }
    }
    if !nummeriert {
        if dateien.count == anzahl {
            let sortiert = dateien.sorted {
                let a = (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return a < b
            }
            for (i, f) in sortiert.enumerated() { ergebnis[i] = f }
            print("Aufnahmen ohne Nummer – nach Aufnahmezeit zugeordnet.")
        } else {
            print("ACHTUNG: \(dateien.count) Aufnahmen ohne Nummer, erwartet \(anzahl). Bitte nummerieren.")
        }
    }
    for i in 0..<anzahl where ergebnis[i] == nil { print(String(format: "Aufnahme %02d fehlt – Computerstimme als Ersatz.", i + 1)) }
    return ergebnis
}

/// Stille am Anfang/Ende abschneiden und Lautstärke angleichen. Gibt die neue Länge in Sekunden zurück.
func bereinige(_ quelle: URL, nach ziel: URL) throws -> Double {
    let ein = try AVAudioFile(forReading: quelle)
    let fmt = ein.processingFormat
    guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(ein.length)) else { return 0 }
    try ein.read(into: buf)
    let n = Int(buf.frameLength), kan = Int(fmt.channelCount), sr = fmt.sampleRate
    guard n > 0, let ch = buf.floatChannelData else { return 0 }
    var spitze: Float = 0
    for c in 0..<kan { for k in 0..<n { spitze = max(spitze, abs(ch[c][k])) } }
    guard spitze > 0 else { return 0 }
    // Lautheit in 20-ms-Fenstern, Schwelle relativ zur Spitze
    let fen = max(1, Int(sr * 0.02)), schwelle = max(0.008, spitze * 0.06)
    func laut(_ w: Int) -> Bool {
        var s: Float = 0; let a = w * fen, b = min(n, a + fen)
        for k in a..<b { for c in 0..<kan { s += ch[c][k] * ch[c][k] } }
        return sqrt(s / Float(max(1, (b - a) * kan))) > schwelle
    }
    let fenster = (n + fen - 1) / fen
    var erst = 0, letzt = fenster - 1
    while erst < fenster && !laut(erst) { erst += 1 }
    while letzt > erst && !laut(letzt) { letzt -= 1 }
    let rand = Int(sr * 0.15)
    let von = max(0, erst * fen - rand), bis = min(n, (letzt + 1) * fen + rand)
    let laenge = max(1, bis - von)
    let gain = min(4, 0.89 / spitze)
    guard let aus = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(laenge)) else { return 0 }
    aus.frameLength = AVAudioFrameCount(laenge)
    for c in 0..<kan { for k in 0..<laenge { aus.floatChannelData![c][k] = ch[c][von + k] * gain } }
    try? FileManager.default.removeItem(at: ziel)
    let datei = try AVAudioFile(forWriting: ziel, settings: fmt.settings, commonFormat: fmt.commonFormat, interleaved: fmt.isInterleaved)
    try datei.write(from: aus)
    return Double(laenge) / sr
}

func speicherePNG(_ cg: CGImage, _ url: URL) {
    let rep = NSBitmapImageRep(cgImage: cg)
    try? rep.representation(using: .png, properties: [:])?.write(to: url)
}

@MainActor final class Aufnahme {
    var web: WKWebView!
    var window: NSWindow!

    func los() async throws {
        let fm = FileManager.default
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)
        let proben = work.appendingPathComponent("proben")
        try? fm.removeItem(at: proben); try fm.createDirectory(at: proben, withIntermediateDirectories: true)

        // 1) Sprecher und Szenenlängen
        let szenen = try JSONDecoder().decode([Szene].self, from: Data(contentsOf: base.appendingPathComponent("szenen.json")))
        var dauer: [Double] = [], ton: [URL?] = []
        let eigene = findeAufnahmen(base.appendingPathComponent("Aufnahmen"), anzahl: szenen.count)
        for (i, s) in szenen.enumerated() {
            if s.sprecher.isEmpty && eigene[i] == nil { dauer.append(s.min); ton.append(nil); continue }
            let roh: URL, quelle: String
            if let e = eigene[i] { roh = e; quelle = "eigene Aufnahme " + e.lastPathComponent }
            else { roh = work.appendingPathComponent("say_\(i).aiff"); try sprich(s.sprecher, nach: roh); quelle = "Computerstimme" }
            let u = work.appendingPathComponent("ton_\(i).caf")
            let d = try bereinige(roh, nach: u)
            dauer.append(max(s.min, d + 1.3)); ton.append(u)
            print(String(format: "%02d %-11@ %5.1f s Ton -> Szene %5.1f s  (%@)", i + 1, s.id as NSString, d, dauer[i], quelle as NSString))
        }
        let gesamt = dauer.reduce(0, +)
        print(String(format: "Gesamtlänge: %.0f s", gesamt))

        // 2) Bühne laden
        var buehne = try String(contentsOf: base.appendingPathComponent("buehne.html"), encoding: .utf8)
        let tool = try String(contentsOf: toolURL, encoding: .utf8)
        let sc: [[String: Any]] = szenen.enumerated().map { ["id": $1.id, "text": $1.text, "dur": dauer[$0]] }
        let scJSON = String(data: try JSONSerialization.data(withJSONObject: sc), encoding: .utf8)!
        let toolJSON = String(data: try JSONSerialization.data(withJSONObject: [tool]), encoding: .utf8)!
        let spiel = try String(contentsOf: spielURL, encoding: .utf8)
        let spielJSON = String(data: try JSONSerialization.data(withJSONObject: [spiel]), encoding: .utf8)!
        buehne = buehne.replacingOccurrences(of: "/*__DATA__*/", with: "window.__SCENES=\(scJSON);window.__TOOL=\(toolJSON)[0];window.__TOOL2=\(spielJSON)[0];")

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 720), configuration: cfg)
        window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1280, height: 720),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = web
        window.orderFrontRegardless()
        web.loadHTMLString(buehne, baseURL: URL(string: "https://promptlabor.local/"))
        var bereit = false
        for _ in 0..<300 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if let b = try? await web.evaluateJavaScript("window.__ready === true") as? Bool, b { bereit = true; break }
        }
        guard bereit else { print("Bühne nicht bereit"); return }

        // 3) Bilder aufnehmen
        let stumm = work.appendingPathComponent("stumm.mp4")
        try? fm.removeItem(at: stumm)
        let writer = try AVAssetWriter(outputURL: stumm, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: OW, AVVideoHeightKey: OH,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000,
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: OW, kCVPixelBufferHeightKey as String: OH])
        writer.add(input)
        writer.startWriting(); writer.startSession(atSourceTime: .zero)

        let n = testFrames ?? Int(gesamt * Double(fps))
        let snap = WKSnapshotConfiguration()
        snap.snapshotWidth = NSNumber(value: OW)
        let cs = CGColorSpaceCreateDeviceRGB()
        for i in 0..<n {
            let t = Double(i) / Double(fps)
            _ = try await web.evaluateJavaScript("__frame(\(t))")
            let img = try await web.takeSnapshot(configuration: snap)
            var r = NSRect(x: 0, y: 0, width: img.size.width, height: img.size.height)
            guard let cg = img.cgImage(forProposedRect: &r, context: nil, hints: nil) else { print("Bild \(i) fehlt"); continue }
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
            guard let buf = pb else { continue }
            CVPixelBufferLockBaseAddress(buf, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: OW, height: OH, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: cs,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: OW, height: OH))
            CVPixelBufferUnlockBaseAddress(buf, [])
            adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
            if i % Int(fps * 3) == 0 {
                speicherePNG(cg, proben.appendingPathComponent(String(format: "t%04.0f.png", t)))
            }
            if i % 500 == 0 { print("Bild \(i) / \(n)") }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { print("Schreibfehler:", writer.error as Any); return }

        // 4) Ton dazumischen
        let comp = AVMutableComposition()
        let vAsset = AVURLAsset(url: stumm)
        let vTrack = try await vAsset.loadTracks(withMediaType: .video).first!
        let vDur = try await vAsset.load(.duration)
        let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try cv.insertTimeRange(CMTimeRange(start: .zero, duration: vDur), of: vTrack, at: .zero)
        let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
        var start = 0.0
        for (i, u) in ton.enumerated() {
            if let u {
                let a = AVURLAsset(url: u)
                if let at = try await a.loadTracks(withMediaType: .audio).first {
                    let d = try await a.load(.duration)
                    let pos = CMTime(seconds: start + 0.5, preferredTimescale: 600)
                    if CMTimeCompare(pos + d, vDur) <= 0 {
                        try ca.insertTimeRange(CMTimeRange(start: .zero, duration: d), of: at, at: pos)
                    }
                }
            }
            start += dauer[i]
        }
        if ca.segments.isEmpty { comp.removeTrack(ca) }
        try? fm.removeItem(at: outURL)
        try? fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset1920x1080) else { print("Kein Export"); return }
        ex.outputURL = outURL
        ex.outputFileType = .mp4
        await ex.export()
        print(ex.status == .completed ? "Fertig: \(outURL.path)" : "Exportfehler: \(String(describing: ex.error))")
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    let aufnahme = Aufnahme()
    do { try await aufnahme.los() } catch { print("Fehler:", error) }
    exit(0)
}
app.run()
