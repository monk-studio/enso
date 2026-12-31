import UIKit

final class Cell: UITableViewCell {
  let tile = UILabel(), title = UILabel(), artist = UILabel(), time = UILabel()
  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    selectionStyle = .none
    tile.font = .systemFont(ofSize: 17, weight: .semibold); tile.textColor = .white; tile.textAlignment = .center
    tile.layer.cornerRadius = 8; tile.layer.masksToBounds = true
    title.font = .systemFont(ofSize: 17)
    for label in [artist, time] { label.font = .systemFont(ofSize: 13); label.textColor = .secondaryLabel }
    for label in [tile, title, artist, time] { contentView.addSubview(label) }
  }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ song: Song) {
    tile.text = song.letter; title.text = song.title; artist.text = song.artist; time.text = song.time
    tile.backgroundColor = UIColor(red: CGFloat(song.color >> 16 & 255) / 255, green: CGFloat(song.color >> 8 & 255) / 255, blue: CGFloat(song.color & 255) / 255, alpha: 1)
    setNeedsLayout()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let width = contentView.bounds.width, t = time.sizeThatFits(.zero), left: CGFloat = 72, room = width - left - 12 - t.width - 16
    tile.frame = CGRect(x: 16, y: 10, width: 44, height: 44)
    time.frame = CGRect(x: width - 16 - t.width, y: (64 - t.height) / 2, width: t.width, height: t.height)
    title.frame = CGRect(x: left, y: 12, width: room, height: 21)
    artist.frame = CGRect(x: left, y: 35, width: room, height: 16)
  }
}

final class List: UITableViewController {
  let all = songs()
  override func viewDidLoad() {
    super.viewDidLoad()
    tableView.register(Cell.self, forCellReuseIdentifier: "song")
    tableView.rowHeight = 64
    tableView.separatorStyle = .none
  }
  override func tableView(_ table: UITableView, numberOfRowsInSection section: Int) -> Int { all.count }
  override func tableView(_ table: UITableView, cellForRowAt index: IndexPath) -> UITableViewCell {
    let cell = table.dequeueReusableCell(withIdentifier: "song", for: index) as! Cell
    cell.show(all[index.row])
    return cell
  }
}

final class Scene: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    window = UIWindow(windowScene: scene as! UIWindowScene)
    window!.rootViewController = List()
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
