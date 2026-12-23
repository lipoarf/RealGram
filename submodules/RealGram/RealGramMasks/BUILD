load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")
load(
    "@build_bazel_rules_apple//apple:resources.bzl",
    "apple_resource_bundle",
)
load("//build-system/bazel-utils:plist_fragment.bzl",
    "plist_fragment",
)

filegroup(
    name = "RealGramMasksResources",
    srcs = glob([
        "MetalResources/**/*.metal",
        "Resources/**/*.rgmask",
        "Resources/**/*.png",
    ]),
    visibility = ["//visibility:public"],
)

plist_fragment(
    name = "RealGramMasksBundleInfoPlist",
    extension = "plist",
    template =
    """
    <key>CFBundleIdentifier</key>
    <string>org.telegram.RealGramMasks</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleName</key>
    <string>RealGramMasks</string>
    """,
)

apple_resource_bundle(
    name = "RealGramMasksBundle",
    infoplists = [
        ":RealGramMasksBundleInfoPlist",
    ],
    resources = [
        ":RealGramMasksResources",
    ],
)

# Masks and voices of round videos: finds the faces in the camera's frames, draws the masks on them and changes the voice.
# How the masks are made and checked: CLAUDE.md here.
swift_library(
    name = "RealGramMasks",
    module_name = "RealGramMasks",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    data = [
        ":RealGramMasksBundle",
    ],
    deps = [
        "//submodules/Camera",
        "//submodules/RealGram/RealGramCore:RealGramCore",
        "//submodules/RealGram/RealGramFX:RealGramFX",
    ],
    visibility = [
        "//visibility:public",
    ],
)
