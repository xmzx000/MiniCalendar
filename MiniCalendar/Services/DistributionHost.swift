import Foundation

enum DistributionHost {
    // Keep holiday data at the site root and application files under /updates/.
    static let root = URL(string: "https://minicalendar-holiday-data.edgeone.dev/")!
}
