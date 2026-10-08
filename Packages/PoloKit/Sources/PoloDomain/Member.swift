import Foundation

public struct Member: Identifiable, Hashable, Codable, Sendable {
    public enum Tier: String, Hashable, Codable, Sendable {
        case full, junior, social
    }

    public let id: UUID
    public var fullName: String
    public var tier: Tier
    public var photoURL: URL?
    public var vehicles: [Vehicle]

    public init(id: UUID, fullName: String, tier: Tier, photoURL: URL? = nil, vehicles: [Vehicle] = []) {
        self.id = id
        self.fullName = fullName
        self.tier = tier
        self.photoURL = photoURL
        self.vehicles = vehicles
    }
}

public struct Vehicle: Hashable, Codable, Sendable {
    public var plate: String

    public init(plate: String) {
        self.plate = plate
    }
}

//some = bar
//
//print("0")
//switch some {
//case bar:
//    defer {
//        print("1")
//    }
//print("5")
//case foo:
//    print("2")
//default:
//    print("3")
//}
//print("4")
//
//
//class Language {
//    var name: String?
//}
//var language = Language()
//language.name = "Objc"
//
//let code = { [language] in
//    print(language.name!)
//}
//
//language.name = "Swift"
//
//let newCode = code
//newCode()
//
//
//class MyViewController: UIViewController {
//  override func viewDidLoad() {
//    super.viewDidLoad()
//    print(2)
//    DispatchQueue.main.async {
//      print (3)
//      DispatchQueue.main.sync {
//        print (5)
//      }
//      print (4)
//    }
//    print(6)
//  }
//}
//
//
//  let vc = MyViewController()
//  print (1)
//  vc.view
//  print(7)
