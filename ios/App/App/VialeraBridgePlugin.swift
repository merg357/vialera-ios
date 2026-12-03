import Foundation
import UIKit
import WebKit
import Capacitor
import UserNotifications
import HealthKit
import QuickLook
import UniformTypeIdentifiers
import Compression

/// VialeraBridge — iOS counterpart of the Android shell's `AndroidBridge`
/// (pepvault MainActivity.java + Billing/Reminders/HealthConnect/PdfShare).
/// A document-start user script (installed in `load()`) defines
/// `window.AndroidBridge` with the exact JS-facing names/signatures the
/// shipped web core already calls, so the core runs with only the three
/// approved iOS cuts (promo entry, reconstitution calculator, Prices &
/// Vendors) applied to its HTML.
///
/// Synchronous-return bridge methods on Android (readPhotoData,
/// savePhotoData, readLabFileData, saveLabFile, exportPhotosZip, hcStatus,
/// billingState, notifGranted) cannot be synchronous through the Capacitor
/// promise bridge, so the shim serves them from a JS-side mirror of the
/// native file store: every mutation flows through the shim (which updates
/// the mirror immediately and forwards to native for persistence), and
/// native seeds the mirror at document start and after camera captures and
/// zip imports. The mirror and the native store are the same data.
@objc(VialeraBridgePlugin)
public class VialeraBridgePlugin: CAPPlugin, CAPBridgedPlugin,
    UNUserNotificationCenterDelegate, UIDocumentPickerDelegate,
    UIImagePickerControllerDelegate, UINavigationControllerDelegate,
    QLPreviewControllerDataSource {

    public let identifier = "VialeraBridgePlugin"
    public let jsName = "VialeraBridge"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "sharePdf", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "saveTextFile", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncReminders", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pvSaveFile", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pvDeleteFile", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "exportPhotosZip", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "capturePhoto", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "captureLabelPhoto", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pickImportPhotosZip", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openLabFile", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "requestNotifications", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncPermStatus", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openExactSettings", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hcConnect", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hcSummary", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hcRefreshStatus", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "billingBuy", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "billingRefresh", returnType: CAPPluginReturnPromise)
    ]

    // MARK: - JS shim (document start)

    private static let shimJS = #"""
