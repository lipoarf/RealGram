// Gives a 16-bit mono recording a voice: voice_tool <kind 0-4> <rate> < in.pcm > out.pcm
// Feeds it in uneven pieces, as a microphone does.
#include <RealGramFX/RGVoiceFX.h>
#include <cstdio>
#include <cstdlib>
#include <vector>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif

int main(int argc, char **argv) {
    if (argc < 3) {
        return 1;
    }
#ifdef _WIN32
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    RGVoiceFX *fx = RGVoiceFXCreate((RGVoiceKind)atoi(argv[1]), atof(argv[2]));
    std::vector<int16_t> buffer(4096);
    int piece = 0;
    const int pieces[4] = { 512, 940, 256, 1024 };
    size_t count;
    while ((count = fread(buffer.data(), 2, pieces[piece++ % 4], stdin)) > 0) {
        RGVoiceFXProcessInt16(fx, buffer.data(), (int)count);
        fwrite(buffer.data(), 2, count, stdout);
    }
    std::vector<int16_t> tail(RGVoiceFXMaxTail(fx));
    const int written = RGVoiceFXFinishInt16(fx, tail.data(), (int)tail.size());
    fwrite(tail.data(), 2, (size_t)written, stdout);
    RGVoiceFXDestroy(fx);
    return 0;
}
