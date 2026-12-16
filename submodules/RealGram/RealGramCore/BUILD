load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library", "swift_test")

# RealGram's logic without UI: settings, notice throttling, pending notices, edit history store, archive policy.
# Foundation and libsqlite3 only, so TelegramCore (and the notification extension) can depend on it.
swift_library(
    name = "RealGramCore",
    module_name = "RealGramCore",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    linkopts = [
        "-lsqlite3",
    ],
    visibility = [
        "//visibility:public",
    ],
)

# Host (macOS) test. Run with `Make.py test --target //submodules/RealGram/RealGramCore:RealGramCoreTests`
# (Codemagic workflow `realgram-tests`).
swift_test(
    name = "RealGramCoreTests",
    srcs = glob([
        "Tests/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        ":RealGramCore",
    ],
)
