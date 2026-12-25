// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "Probe", platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../fluid")],
    targets: [.executableTarget(name: "Probe", dependencies: [.product(name: "FluidAudio", package: "fluid")], path: ".", sources: ["Probe.swift"])])
