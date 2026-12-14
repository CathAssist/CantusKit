// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "cantus_pdf",
    platforms: [.iOS(.v13)],
    products: [.library(name: "cantus-pdf", targets: ["cantus_pdf"])],
    dependencies: [.package(name: "FlutterFramework", path: "../FlutterFramework")],
    targets: [
        .target(name: "cantus_pdf", dependencies: [
            .product(name: "FlutterFramework", package: "FlutterFramework")
        ])
    ]
)