(function(){
  if (window.AndroidBridge) return;
  function plugin(){ return window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.VialeraBridge; }
  function callNative(name, opts){ var p = plugin(); if (p && p[name]) { try { var r = p[name](opts || {}); if (r && r.catch) r.catch(function(){}); } catch(e){} } }
  // JS-side mirror of the native photo/lab file store (see plugin header).
  window.__pvFiles = {};
  window.__pvSeed = function(map){ if (map) { for (var k in map) window.__pvFiles[k] = map[k]; } };
  window.__pvSeedOne = function(id, dataUrl){ if (id) { if (dataUrl) window.__pvFiles[id] = dataUrl; else delete window.__pvFiles[id]; } };
  window.__pvNotif = { granted: false };
  window.__pvHcStatus = '';
  window.__pvBillingState = '';
  window.AndroidBridge = {
    sharePdf: function(title, text){ callNative('sharePdf', {title: title, text: text}); },
    saveTextFile: function(name, content){ callNative('saveTextFile', {name: name, content: content}); },
    syncReminders: function(json){ callNative('syncReminders', {json: json}); },
    savePhotoData: function(id, dataUrl){ window.__pvFiles[id] = dataUrl; callNative('pvSaveFile', {id: id, dataUrl: dataUrl, kind: 'photo'}); return 'ok'; },
    readPhotoData: function(id){ return window.__pvFiles[id] || ''; },
    deletePhoto: function(id){ delete window.__pvFiles[id]; callNative('pvDeleteFile', {id: id}); },
    saveLabFile: function(id, dataUrl, mime){ window.__pvFiles[id] = dataUrl; callNative('pvSaveFile', {id: id, dataUrl: dataUrl, kind: 'lab', mime: mime || ''}); return 'ok'; },
    readLabFileData: function(id){ return window.__pvFiles[id] || ''; },
    openLabFile: function(id){ callNative('openLabFile', {id: id}); },
    deleteLabFile: function(id){ delete window.__pvFiles[id]; callNative('pvDeleteFile', {id: id}); },
    capturePhoto: function(){ callNative('capturePhoto', {}); },
    captureLabelPhoto: function(){ callNative('captureLabelPhoto', {}); },
    exportPhotosZip: function(){
      var n = Object.keys(window.__pvFiles).length;
      if (!n) return 'No photos to export yet.';
      callNative('exportPhotosZip', {});
      return 'Exported ' + n + ' photo(s) to vialera-photos.zip in the Vialera folder. Restore a backup file too — it holds each photo\u2019s date and note.';
    },
    pickImportPhotosZip: function(){ callNative('pickImportPhotosZip', {}); },
    notifGranted: function(){ callNative('syncPermStatus', {}); return !!window.__pvNotif.granted; },
    requestNotifications: function(){ callNative('requestNotifications', {}); },
    canExact: function(){ return true; },
    openExactSettings: function(){ callNative('openExactSettings', {}); },
    hcStatus: function(){ callNative('hcRefreshStatus', {}); return window.__pvHcStatus || '{"available":false,"steps":false,"weight":false,"sleep":false}'; },
    hcConnect: function(){ callNative('hcConnect', {}); },
    hcSummary: function(){ callNative('hcSummary', {}); },
    billingBuy: function(id){ callNative('billingBuy', {id: id}); },
    billingRefresh: function(){ callNative('billingRefresh', {}); },
    billingState: function(){ return window.__pvBillingState || '{"status":"unavailable","owned":[],"products":{},"debug":"no-billing"}'; }
  };
})();
"""#

    // MARK: - State

    private let store = StoreKitManager()
    private let healthStore = HKHealthStore()
    private var pendingProtocol: String?
    private var pendingTarget: String?
    private var pageReady = false
    private var captureKind: String? // "photo" | "label"
    private var previewURL: URL?

    private var photosDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent("photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private var exportsDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent("exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // MARK: - Load

    override public func load() {
        if let webView = bridge?.webView {
            let ucs = webView.configuration.userContentController
            ucs.addUserScript(WKUserScript(source: VialeraBridgePlugin.shimJS,
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
            // Seed the file mirror + HealthKit status at document start.
            let seed = seedScript()
            ucs.addUserScript(WKUserScript(source: seed,
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        UNUserNotificationCenter.current().delegate = self
        registerReminderCategory()

        store.onState = { [weak self] json in self?.pushBilling(json) }
        store.onToast = { [weak self] msg in self?.toast(msg) }
        store.refresh()
        refreshNotifCache()
        resyncRemindersFromStore()

        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.pageReady = true
            self?.deliverPending()
        }
        // Mirror Android's onPageFinished billing push (plus a later repeat):
        // if StoreKit answered before the page defined __onBilling, the push
        // is a no-op and these retries deliver the state.
        for delay in [2.0, 5.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.pushBilling(self.store.stateJSON())
            }
        }
    }

    @objc private func appDidBecomeActive() {
        refreshNotifCache()
        pushBilling(store.stateJSON())
        deliverPending()
    }

    private func eval(_ js: String) {
        DispatchQueue.main.async { [weak self] in
            self?.bridge?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func toast(_ msg: String) {
        DispatchQueue.main.async { [weak self] in
            guard let vc = self?.bridge?.viewController else { return }
            let alert = UIAlertController(title: nil, message: msg, preferredStyle: .alert)
            vc.present(alert, animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { alert.dismiss(animated: true) }
        }
    }

    // MARK: - File store (Android: app-private photos dir, photos + labs share it)

    private func mime(forExt ext: String) -> String {
        switch ext.lowercased() {
        case ".pdf": return "application/pdf"
        case ".png": return "image/png"
        default: return "image/jpeg"
        }
    }

    private func photoFile(_ id: String) -> URL? {
        for ext in [".jpg", ".png"] {
            let f = photosDir.appendingPathComponent(id + ext)
            if FileManager.default.fileExists(atPath: f.path) { return f }
        }
        return nil
    }

    private func labFile(_ id: String) -> URL? {
        for ext in [".pdf", ".png", ".jpg"] {
            let f = photosDir.appendingPathComponent(id + ext)
            if FileManager.default.fileExists(atPath: f.path) { return f }
        }
        return nil
    }

    private func dataURL(forFile f: URL) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: f.path),
              let size = attrs[.size] as? NSNumber, size.int64Value > 0, size.int64Value <= 12_000_000,
              let data = try? Data(contentsOf: f) else { return nil }
        let ext = "." + f.pathExtension
        return "data:\(mime(forExt: ext));base64,\(data.base64EncodedString())"
    }

    private func seedScript() -> String {
        var map: [String: String] = [:]
        if let files = try? FileManager.default.contentsOfDirectory(at: photosDir, includingPropertiesForKeys: nil) {
            for f in files {
                let id = f.deletingPathExtension().lastPathComponent
                if let du = dataURL(forFile: f) { map[id] = du }
            }
        }
        var parts: [String] = []
        if let data = try? JSONSerialization.data(withJSONObject: map),
           let s = String(data: data, encoding: .utf8) {
            parts.append("window.__pvSeed&&window.__pvSeed(\(s));")
        }
        parts.append("window.__pvHcStatus=\(jsStringLiteral(hcStatusJSON()));")
        return parts.joined(separator: "\n")
    }

    private func jsStringLiteral(_ s: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [s]),
              let arr = String(data: data, encoding: .utf8),
              arr.count >= 2 else { return "\"\"" }
        return String(arr.dropFirst().dropLast())
    }

    @objc func pvSaveFile(_ call: CAPPluginCall) {
        guard let id = call.getString("id"), let dataUrl = call.getString("dataUrl"),
              let comma = dataUrl.firstIndex(of: ",") else { call.resolve(); return }
        let head = String(dataUrl[..<comma])
        let mimeIn = call.getString("mime") ?? ""
        let kind = call.getString("kind") ?? "photo"
        let ext: String
        if kind == "lab" {
            if mimeIn.contains("pdf") || head.contains("application/pdf") { ext = ".pdf" }
            else if mimeIn.contains("png") || head.contains("image/png") { ext = ".png" }
            else { ext = ".jpg" }
        } else {
            ext = head.contains("image/png") ? ".png" : ".jpg"
        }
        let b64 = String(dataUrl[dataUrl.index(after: comma)...])
        if let data = Data(base64Encoded: b64) {
            // Replace any sibling with a different extension (Android writes one file per id).
            for e in [".jpg", ".png", ".pdf"] where e != ext {
                try? FileManager.default.removeItem(at: photosDir.appendingPathComponent(id + e))
            }
            try? data.write(to: photosDir.appendingPathComponent(id + ext), options: .atomic)
        }
        call.resolve()
    }

    @objc func pvDeleteFile(_ call: CAPPluginCall) {
        guard let id = call.getString("id") else { call.resolve(); return }
        for e in [".jpg", ".png", ".pdf"] {
            try? FileManager.default.removeItem(at: photosDir.appendingPathComponent(id + e))
        }
        call.resolve()
    }

    // MARK: - Exports (Android: saveTextFile / PdfShare.share)

    private func sanitize(_ name: String?) -> String {
        let raw = (name ?? "").trimmingCharacters(in: .whitespaces)
        let safe = raw.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        return safe.isEmpty ? "vialera-export.txt" : safe
    }

    private func presentShare(_ url: URL) {
        DispatchQueue.main.async { [weak self] in
            guard let vc = self?.bridge?.viewController else { return }
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = vc.view
            vc.present(sheet, animated: true)
        }
    }

    @objc func saveTextFile(_ call: CAPPluginCall) {
        let name = sanitize(call.getString("name"))
        let content = call.getString("content") ?? ""
        let url = exportsDir.appendingPathComponent(name)
        do {
            try Data(content.utf8).write(to: url, options: .atomic)
            presentShare(url)
            call.resolve(["saved": name])
        } catch { call.reject("export failed: \(error.localizedDescription)") }
    }

    @objc func sharePdf(_ call: CAPPluginCall) {
        let title = call.getString("title") ?? "Vialera summary"
        let text = call.getString("text") ?? ""
        let url = exportsDir.appendingPathComponent("pepvault-summary.pdf")
        do {
            try renderPDF(title: title, text: text).write(to: url, options: .atomic)
            presentShare(url)
            call.resolve()
        } catch {
            toast("Could not build the PDF: \(error.localizedDescription)")
            call.reject("pdf failed")
        }
    }

    /// Same layout as Android PdfShare: A4, 48pt margins, 13pt bold title and
    /// section lines ("== X =="), 10.5pt body, greedy word wrap.
    private func renderPDF(title: String, text: String) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let margin: CGFloat = 48
        let maxW = page.width - 2 * margin
        let bodyFont = UIFont.systemFont(ofSize: 10.5)
        let headFont = UIFont.boldSystemFont(ofSize: 13)
        func wrap(_ line: String, font: UIFont) -> [String] {
            if line.isEmpty { return [""] }
            var out: [String] = []
            var cur = ""
            for word in line.split(separator: " ", omittingEmptySubsequences: false) {
                let cand = cur.isEmpty ? String(word) : cur + " " + word
                if (cand as NSString).size(withAttributes: [.font: font]).width <= maxW || cur.isEmpty {
                    cur = cand
                } else { out.append(cur); cur = String(word) }
            }
            out.append(cur)
            return out
        }
        var lines: [(String, Bool)] = [] // (text, isSection)
        for raw in text.components(separatedBy: "\n") {
            let isSection = raw.hasPrefix("== ") && raw.hasSuffix(" ==")
            for piece in wrap(raw, font: isSection ? headFont : bodyFont) { lines.append((piece, isSection)) }
        }
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        return renderer.pdfData { ctx in
            var i = 0
            var pageNo = 0
            while i < lines.count {
                ctx.beginPage()
                pageNo += 1
                var y = margin
                if pageNo == 1 {
                    (title as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: [.font: headFont])
                    y += 22
                }
                while i < lines.count && y < page.height - margin {
                    let (ln, isSection) = lines[i]; i += 1
                    if ln.isEmpty { y += 8; continue }
                    (ln as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: [.font: isSection ? headFont : bodyFont])
                    y += isSection ? 20 : 14.5
                }
            }
        }
    }

    // MARK: - Zip export / import

    @objc func exportPhotosZip(_ call: CAPPluginCall) {
        let files = (try? FileManager.default.contentsOfDirectory(at: photosDir, includingPropertiesForKeys: nil)) ?? []
        let items: [(String, Data)] = files.compactMap { f in
            guard f.hasDirectoryPath == false, let d = try? Data(contentsOf: f) else { return nil }
            return (f.lastPathComponent, d)
        }
        let url = exportsDir.appendingPathComponent("vialera-photos.zip")
        if let zip = ZipArchive.build(items) { try? zip.write(to: url, options: .atomic); presentShare(url) }
        call.resolve()
    }

    @objc func pickImportPhotosZip(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let vc = self?.bridge?.viewController else { return }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.zip, UTType.data], asCopy: true)
            picker.delegate = self
            picker.allowsMultipleSelection = false
            vc.present(picker, animated: true)
        }
        call.resolve()
    }

    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, let data = try? Data(contentsOf: url) else { eval("window.__pvPhotosImported&&window.__pvPhotosImported(0)"); return }
        let entries = ZipArchive.extract(data)
        var count = 0
        let nameOK = try! NSRegularExpression(pattern: "^[A-Za-z0-9._-]+\\.(jpg|jpeg|png|pdf)$", options: [.caseInsensitive])
        for (name, bytes) in entries {
            let base = (name as NSString).lastPathComponent
            guard nameOK.firstMatch(in: base, range: NSRange(base.startIndex..., in: base)) != nil else { continue }
            let dest = photosDir.appendingPathComponent(base)
            if (try? bytes.write(to: dest, options: .atomic)) != nil {
                count += 1
                if let du = dataURL(forFile: dest) {
                    let id = dest.deletingPathExtension().lastPathComponent
                    eval("window.__pvSeedOne&&window.__pvSeedOne(\(jsStringLiteral(id)),\(jsStringLiteral(du)))")
                }
            }
        }
        eval("window.__pvPhotosImported&&window.__pvPhotosImported(\(count))")
    }

    public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        eval("window.__pvPhotosImported&&window.__pvPhotosImported(0)")
    }

    // MARK: - Camera capture (Android: capturePhoto / captureLabelPhoto)

    private func startCapture(kind: String) {
        captureKind = kind
        DispatchQueue.main.async { [weak self] in
            guard let vc = self?.bridge?.viewController else { return }
            let picker = UIImagePickerController()
            picker.delegate = self
            picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
            vc.present(picker, animated: true)
        }
    }

    @objc func capturePhoto(_ call: CAPPluginCall) { startCapture(kind: "photo"); call.resolve() }
    @objc func captureLabelPhoto(_ call: CAPPluginCall) { startCapture(kind: "label"); call.resolve() }

    public func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let kind = captureKind ?? "photo"
        captureKind = nil
        picker.dismiss(animated: true)
        let callback = kind == "label" ? "__pvOnLabelCapture" : "__pvOnCapture"
        guard let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.92) else {
            eval("window.\(callback)&&window.\(callback)('')")
            return
        }
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        let id = (kind == "label" ? "lab-" : "cap-") + String(ms)
        let dest = photosDir.appendingPathComponent(id + ".jpg")
        do {
            try data.write(to: dest, options: .atomic)
            let du = "data:image/jpeg;base64,\(data.base64EncodedString())"
            eval("window.__pvSeedOne&&window.__pvSeedOne(\(jsStringLiteral(id)),\(jsStringLiteral(du)))")
            eval("window.\(callback)&&window.\(callback)(\(jsStringLiteral(id)))")
        } catch {
            eval("window.\(callback)&&window.\(callback)('')")
        }
    }

    public func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        let kind = captureKind ?? "photo"
        captureKind = nil
        picker.dismiss(animated: true)
        let callback = kind == "label" ? "__pvOnLabelCapture" : "__pvOnCapture"
        eval("window.\(callback)&&window.\(callback)('')")
    }

    // MARK: - Lab file open (Android: ACTION_VIEW chooser)

    @objc func openLabFile(_ call: CAPPluginCall) {
        guard let id = call.getString("id") else { call.resolve(); return }
        guard let f = labFile(id) else { toast("That report file is missing."); call.resolve(); return }
        previewURL = f
        DispatchQueue.main.async { [weak self] in
            guard let vc = self?.bridge?.viewController, let self else { return }
            let ql = QLPreviewController()
            ql.dataSource = self
            if QLPreviewController.canPreview(f as QLPreviewItem) {
                vc.present(ql, animated: true)
            } else {
                self.presentShare(f)
            }
        }
        call.resolve()
    }

    public func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    public func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        (previewURL ?? exportsDir) as NSURL
    }

    // MARK: - Billing glue (Android: billingBuy / billingRefresh / push on page finish)

    private func pushBilling(_ json: String) {
        eval("window.__pvBillingState=\(jsStringLiteral(json));window.__onBilling&&window.__onBilling(\(json))")
    }

    @objc func billingBuy(_ call: CAPPluginCall) {
        if let id = call.getString("id") { store.buy(id) }
        call.resolve()
    }

    @objc func billingRefresh(_ call: CAPPluginCall) {
        store.refresh()
        call.resolve()
    }
}

// MARK: - Notification permission (Android: notifGranted / requestNotifications / canExact)

extension VialeraBridgePlugin {
    fileprivate func refreshNotifCache() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let granted: Bool
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: granted = true
            default: granted = false
            }
            self?.eval("window.__pvNotif&&(window.__pvNotif.granted=\(granted))")
        }
    }

    @objc func syncPermStatus(_ call: CAPPluginCall) {
        refreshNotifCache()
        call.resolve()
    }

    @objc func requestNotifications(_ call: CAPPluginCall) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            self?.refreshNotifCache()
            self?.eval("window.__pvPermResult&&window.__pvPermResult(\(granted))")
        }
        call.resolve()
    }

    /// iOS local notifications are exact by nature; the closest settings
    /// surface for the Android "exact alarm" row is the app's own settings.
    @objc func openExactSettings(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
        call.resolve()
    }

    fileprivate func registerReminderCategory() {
        let snooze = UNNotificationAction(identifier: "VIALERA_SNOOZE", title: "Snooze 15 min", options: [])
        let log = UNNotificationAction(identifier: "VIALERA_LOG", title: "Log it", options: [.foreground])
        let cat = UNNotificationCategory(identifier: "VIALERA_REM", actions: [snooze, log],
                                         intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([cat])
    }

    fileprivate func deliverPending() {
        guard pageReady else { return }
        if let pid = pendingProtocol {
            pendingProtocol = nil
            eval("window.__pvReminderLog&&window.__pvReminderLog(\(jsStringLiteral(pid)))")
        } else if let t = pendingTarget {
            pendingTarget = nil
            eval("window.__pvReminderNav&&window.__pvReminderNav(\(jsStringLiteral(t)))")
        }
    }

    // UNUserNotificationCenterDelegate

    public func userNotificationCenter(_ center: UNUserNotificationCenter,
                                       willPresent notification: UNNotification,
                                       withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // A dose reminder fired while the app is open: re-arm its next
        // occurrence, like the Android receiver does at fire time.
        let id = notification.request.identifier
        if id.hasPrefix("rem-") { rearmDose(afterFiring: id) }
        if #available(iOS 14.0, *) { completionHandler([.banner, .list, .sound]) }
        else { completionHandler([.alert, .sound]) }
    }

    public func userNotificationCenter(_ center: UNUserNotificationCenter,
                                       didReceive response: UNNotificationResponse,
                                       withCompletionHandler completionHandler: @escaping () -> Void) {
        let req = response.notification.request
        let info = req.content.userInfo
        if response.actionIdentifier == "VIALERA_SNOOZE" {
            if let key = info["key"] as? String {
                scheduleSnooze(key: key, content: req.content)
            }
        } else {
            if let pid = info["protocolId"] as? String, !pid.isEmpty {
                pendingProtocol = pid
            } else if let t = info["target"] as? String, !t.isEmpty {
                pendingTarget = t
            }
            if req.identifier.hasPrefix("rem-") { rearmDose(afterFiring: req.identifier) }
            deliverPending()
        }
        completionHandler()
    }
}

// MARK: - Reminder engine (port of Reminders.java)

private struct DoseEntry {
    var key = "", name = "", peptide = "", time = "08:00", sched = "daily"
    var start = "", end = "", ndays = 2, days = "", protocolId = ""
    init(_ d: [String: Any]) {
        key = d["key"] as? String ?? ""
        name = d["name"] as? String ?? ""
        peptide = d["peptide"] as? String ?? ""
        time = d["time"] as? String ?? "08:00"
        sched = d["sched"] as? String ?? "daily"
        start = d["start"] as? String ?? ""
        end = d["end"] as? String ?? ""
        ndays = (d["ndays"] as? NSNumber)?.intValue ?? 2
        days = d["days"] as? String ?? ""
        protocolId = d["protocolId"] as? String ?? ""
    }
}

private struct LowVial {
    var vialId = "", peptide = "", reorderDate = ""
    init(_ d: [String: Any]) {
        vialId = d["vialId"] as? String ?? ""
        peptide = d["peptide"] as? String ?? ""
        reorderDate = d["reorderDate"] as? String ?? ""
    }
}

extension VialeraBridgePlugin {
    private static let dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    @objc func syncReminders(_ call: CAPPluginCall) {
        guard let json = call.getString("json"),
              let data = json.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { call.resolve(); return }
        let rems = (root["reminders"] as? [[String: Any]] ?? []).map(DoseEntry.init)
        let lows = (root["lowvials"] as? [[String: Any]] ?? []).map(LowVial.init)
        UserDefaults.standard.set(json, forKey: "pv.reminders.sync")
        applySchedule(reminders: rems, lowvials: lows)
        call.resolve()
    }

    fileprivate func resyncRemindersFromStore() {
        guard let json = UserDefaults.standard.string(forKey: "pv.reminders.sync"),
              let data = json.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        let rems = (root["reminders"] as? [[String: Any]] ?? []).map(DoseEntry.init)
        let lows = (root["lowvials"] as? [[String: Any]] ?? []).map(LowVial.init)
        applySchedule(reminders: rems, lowvials: lows)
    }

    private func storedEntries() -> [DoseEntry] {
        guard let json = UserDefaults.standard.string(forKey: "pv.reminders.sync"),
              let data = json.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        return (root["reminders"] as? [[String: Any]] ?? []).map(DoseEntry.init)
    }

    private func applySchedule(reminders: [DoseEntry], lowvials: [LowVial]) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ours = requests.map { $0.identifier }.filter {
                $0.hasPrefix("rem-") || $0.hasPrefix("low-")
            }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            for e in reminders { self.armDose(e) }
            for v in lowvials { self.armLow(v) }
        }
    }

    /// Arm the next TWO occurrences (iOS gives no fire-time code execution in
    /// the background like Android's receiver; the second occurrence covers a
    /// cycle the user never interacts with, and every sync/app start re-arms).
    private func armDose(_ e: DoseEntry) {
        let center = UNUserNotificationCenter.current()
        var from = Date()
        for n in 0..<2 {
            guard let t = nextOccurrence(e, after: from) else { return }
            let content = UNMutableNotificationContent()
            content.title = e.name.isEmpty ? e.peptide : e.name
            content.body = "Time to take your \(e.peptide)"
            content.sound = .default
            content.categoryIdentifier = "VIALERA_REM"
            content.userInfo = ["key": e.key, "protocolId": e.protocolId]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(t.timeIntervalSinceNow, 1), repeats: false)
            let req = UNNotificationRequest(identifier: "rem-\(e.key)#\(n)", content: content, trigger: trigger)
            center.add(req)
            from = t
        }
    }

    private func rearmDose(afterFiring identifier: String) {
        // identifier: rem-<key>#<n>
        guard let hash = identifier.lastIndex(of: "#") else { return }
        let key = String(identifier[identifier.index(identifier.startIndex, offsetBy: 4)..<hash])
        guard let e = storedEntries().first(where: { $0.key == key }) else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
        armDose(e)
    }

    private func scheduleSnooze(key: String, content: UNNotificationContent) {
        let mutable = content.mutableCopy() as! UNMutableNotificationContent
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 15 * 60, repeats: false)
        let req = UNNotificationRequest(identifier: "remsnz-\(key)", content: mutable, trigger: trigger)
        UNUserNotificationCenter.current().add(req)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["rem-\(key)#0", "rem-\(key)#1"])
    }

    private func armLow(_ v: LowVial) {
        guard let d = VialeraBridgePlugin.dayFmt.date(from: v.reorderDate) else { return }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: d)
        comps.hour = 9; comps.minute = 0
        guard let triggerDate = Calendar.current.date(from: comps) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Running low: \(v.peptide)"
        content.body = "Reorder by \(v.reorderDate)"
        content.sound = .default
        content.userInfo = ["target": "vials"]
        let center = UNUserNotificationCenter.current()
        if triggerDate > Date() {
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: triggerDate.timeIntervalSinceNow, repeats: false)
            center.add(UNNotificationRequest(identifier: "low-\(v.vialId)", content: content, trigger: trigger))
        } else {
            // Already crossed: fire once per vial per reorder date (Android flag).
            let flags = UserDefaults.standard.dictionary(forKey: "pv.lowNotified") as? [String: String] ?? [:]
            if flags[v.vialId] == v.reorderDate { return }
            var updated = flags; updated[v.vialId] = v.reorderDate
            UserDefaults.standard.set(updated, forKey: "pv.lowNotified")
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            center.add(UNNotificationRequest(identifier: "low-\(v.vialId)", content: content, trigger: trigger))
        }
    }

    // Due-day logic: mirrors Reminders.dueOn exactly.
    private func dueOn(_ e: DoseEntry, _ day: Date) -> Bool {
        let cal = Calendar.current
        let d = cal.startOfDay(for: day)
        let start = e.start.isEmpty ? nil : VialeraBridgePlugin.dayFmt.date(from: e.start).map { cal.startOfDay(for: $0) }
        let end = e.end.isEmpty ? nil : VialeraBridgePlugin.dayFmt.date(from: e.end).map { cal.startOfDay(for: $0) }
        if let s = start, d < s { return false }
        if let en = end, d > en { return false }
        let anchor = start ?? d
        let diff = cal.dateComponents([.day], from: anchor, to: d).day ?? -1
        if diff < 0 { return false }
        // Java DayOfWeek (Mon=1..Sun=7) from Calendar weekday (Sun=1..Sat=7).
        func javaWeekday(_ date: Date) -> Int { ((cal.component(.weekday, from: date) + 5) % 7) + 1 }
        switch e.sched {
        case "daily": return true
        case "eod": return diff % 2 == 0
        case "weekly": return javaWeekday(d) == javaWeekday(anchor)
        case "twiceweekly": let w = javaWeekday(d); return w == 1 || w == 4
        case "weekdays": let w = javaWeekday(d); return w != 6 && w != 7
        case "5on2off": return (diff % 7) < 5
        case "ndays": let n = max(e.ndays, 1); return diff % n == 0
        case "custom":
            let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
            let want = names[javaWeekday(d) - 1]
            return e.days.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.contains(want)
        default: return true
        }
    }

    private func nextOccurrence(_ e: DoseEntry, after from: Date) -> Date? {
        let parts = e.time.split(separator: ":")
        let hh = parts.count > 0 ? Int(parts[0]) ?? 8 : 8
        let mm = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for off in 0..<370 {
            guard let d = cal.date(byAdding: .day, value: off, to: today) else { continue }
            if !dueOn(e, d) { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: d)
            comps.hour = hh; comps.minute = mm; comps.second = 0
            if let cand = cal.date(from: comps), cand > from { return cand }
        }
        return nil
    }
}

// MARK: - HealthKit (port of HealthConnect.java — read-only, on-device)

extension VialeraBridgePlugin {
    fileprivate func hcTypes() -> (steps: HKQuantityType, weight: HKQuantityType, sleep: HKCategoryType) {
        (HKObjectType.quantityType(forIdentifier: .stepCount)!,
         HKObjectType.quantityType(forIdentifier: .bodyMass)!,
         HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!)
    }

    fileprivate func hcStatusJSON() -> String {
        let t = hcTypes()
        let obj: [String: Any] = [
            "available": HKHealthStore.isHealthDataAvailable(),
            "steps": healthStore.authorizationStatus(for: t.steps) == .sharingAuthorized,
            "weight": healthStore.authorizationStatus(for: t.weight) == .sharingAuthorized,
            "sleep": healthStore.authorizationStatus(for: t.sleep) == .sharingAuthorized
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let s = String(data: data, encoding: .utf8) else {
            return "{\"available\":false,\"steps\":false,\"weight\":false,\"sleep\":false}"
        }
        return s
    }

    @objc func hcRefreshStatus(_ call: CAPPluginCall) {
        eval("window.__pvHcStatus=\(jsStringLiteral(hcStatusJSON()))")
        call.resolve()
    }

    @objc func hcConnect(_ call: CAPPluginCall) {
        guard HKHealthStore.isHealthDataAvailable() else {
            eval("window.__pvHcOpened&&window.__pvHcOpened('settings')")
            call.resolve()
            return
        }
        let t = hcTypes()
        healthStore.requestAuthorization(toShare: [], read: [t.steps, t.weight, t.sleep]) { [weak self] _, _ in
            self?.eval("window.__pvHcOpened&&window.__pvHcOpened('request')")
            if let s = self { s.eval("window.__pvHcStatus=\(s.jsStringLiteral(s.hcStatusJSON()))") }
        }
        call.resolve()
    }

    @objc func hcSummary(_ call: CAPPluginCall) {
        call.resolve()
        guard HKHealthStore.isHealthDataAvailable() else {
            eval("window.__pvHealth&&window.__pvHealth({\"state\":\"unavailable\"})")
            return
        }
        let t = hcTypes()
        let grantedSteps = healthStore.authorizationStatus(for: t.steps) == .sharingAuthorized
        let grantedWeight = healthStore.authorizationStatus(for: t.weight) == .sharingAuthorized
        let grantedSleep = healthStore.authorizationStatus(for: t.sleep) == .sharingAuthorized
        guard grantedSteps || grantedWeight || grantedSleep else {
            eval("window.__pvHealth&&window.__pvHealth({\"state\":\"noperm\"})")
            return
        }
        let now = Date()
        let start = Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now
        let pred = HKQuery.predicateForSamples(withStart: start, end: now, options: [])
        var out: [String: Any] = [:]
        let group = DispatchGroup()

        if grantedSteps {
            group.enter()
            let q = HKStatisticsQuery(quantityType: t.steps, quantitySamplePredicate: pred,
                                      options: .cumulativeSum) { _, stats, _ in
                if let sum = stats?.sumQuantity() {
                    out["stepsTotal"] = Int(sum.doubleValue(for: .count()))
                    out["stepsDays"] = 7
                }
                group.leave()
            }
            healthStore.execute(q)
        }
        if grantedWeight {
            group.enter()
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let q = HKSampleQuery(sampleType: t.weight, predicate: pred, limit: 100,
                                  sortDescriptors: [sort]) { _, samples, _ in
                if let last = (samples as? [HKQuantitySample])?.first {
                    let kg = last.quantity.doubleValue(for: .gramUnit(with: .kilo))
                    out["weightLb"] = (kg * 2.20462 * 10).rounded() / 10
                    out["weightWhen"] = VialeraBridgePlugin.dayFmt.string(from: last.startDate)
                }
                group.leave()
            }
            healthStore.execute(q)
        }
        if grantedSleep {
            group.enter()
            let q = HKSampleQuery(sampleType: t.sleep, predicate: pred, limit: 200,
                                  sortDescriptors: nil) { _, samples, _ in
                if let list = samples as? [HKCategorySample] {
                    let asleep = list.filter { $0.value != HKCategoryValueSleepAnalysis.inBed.rawValue
                        && $0.value != HKCategoryValueSleepAnalysis.awake.rawValue }
                    let mins = asleep.reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) / 60 }
                    out["sleepHours"] = (mins / 6).rounded() / 10
                    out["sleepSessions"] = asleep.count
                }
                group.leave()
            }
            healthStore.execute(q)
        }
        group.notify(queue: .main) { [weak self] in
            out["state"] = "ok"
            guard let data = try? JSONSerialization.data(withJSONObject: out),
                  let s = String(data: data, encoding: .utf8) else { return }
            self?.eval("window.__pvHealth&&window.__pvHealth(\(s))")
        }
    }
}

// MARK: - Minimal ZIP store/deflate (photos export/import parity)

enum ZipArchive {
    static func build(_ items: [(String, Data)]) -> Data? {
        var out = Data()
        var central = Data()
        for (name, data) in items {
            let nameBytes = [UInt8](name.utf8)
            let crc = crc32(data)
            let offset = UInt32(out.count)
            out.appendLE(UInt32(0x04034b50)); out.appendLE(UInt16(20)); out.appendLE(UInt16(0))
            out.appendLE(UInt16(0)); out.appendLE(UInt16(0)); out.appendLE(UInt16(0))
            out.appendLE(crc); out.appendLE(UInt32(data.count)); out.appendLE(UInt32(data.count))
            out.appendLE(UInt16(nameBytes.count)); out.appendLE(UInt16(0))
            out.append(contentsOf: nameBytes); out.append(data)
            central.appendLE(UInt32(0x02014b50)); central.appendLE(UInt16(20)); central.appendLE(UInt16(20))
            central.appendLE(UInt16(0)); central.appendLE(UInt16(0)); central.appendLE(UInt16(0)); central.appendLE(UInt16(0))
            central.appendLE(crc); central.appendLE(UInt32(data.count)); central.appendLE(UInt32(data.count))
            central.appendLE(UInt16(nameBytes.count)); central.appendLE(UInt16(0)); central.appendLE(UInt16(0))
            central.appendLE(UInt16(0)); central.appendLE(UInt16(0)); central.appendLE(UInt32(0))
            central.appendLE(offset); central.append(contentsOf: nameBytes)
        }
        let cdOffset = UInt32(out.count)
        out.append(central)
        out.appendLE(UInt32(0x06054b50)); out.appendLE(UInt16(0)); out.appendLE(UInt16(0))
        out.appendLE(UInt16(items.count)); out.appendLE(UInt16(items.count))
        out.appendLE(UInt32(central.count)); out.appendLE(cdOffset); out.appendLE(UInt16(0))
        return out
    }

    static func extract(_ zip: Data) -> [(String, Data)] {
        let b = [UInt8](zip)
        guard b.count > 22 else { return [] }
        // Find the End Of Central Directory record.
        var eocd = -1
        var i = b.count - 22
        while i >= 0 {
            if readU32(b, i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { return [] }
        let count = Int(readU16(b, eocd + 10))
        var p = Int(readU32(b, eocd + 16))
        var out: [(String, Data)] = []
        for _ in 0..<count {
            guard p + 46 <= b.count, readU32(b, p) == 0x02014b50 else { break }
            let method = readU16(b, p + 10)
            let compSize = Int(readU32(b, p + 20))
            let rawSize = Int(readU32(b, p + 24))
            let nameLen = Int(readU16(b, p + 28))
            let extraLen = Int(readU16(b, p + 30))
            let commentLen = Int(readU16(b, p + 32))
            let localOff = Int(readU32(b, p + 42))
            guard p + 46 + nameLen <= b.count else { break }
            let name = String(bytes: b[(p + 46)..<(p + 46 + nameLen)], encoding: .utf8) ?? ""
            p += 46 + nameLen + extraLen + commentLen
            guard localOff + 30 <= b.count, readU32(b, localOff) == 0x04034b50 else { continue }
            let lName = Int(readU16(b, localOff + 26))
            let lExtra = Int(readU16(b, localOff + 28))
            let dataStart = localOff + 30 + lName + lExtra
            guard dataStart + compSize <= b.count else { continue }
            let comp = Data(b[dataStart..<(dataStart + compSize)])
            if method == 0 {
                out.append((name, comp))
            } else if method == 8, let raw = inflate(comp, expected: rawSize) {
                out.append((name, raw))
            }
        }
        return out
    }

    private static func inflate(_ deflated: Data, expected: Int) -> Data? {
        // ZIP stores raw deflate (RFC 1951); the Compression framework's ZLIB
        // decoder expects the RFC 1950 wrapper. Feed it a synthetic 2-byte
        // zlib header followed by the raw stream, and process WITHOUT the
        // finalize flag so the (absent) Adler-32 trailer is never checked;
        // output completeness is judged against the entry's known
        // uncompressed size from the ZIP directory.
        guard expected > 0 else { return Data() }
        var dummyDst: UInt8 = 0 // placeholder addresses for the stream struct;
        var dummySrc: UInt8 = 0 // the functional process call passes real ones
        var src = Data([0x78, 0x9C])
        src.append(deflated)
        let srcBytes = [UInt8](src)
        var dst = [UInt8](repeating: 0, count: expected)
        let dstCount = dst.count
        let written: Int = srcBytes.withUnsafeBufferPointer { srcPtr in
            dst.withUnsafeMutableBufferPointer { dstPtr in
                var stream = compression_stream(dst_ptr: &dummyDst, dst_size: 0, src_ptr: &dummySrc, src_size: 0, state: nil)
                guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return -1 }
                defer { compression_stream_destroy(&stream) }
                stream.src_ptr = srcPtr.baseAddress!
                stream.src_size = srcBytes.count
                stream.dst_ptr = dstPtr.baseAddress!
                stream.dst_size = dstCount
                let status = compression_stream_process(&stream, 0)
                guard status == COMPRESSION_STATUS_OK || status == COMPRESSION_STATUS_END else { return -1 }
                return dstCount - stream.dst_size
            }
        }
        guard written == expected else { return nil }
        return Data(dst)
    }

    private static func readU16(_ b: [UInt8], _ off: Int) -> UInt16 {
        UInt16(b[off]) | (UInt16(b[off + 1]) << 8)
    }
    private static func readU32(_ b: [UInt8], _ off: Int) -> UInt32 {
        UInt32(b[off]) | (UInt32(b[off + 1]) << 8) | (UInt32(b[off + 2]) << 16) | (UInt32(b[off + 3]) << 24)
    }

    static func crc32(_ data: Data) -> UInt32 {
        let table: [UInt32] = (0...255).map { n in
            var c = UInt32(n)
            for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
            return c
        }
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFFFFFF
    }

}

private extension Data {
    mutating func appendLE(_ v: UInt16) {
        append(UInt8(v & 0xFF)); append(UInt8((v >> 8) & 0xFF))
    }
    mutating func appendLE(_ v: UInt32) {
        append(UInt8(v & 0xFF)); append(UInt8((v >> 8) & 0xFF))
        append(UInt8((v >> 16) & 0xFF)); append(UInt8((v >> 24) & 0xFF))
    }
}
