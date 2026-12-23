load("@rules_cc//cc:objc_library.bzl", "objc_library")

# The mathematics of RealGram's masks and voices: changing a voice as it is recorded, and where a face looks. Plain C++
# behind a C interface, so it can be tried on any computer (Tests/).
objc_library(
    name = "RealGramFX",
    enable_modules = True,
    module_name = "RealGramFX",
    srcs = glob([
        "Sources/**/*.cpp",
    ]),
    hdrs = glob([
        "PublicHeaders/**/*.h",
    ]),
    copts = [
        "-O2",
    ],
    includes = [
        "PublicHeaders",
    ],
    visibility = [
        "//visibility:public",
    ],
)
