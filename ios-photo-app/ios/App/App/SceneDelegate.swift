import UIKit
import SwiftUI
import Capacitor

@MainActor
final class RootContainerViewController: UIViewController {
    private let engineVC = HeadlessEngineViewController()
    private let hostingVC: UIHostingController<AnyView> = UIHostingController(
        rootView: AnyView(
            ContentView()
                .environmentObject(AppStore.shared)
                .preferredColorScheme(.dark)
        )
    )

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .lightContent
    }

    override var childForStatusBarStyle: UIViewController? {
        hostingVC
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        // 1. Attach store BEFORE loading engineVC.view so early ready signals are captured
        AppStore.shared.attachEngine(engineVC)

        // 2. Hidden 2x2 Capacitor WebView hosting Telegram MTProto GramJS engine
        addChild(engineVC)
        engineVC.view.frame = CGRect(x: 0, y: 0, width: 2, height: 2)
        engineVC.view.alpha = 0.01
        engineVC.view.isUserInteractionEnabled = false
        view.addSubview(engineVC.view)
        engineVC.didMove(toParent: self)

        // 2. Native SwiftUI Liquid Glass UI filling entire screen
        addChild(hostingVC)
        hostingVC.view.translatesAutoresizingMaskIntoConstraints = false
        hostingVC.view.backgroundColor = .black
        view.addSubview(hostingVC.view)
        NSLayoutConstraint.activate([
            hostingVC.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingVC.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingVC.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingVC.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        hostingVC.didMove(toParent: self)
    }
}

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = RootContainerViewController()
        window?.overrideUserInterfaceStyle = .dark
        window?.makeKeyAndVisible()

        SceneDelegateProxy.shared.scene(scene, willConnectTo: session, options: connectionOptions)

        if let urlContext = connectionOptions.urlContexts.first {
            Task { @MainActor in
                AppStore.shared.handleIncomingURL(urlContext.url)
            }
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        Task { @MainActor in
            AppStore.shared.checkClipboardForMediaLink()
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        SceneDelegateProxy.shared.scene(scene, openURLContexts: URLContexts)
        if let url = URLContexts.first?.url {
            Task { @MainActor in
                AppStore.shared.handleIncomingURL(url)
            }
        }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }
}
