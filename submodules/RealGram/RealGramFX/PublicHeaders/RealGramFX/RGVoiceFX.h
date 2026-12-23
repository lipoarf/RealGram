#ifndef RGVoiceFX_h
#define RGVoiceFX_h

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// The voices a recording can be given.
typedef enum {
    RGVoiceKindNone = 0,
    RGVoiceKindRobot = 1,
    RGVoiceKindDemon = 2,
    RGVoiceKindRadio = 3,
    RGVoiceKindHelium = 4
} RGVoiceKind;

/// A voice being changed as it is recorded. It gives out as many samples as it takes in, `RGVoiceFXLatency` samples
/// late. One thread at a time; nothing is allocated while processing.
typedef struct RGVoiceFX RGVoiceFX;

RGVoiceFX *RGVoiceFXCreate(RGVoiceKind kind, double sampleRate);
void RGVoiceFXDestroy(RGVoiceFX *fx);

RGVoiceKind RGVoiceFXGetKind(const RGVoiceFX *fx);
/// Another voice from the next sample on, faded over a few milliseconds.
void RGVoiceFXSetKind(RGVoiceFX *fx, RGVoiceKind kind);

/// How much later than its input a sample comes out. The same for every voice, so that changing voices keeps the time.
int RGVoiceFXLatency(const RGVoiceFX *fx);

void RGVoiceFXProcess(RGVoiceFX *fx, float *samples, int count);
void RGVoiceFXProcessInt16(RGVoiceFX *fx, int16_t *samples, int count);

/// What the voice still sounds after the recording stops (the words held back by the latency, an echo dying away, the
/// radio's click), into `samples`; returns how many were written, at most `capacity`. The voice then starts afresh.
int RGVoiceFXFinishInt16(RGVoiceFX *fx, int16_t *samples, int capacity);
/// An upper bound of what `RGVoiceFXFinishInt16` writes.
int RGVoiceFXMaxTail(const RGVoiceFX *fx);

#ifdef __cplusplus
}
#endif

#endif
