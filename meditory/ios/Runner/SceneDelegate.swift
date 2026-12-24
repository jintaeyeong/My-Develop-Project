import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var cover: UIView?

  // 앱 잠금이 켜져 있으면, 앱을 떠날 때 내용을 가려 앱 전환 화면의 미리보기에 약이 보이지 않게 한다.
  override func sceneWillResignActive(_ scene: UIScene) {
    super.sceneWillResignActive(scene)
    guard AppDelegate.hidesInSwitcher, cover == nil, let window = window else { return }
    let view = UIView(frame: window.bounds)
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.backgroundColor = UIColor(red: 0xFB / 255, green: 0xF3 / 255, blue: 0xE6 / 255, alpha: 1)
    window.addSubview(view)
    cover = view
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    cover?.removeFromSuperview()
    cover = nil
  }
}
