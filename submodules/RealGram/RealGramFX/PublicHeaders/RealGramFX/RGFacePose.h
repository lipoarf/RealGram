#ifndef RGFacePose_h
#define RGFacePose_h

#ifdef __cplusplus
extern "C" {
#endif

/// The points of a face in an upright, unmirrored picture: x, y pairs in pixels, y down. Which eye is which does not
/// matter.
typedef struct {
    const float *firstEye;
    int firstEyeCount;
    const float *secondEye;
    int secondEyeCount;
    const float *nose;
    int noseCount;
    const float *outerLips;
    int outerLipsCount;
    const float *innerLips;
    int innerLipsCount;
    /// How far the face is turned to the right of the picture and how far down it looks, in radians, when whoever found
    /// it measured that too (`knowsTurn`). The points alone tell it by where the nose is, and noses differ.
    float yaw;
    float pitch;
    int knowsTurn;
} RGFaceLandmarks;

/// Where a head is. The unit of a head is the distance between its pupils; its origin is between the eyes, x to the
/// right of the picture, y up, z towards the camera.
typedef struct {
    /// The origin in the picture, in pixels, y down.
    float centerX;
    float centerY;
    /// Pixels in a unit.
    float scale;
    /// How much nearer things grow: a point of depth z is drawn 1 / (1 - z * perspective) times bigger.
    float perspective;
    /// Rows of the rotation from the head to the picture (y up).
    float rotation[9];
    /// How far the jaw is turned down, in radians.
    float jaw;
    /// 0 is a closed mouth, 1 a wide open one.
    float mouth;
    /// The eyes on the left and on the right of the picture: 0 closed, 1 open.
    float leftEye;
    float rightEye;
} RGFacePose;

/// Follows one face through a video.
typedef struct RGFaceTracker RGFaceTracker;

RGFaceTracker *RGFaceTrackerCreate(void);
void RGFaceTrackerDestroy(RGFaceTracker *tracker);

/// The face found in the frame of `time` (seconds). `focal` is the camera's focal length in pixels. Returns 0 when the
/// points do not make a face.
int RGFaceTrackerUpdate(RGFaceTracker *tracker, const RGFaceLandmarks *landmarks, float focal, double time, RGFacePose *pose);

/// Where the face is likely to be in a frame that was not looked at.
void RGFaceTrackerPredict(const RGFaceTracker *tracker, double time, RGFacePose *pose);

#ifdef __cplusplus
}
#endif

#endif
