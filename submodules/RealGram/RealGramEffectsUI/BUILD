load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# What picks a voice and a mask while a message is recorded: over the chat's input panel and under a round video's circle.
swift_library(
    name = "RealGramEffectsUI",
    module_name = "RealGramEffectsUI",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//submodules/ComponentFlow",
        "//submodules/Display",
        "//submodules/RealGram/RealGramCore:RealGramCore",
        "//submodules/RealGram/RealGramIcons:RealGramIcons",
        "//submodules/TelegramUI/Components/GlassBackgroundComponent",
        "//submodules/UIKitRuntimeUtils",
    ],
    visibility = [
        "//visibility:public",
    ],
)
