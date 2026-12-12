import Foundation

public enum AssetPath {
    public static func url(_ src: String, assets: URL?) -> URL {
        src.hasPrefix("/")
            ? URL(fileURLWithPath: src) : (assets ?? URL(fileURLWithPath: ".")).appendingPathComponent(src)
    }
}
