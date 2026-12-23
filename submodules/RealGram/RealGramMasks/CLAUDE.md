# Masks and voices — agent notes

A round video can be recorded with a 3D mask on the face, a round video and a voice message with a changed voice (robot,
demon, walkie-talkie, helium). The message itself carries both, so everybody sees and hears them on any Telegram.

| Where | What |
| --- | --- |
| `RealGramFX` | Plain C++ behind a C API: `RGVoiceFX` (streaming voice changer) and `RGFacePose` (landmarks → pose) |
| `RealGramMasks/Sources/Engine` | Vision landmarks (`FaceFinder`), the Metal renderer, `FaceMaskEngine` |
| `RealGramMasks/Sources` | `RoundVideoEffects` (what the camera calls), `MaskedPreviewView`, `VoiceMessageChanger` |
| `RealGramEffectsUI` | The pickers: `RealGramMaskCarousel`, `RealGramVoiceStrip` |
| `RealGramCore/RealGramEffects.swift` | The choice, in the app group's defaults |
| `realgram/masks` | How the masks are made: `masks.py` sculpts them into `Resources/*.rgmask`, `preview.py` draws them in a browser and makes the pickers' pictures (`Resources/mask-*@3x.png`) |

Hooks outside: `Camera/CameraRoundVideoEffect.swift` and `CameraNeo.captureOutput`, `ManagedAudioRecorder`,
`VideoMessageCameraScreen`, `ChatTextInputPanelVoiceStrip.swift`.

## Rules

- **The recording goes through the voice changer whenever voices are offered, a voice chosen or not.** Without one the
  sound only comes out 36 ms late, sample for sample the same. That is what lets a voice be changed in the middle of a
  recording without a gap; do not skip it for "no voice".
- **`FinishInt16` belongs before `oggWriter.pause()`** in `ManagedAudioRecorderContext.stop()`: it brings the words held
  back by the delay and the echo's tail. It is left out under 0.5 s, or a tap would become long enough to be sent. What
  the microphone delivers after it is dropped until the next start.
- Speech recognition's taps come before the voice changer: it hears the real voice.
- **A picture that has a mask must never overtake or mix with one that has not:** `CameraNeo` counts the pictures on their
  way on its media queue and keeps sending them through the effect until the last one is back, after the mask was taken
  off too. A picture may be dropped (`nil`), never reordered.
- **While the engine loads with a mask already chosen, pictures are dropped**, not recorded bare.
- Only the modern round video camera (`CameraNeo`) has the hook; on the legacy one the pickers do not show.
- `ManagedAudioRecorderImpl.setChangesVoice` is set by the chat only. The story reply's recorder has no picker, so it
  must not change the voice.
- **Which way a mask looks comes mostly from Vision's own measurement** (`VNDetectFaceRectanglesRequest`, revision 3,
  first; the landmarks then look at the faces it found). By the points alone an uneven nose turned the mask by up to 20
  degrees.
- Only `fox` and `boss` leave a part of the face open: only they are drawn with the invisible head that hides what is
  behind the wearer's own face (`MaskShape.isOpen`).

## Checking without the app

`.github/workflows/realgram-masks.yml` (every push to these folders, or by hand) runs on a Mac, both at once:

- `realgram/masks/check/run.sh`: RealGramCore's tests, the pose tracker's test, and every mask put on faces from old
  paintings by the app's own finder, renderer and shaders. Look at the pictures in the artifact `masks`.
- `realgram/masks/pickers/run.sh`: compiles RealGramMasks and RealGramEffectsUI by the app's rules (warnings are errors,
  iOS 15) against stand-ins for Display, ComponentFlow and the glass (`stubs/`), and photographs the pickers in a
  simulator on screens of several sizes. A new use of those modules in the pickers needs its stand-in there.

The voices are checked by ear and by numbers on any computer: `RealGramFX/Tests/voice_tool.cpp`.
