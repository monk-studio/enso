import UIKit

final class Cell: UICollectionViewCell {
  let title = UILabel(), artist = UILabel()
  override init(frame: CGRect) {
    super.init(frame: frame)
    contentView.layer.cornerRadius = 20
    contentView.layer.cornerCurve = .continuous
    title.font = .systemFont(ofSize: 29, weight: .semibold); title.textColor = .white
    artist.font = .systemFont(ofSize: 23); artist.textColor = .white.withAlphaComponent(0.7)
    for label in [title, artist] { contentView.addSubview(label) }
    layer.shadowColor = UIColor.black.cgColor; layer.shadowRadius = 20; layer.shadowOffset = CGSize(width: 0, height: 16)
  }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ song: Song) {
    title.text = song.title; artist.text = song.artist
    contentView.backgroundColor = UIColor(red: CGFloat(song.color >> 16 & 255) / 255, green: CGFloat(song.color >> 8 & 255) / 255, blue: CGFloat(song.color & 255) / 255, alpha: 1)
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    title.frame = CGRect(x: 24, y: 149, width: 362, height: 35)
    artist.frame = CGRect(x: 24, y: 188, width: 362, height: 28)
  }
  override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
    coordinator.addCoordinatedAnimations({ [self] in
      transform = isFocused ? CGAffineTransform(scaleX: 1.07, y: 1.07) : .identity
      layer.zPosition = isFocused ? 1 : 0
      layer.shadowOpacity = isFocused ? 0.35 : 0
      layer.shadowPath = isFocused ? UIBezierPath(roundedRect: bounds, cornerRadius: 20).cgPath : nil
    })
  }
}

final class Grid: UICollectionViewController {
  let all = songs()
  init() {
    let flow = UICollectionViewFlowLayout()
    flow.itemSize = CGSize(width: 410, height: 240); flow.minimumLineSpacing = 40; flow.minimumInteritemSpacing = 40
    flow.sectionInset = UIEdgeInsets(top: 0, left: 80, bottom: 0, right: 80)
    super.init(collectionViewLayout: flow)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidLoad() {
    super.viewDidLoad()
    collectionView.backgroundColor = .black
    collectionView.register(Cell.self, forCellWithReuseIdentifier: "song")
  }
  override func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { all.count }
  override func collectionView(_ view: UICollectionView, cellForItemAt index: IndexPath) -> UICollectionViewCell {
    let cell = view.dequeueReusableCell(withReuseIdentifier: "song", for: index) as! Cell
    cell.show(all[index.item])
    return cell
  }
}

final class Scene: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    window = UIWindow(windowScene: scene as! UIWindowScene)
    window!.rootViewController = Grid()
    window!.makeKeyAndVisible()
  }
}

final class Delegate: UIResponder, UIApplicationDelegate {
  func application(_ app: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool { Probe.start(); return true }
  func application(_ app: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
    let config = UISceneConfiguration(name: nil, sessionRole: session.role)
    config.delegateClass = Scene.self
    return config
  }
}
_ = UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Delegate.self))
