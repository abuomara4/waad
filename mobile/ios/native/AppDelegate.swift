// The native part of the Waad iPhone app. build.sh copies this file over the one Capacitor generates (never edit it in Xcode).
//   AppDelegate          notifications' device token, links that open the app
//   SceneDelegate        the scene life cycle: an app built with the iOS 27 SDK without it does not start
//   WaadViewController   the web view: the swipe back, and the WaadShell plugin
//   WaadShellPlugin      what a web view cannot do alone: save or show a file, print, open a page outside the app, colour the status bar
// The page side is app/src/shell.js.
import UIKit
import WebKit
import QuickLook
import Capacitor

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        return UISceneConfiguration(name: "Default Configuration", sessionRole: session.role)
    }

    // without these two the notifications plug-in never answers (neither a token nor an error)
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        NotificationCenter.default.post(name: .capacitorDidRegisterForRemoteNotifications, object: deviceToken)
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NotificationCenter.default.post(name: .capacitorDidFailToRegisterForRemoteNotifications, object: error)
    }
}

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?   // filled from Main.storyboard (UISceneStoryboardFile in Info.plist)

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        // plug-ins that still ask the app delegate for its window
        (UIApplication.shared.delegate as? AppDelegate)?.window = window
        open(connectionOptions.urlContexts)
        connectionOptions.userActivities.forEach { proxy($0) }
    }
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) { open(URLContexts) }
    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) { proxy(userActivity) }

    private func open(_ contexts: Set<UIOpenURLContext>) {
        for c in contexts { _ = ApplicationDelegateProxy.shared.application(UIApplication.shared, open: c.url, options: [:]) }
    }
    private func proxy(_ activity: NSUserActivity) {
        _ = ApplicationDelegateProxy.shared.application(UIApplication.shared, continue: activity, restorationHandler: { _ in })
    }
}

class WaadViewController: CAPBridgeViewController {
    private var address: NSKeyValueObservation?
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(WaadShellPlugin())
        webView?.allowsBackForwardNavigationGestures = true   // the screens are history entries: a swipe from the edge goes back
        // the logo screen and the no-connection page are navy: light clock and battery there, whatever theme the system had before
        setStatusBarStyle(.lightContent)
        let own = bridge?.config.localURL.scheme
        address = webView?.observe(\.url) { [weak self] web, _ in
            if let s = web.url?.scheme, s == own { self?.setStatusBarStyle(.lightContent) }
        }
    }
}

@objc(WaadShellPlugin)
public class WaadShellPlugin: CAPPlugin, CAPBridgedPlugin, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
    public let identifier = "WaadShellPlugin"
    public let jsName = "WaadShell"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "file", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "print", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openOutside", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bar", returnType: CAPPluginReturnPromise)
    ]
    private var shown: URL?
    override public func load() { try? FileManager.default.removeItem(at: folder) }   // the last file shown (a payslip, say) goes when the app starts again
    private var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("waad-files", isDirectory: true) }

    // { name, data (base64), show }: show = open it on the screen (PDF, picture); otherwise the share sheet («Save to Files», WhatsApp, Mail…)
    @objc func file(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), let data = Data(base64Encoded: b64) else { call.reject("no data"); return }
        let asked = ((call.getString("name") ?? "") as NSString).lastPathComponent
        let name = asked.isEmpty || asked == "." || asked == ".." || asked == "/" ? "waad" : asked
        let url = folder.appendingPathComponent(name)
        do {
            // one file at a time: the one before is no longer needed, and salaries do not stay in the app's folder
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch { call.reject(error.localizedDescription); return }
        let show = call.getBool("show") ?? false
        DispatchQueue.main.async {
            guard let top = self.top() else { call.reject("no screen"); return }
            if show && QLPreviewController.canPreview(url as NSURL) {
                self.shown = url
                let ql = QLPreviewController(); ql.dataSource = self; ql.delegate = self
                top.present(ql, animated: true) { call.resolve(["done": true]) }
                return
            }
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.completionWithItemsHandler = { _, done, _, _ in call.resolve(["done": done]); try? FileManager.default.removeItem(at: self.folder) }
            if let p = sheet.popoverPresentationController {   // the iPad shows it as a balloon and needs a place
                p.sourceView = top.view; p.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0); p.permittedArrowDirections = []
            }
            top.present(sheet, animated: true)
        }
    }

    // the page as it prints (print.css rules apply); answers when the print sheet closes
    @objc func print(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard UIPrintInteractionController.isPrintingAvailable, let web = self.bridge?.webView else { call.reject("no printing"); return }
            let info = UIPrintInfo.printInfo()
            info.outputType = .general; info.jobName = call.getString("name") ?? "وعد"; info.orientation = call.getBool("landscape") ?? false ? .landscape : .portrait
            let pc = UIPrintInteractionController.shared
            pc.printInfo = info; pc.printFormatter = web.viewPrintFormatter()
            let end: UIPrintInteractionController.CompletionHandler = { _, done, error in
                if let e = error { call.reject(e.localizedDescription) } else { call.resolve(["done": done]) }
            }
            let ok = UIDevice.current.userInterfaceIdiom == .pad
                ? pc.present(from: CGRect(x: web.bounds.midX, y: web.bounds.midY, width: 1, height: 1), in: web, animated: true, completionHandler: end)
                : pc.present(animated: true, completionHandler: end)
            if !ok { call.reject("no printing") }
        }
    }

    // the website and other pages of the system's own host, in the phone's browser (the app has no address bar to come back with)
    @objc func openOutside(_ call: CAPPluginCall) {
        guard let s = call.getString("url"), let url = URL(string: s), url.scheme == "https" else { call.reject("https only"); return }
        DispatchQueue.main.async { UIApplication.shared.open(url, options: [:]) { ok in ok ? call.resolve() : call.reject("not opened") } }
    }

    // the clock and battery over the page: light on the dark theme, dark on the light one (the page's theme may differ from the phone's)
    @objc func bar(_ call: CAPPluginCall) {
        let dark = call.getBool("dark") ?? true
        DispatchQueue.main.async { self.bridge?.statusBarStyle = dark ? .lightContent : .darkContent; call.resolve() }
    }

    private func top() -> UIViewController? {
        var v = bridge?.viewController
        while let p = v?.presentedViewController, !p.isBeingDismissed { v = p }
        return v
    }
    public func numberOfPreviewItems(in controller: QLPreviewController) -> Int { shown == nil ? 0 : 1 }
    public func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { (shown ?? folder) as NSURL }
    public func previewControllerDidDismiss(_ controller: QLPreviewController) { shown = nil; try? FileManager.default.removeItem(at: folder) }
}
