load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# RealGram's screens: Settings ▸ RealGram and a message's edit history.
swift_library(
    name = "RealGramUI",
    module_name = "RealGramUI",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
        "//submodules/Display:Display",
        "//submodules/AsyncDisplayKit:AsyncDisplayKit",
        "//submodules/TelegramCore:TelegramCore",
        "//submodules/TelegramPresentationData:TelegramPresentationData",
        "//submodules/TelegramUIPreferences:TelegramUIPreferences",
        "//submodules/AccountContext:AccountContext",
        "//submodules/AvatarNode:AvatarNode",
        "//submodules/TelegramAudio:TelegramAudio",
        "//submodules/ItemListUI:ItemListUI",
        "//submodules/TextFormat:TextFormat",
        "//submodules/PresentationDataUtils:PresentationDataUtils",
        "//submodules/TelegramStringFormatting:TelegramStringFormatting",
        "//submodules/LocalizedPeerData:LocalizedPeerData",
        "//submodules/PhoneNumberFormat:PhoneNumberFormat",
        "//submodules/RealGram/RealGramCore:RealGramCore",
        "//submodules/RealGram/RealGramIcons:RealGramIcons",
        "//submodules/RealGram/RealGramInstaller:RealGramInstaller",
        "//submodules/RealGram/RealGramSeasons:RealGramSeasons",
    ],
    visibility = [
        "//visibility:public",
    ],
)
