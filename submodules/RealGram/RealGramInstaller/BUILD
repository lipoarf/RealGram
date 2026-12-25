load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# Updates RealGram from inside itself: signs a downloaded ipa with the user's certificate, the way the installed copy is
# signed, and hands it to iOS. No UI and nothing of Telegram, so it is checked on a Mac against Apple's codesign
# (realgram/installer/check.sh). -O: it hashes some 200 MB, which takes minutes without it.
swift_library(
    name = "RealGramInstaller",
    module_name = "RealGramInstaller",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
        "-O",
    ],
    visibility = [
        "//visibility:public",
    ],
)
