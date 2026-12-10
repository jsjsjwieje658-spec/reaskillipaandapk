# iOS App Lifecycle — entrypoints to start reversing

When opening an iOS Mach-O the question is always the same: **where do I
start?** This file maps the lifecycle methods iOS calls into your
application. They are the natural entrypoints to set the first breakpoint, the
first hook, or the first decompilation target.

## 1. Process-level entrypoint

C-style `main()` from `main.m` / `main.swift`. For Objective-C apps this is
usually a one-liner that calls `UIApplicationMain` and never returns. For pure
SwiftUI apps the entry is a struct annotated with `@main` conforming to `App`.

In Ghidra you will land on a symbol named `entry` — rename it to `main`,
re-type its signature to `int main(int argc, char **argv)`.

## 2. UIApplicationDelegate (UIKit)

| Method (Objective-C)                                                      | Method (Swift)                                                  | When called                                                            |
|--------------------------------------------------------------------------|------------------------------------------------------------------|------------------------------------------------------------------------|
| `application:willFinishLaunchingWithOptions:`                            | `application(_:willFinishLaunchingWithOptions:)`                 | Before state restoration. Rare to hook.                                |
| `application:didFinishLaunchingWithOptions:`                             | `application(_:didFinishLaunchingWithOptions:)`                  | **The big one.** App start, DI/HTTP/SDK init, Firebase config, etc.    |
| `applicationDidBecomeActive:`                                            | `applicationDidBecomeActive(_:)`                                 | App moved to foreground active.                                        |
| `applicationWillResignActive:`                                           | `applicationWillResignActive(_:)`                                | About to be backgrounded / interrupted.                                |
| `applicationDidEnterBackground:`                                         | `applicationDidEnterBackground(_:)`                              | Now in background. Anti-debug / data-wipe checks often live here.      |
| `applicationWillEnterForeground:`                                        | `applicationWillEnterForeground(_:)`                             | Coming back to foreground. Jailbreak re-checks often live here.        |
| `application:openURL:options:`                                           | `application(_:open:options:)`                                   | **Custom URL scheme entrypoint** (`yourapp://...`). Vulnerable surface.|
| `application:continueUserActivity:restorationHandler:`                   | `application(_:continue:restorationHandler:)`                    | **Universal Links / Handoff entrypoint.** Vulnerable surface.          |
| `application:didRegisterForRemoteNotificationsWithDeviceToken:`          | `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` | APNs device token plumbing.                                            |
| `application:didReceiveRemoteNotification:fetchCompletionHandler:`       | `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` | Push-notification payload handling. Vulnerable surface.                |

## 3. UISceneDelegate (iOS 13+ multi-window)

| Method                                                | When called                                         |
|-------------------------------------------------------|-----------------------------------------------------|
| `scene:willConnectToSession:options:`                 | New scene attached                                  |
| `sceneDidBecomeActive:`                               | Scene active                                        |
| `sceneWillResignActive:`                              | Scene about to deactivate                           |
| `sceneDidEnterBackground:`                            | Backgrounded                                        |
| `sceneWillEnterForeground:`                           | Foregrounding                                       |
| `scene:openURLContexts:`                              | **Custom URL scheme via SceneDelegate** path        |
| `scene:continueUserActivity:`                         | **Universal Link via SceneDelegate** path           |

If the app supports scenes, custom-URL handling can be in **either** the
`AppDelegate` or `SceneDelegate` — search both.

## 4. UIViewController lifecycle

This is where most business logic / API calls / authentication / sensitive UI
sits. Pivoting from a class name to a flow usually starts here.

| Method                                  | Swift                                                 | When called                              |
|-----------------------------------------|-------------------------------------------------------|------------------------------------------|
| `loadView`                              | `loadView()`                                          | View hierarchy creation                  |
| `viewDidLoad`                           | `viewDidLoad()`                                       | **First-time view setup.** Common entry. |
| `viewWillAppear:`                       | `viewWillAppear(_:)`                                  | About to appear                          |
| `viewDidAppear:`                        | `viewDidAppear(_:)`                                   | Visible on screen                        |
| `viewWillDisappear:`                    | `viewWillDisappear(_:)`                               | About to leave                           |
| `viewDidDisappear:`                     | `viewDidDisappear(_:)`                                | Off screen                               |

For SwiftUI the equivalent is `body`, `.onAppear`, `.task`, `.onChange`,
`.onReceive`.

## 5. SwiftUI App entrypoint

```swift
@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
```

In a stripped Swift binary this is mangled along the lines of:

```text
$s5MyApp0aB0V5$mainyyFZ          → MyApp.MyApp.$main()
$s5MyApp0aB0V4bodyQrvg            → MyApp.MyApp.body.getter
```

Use `swift-demangle` (or the `SwiftNameDemangler.py` Ghidra script) to recover
readable names. See `swift-reversing.md`.

## 6. Background tasks and extensions

- `BGTaskScheduler` (iOS 13+) — background work scheduling
- `URLSessionDownloadDelegate` / `URLSessionDataDelegate` callbacks
- App Extensions: each is a separate Mach-O under
  `Payload/MyApp.app/PlugIns/*.appex` with its own `Info.plist`,
  `NSExtensionPrincipalClass`, and entrypoint.

Don't forget to extract and analyse extensions independently.

## Recommended starting order

1. Find `CFBundleExecutable` → main Mach-O
2. `Info.plist` → bundle id, URL schemes, ATS, entitlements
3. `application:didFinishLaunchingWithOptions:` and `@main` → init flow,
   third-party SDK setup, root navigation
4. `application:openURL:options:` and `scene:openURLContexts:` → unsafe input
   surface
5. Per-feature: find the `UIViewController` whose name maps to the screen,
   then walk `viewDidLoad` / IBAction / target-action methods
6. Cross-reference network methods (`URLSession`, `dataTask`, `Alamofire`,
   `request(`) and crypto (`CC_*`, `SecKey*`) from anywhere

## See also

- `call-flow-analysis.md` — full UI-to-network tracing
- `common-vulnerabilities.md` — what to look for at each entrypoint
- `swift-reversing.md` — demangling Swift symbol names
