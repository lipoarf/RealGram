load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# RealGram's icons, drawn as vectors (RealGram shows icons, never emoji). UIKit only, so any UI module can use them.
swift_library(
    name = "RealGramIcons",
    module_name = "RealGramIcons",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    visibility = [
        "//visibility:public",
    ],
)
