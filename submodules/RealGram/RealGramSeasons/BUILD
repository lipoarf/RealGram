load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")
load(
    "@build_bazel_rules_apple//apple:resources.bzl",
    "apple_resource_bundle",
)
load("//build-system/bazel-utils:plist_fragment.bzl",
    "plist_fragment",
)

filegroup(
    name = "RealGramSeasonsResources",
    srcs = glob([
        "Resources/**/*.png",
    ]),
    visibility = ["//visibility:public"],
)

plist_fragment(
    name = "RealGramSeasonsBundleInfoPlist",
    extension = "plist",
    template =
    """
    <key>CFBundleIdentifier</key>
    <string>org.telegram.RealGramSeasons</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleName</key>
    <string>RealGramSeasons</string>
    """,
)

apple_resource_bundle(
    name = "RealGramSeasonsBundle",
    infoplists = [
        ":RealGramSeasonsBundleInfoPlist",
    ],
    resources = [
        ":RealGramSeasonsResources",
    ],
)

# What the season themes put over the app: petals, snow and leaves falling, branches along the edges. The pictures are
# drawn by realgram/seasons/make.py.
swift_library(
    name = "RealGramSeasons",
    module_name = "RealGramSeasons",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    data = [
        ":RealGramSeasonsBundle",
    ],
    visibility = [
        "//visibility:public",
    ],
)
