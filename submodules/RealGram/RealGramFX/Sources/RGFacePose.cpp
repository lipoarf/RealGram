#include <RealGramFX/RGFacePose.h>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

struct Vec3 {
    double x, y, z;
};

struct Mat3 {
    double m[9];

    Vec3 operator*(const Vec3 &v) const {
        return { m[0] * v.x + m[1] * v.y + m[2] * v.z, m[3] * v.x + m[4] * v.y + m[5] * v.z, m[6] * v.x + m[7] * v.y + m[8] * v.z };
    }
    Mat3 operator*(const Mat3 &o) const {
        Mat3 r;
        for (int i = 0; i < 3; i++) {
            for (int j = 0; j < 3; j++) {
                r.m[i * 3 + j] = m[i * 3] * o.m[j] + m[i * 3 + 1] * o.m[3 + j] + m[i * 3 + 2] * o.m[6 + j];
            }
        }
        return r;
    }
};

struct Quat {
    double w, x, y, z;
};

Quat normalized(Quat q) {
    const double n = std::sqrt(q.w * q.w + q.x * q.x + q.y * q.y + q.z * q.z);
    return { q.w / n, q.x / n, q.y / n, q.z / n };
}

Quat product(const Quat &a, const Quat &b) {
    return { a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z, a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
        a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x, a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w };
}

Quat fromVector(const Vec3 &v) {
    const double angle = std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    if (angle < 1e-12) {
        return { 1.0, v.x * 0.5, v.y * 0.5, v.z * 0.5 };
    }
    const double s = std::sin(angle * 0.5) / angle;
    return { std::cos(angle * 0.5), v.x * s, v.y * s, v.z * s };
}

Vec3 toVector(Quat q) {
    if (q.w < 0.0) {
        q = { -q.w, -q.x, -q.y, -q.z };
    }
    const double s = std::sqrt(q.x * q.x + q.y * q.y + q.z * q.z);
    const double k = s < 1e-9 ? 2.0 : 2.0 * std::atan2(s, q.w) / s;
    return { q.x * k, q.y * k, q.z * k };
}

Mat3 toMatrix(const Quat &q) {
    return { { 1.0 - 2.0 * (q.y * q.y + q.z * q.z), 2.0 * (q.x * q.y - q.w * q.z), 2.0 * (q.x * q.z + q.w * q.y),
        2.0 * (q.x * q.y + q.w * q.z), 1.0 - 2.0 * (q.x * q.x + q.z * q.z), 2.0 * (q.y * q.z - q.w * q.x),
        2.0 * (q.x * q.z - q.w * q.y), 2.0 * (q.y * q.z + q.w * q.x), 1.0 - 2.0 * (q.x * q.x + q.y * q.y) } };
}

struct Point {
    double x, y;
};

/// A place of the head and where it is seen.
struct Match {
    Vec3 model;
    Point seen;
    double weight;
};

/// Rotation, origin and size of a head.
struct Fit {
    Quat turn;
    double x, y, scale;
};

Point project(const Fit &fit, const Mat3 &rotation, double focal, const Vec3 &model) {
    const Vec3 v = rotation * model;
    const double k = 1.0 / std::max(0.2, 1.0 - v.z * fit.scale / focal);
    return { fit.x + v.x * fit.scale * k, fit.y - v.y * fit.scale * k };
}

bool solve(double a[6][7]) {
    for (int column = 0; column < 6; column++) {
        int pivot = column;
        for (int row = column + 1; row < 6; row++) {
            if (std::fabs(a[row][column]) > std::fabs(a[pivot][column])) {
                pivot = row;
            }
        }
        if (std::fabs(a[pivot][column]) < 1e-12) {
            return false;
        }
        for (int k = 0; k < 7; k++) {
            std::swap(a[column][k], a[pivot][k]);
        }
        for (int row = 0; row < 6; row++) {
            if (row == column) {
                continue;
            }
            const double factor = a[row][column] / a[column][column];
            for (int k = column; k < 7; k++) {
                a[row][k] -= factor * a[column][k];
            }
        }
    }
    for (int row = 0; row < 6; row++) {
        a[row][6] /= a[row][row];
    }
    return true;
}

Fit moved(const Fit &fit, const double *step) {
    Fit result = fit;
    result.turn = normalized(product(fromVector({ step[0], step[1], step[2] }), fit.turn));
    result.x += step[3] * fit.scale;
    result.y += step[4] * fit.scale;
    result.scale *= std::exp(step[5]);
    return result;
}

/// Where a face looks, measured by somebody else: aside along the line of its eyes (`right`, y up) and down across it.
struct Look {
    double yaw, pitch, weight;
    Point right;
};

/// Gauss and Newton: turns, moves and sizes the head until its places fall on what is seen.
bool adjust(Fit &fit, const Match *matches, int count, double focal, const Look &look) {
    for (int iteration = 0; iteration < 12; iteration++) {
        double a[6][7] = {};
        const Mat3 rotation = toMatrix(fit.turn);
        const double h = 1e-4;
        Mat3 rotations[6];
        Fit fits[6];
        for (int k = 0; k < 6; k++) {
            double step[6] = {};
            step[k] = h;
            fits[k] = moved(fit, step);
            rotations[k] = toMatrix(fits[k].turn);
        }
        for (int i = 0; i < count; i++) {
            const Point at = project(fit, rotation, focal, matches[i].model);
            const double dx = (matches[i].seen.x - at.x) / fit.scale, dy = (matches[i].seen.y - at.y) / fit.scale;
            const double off = std::sqrt(dx * dx + dy * dy);
            // A place that is far off says little.
            const double weight = matches[i].weight * (off > 0.08 ? 0.08 / off : 1.0);
            double jx[6], jy[6];
            for (int k = 0; k < 6; k++) {
                const Point next = project(fits[k], rotations[k], focal, matches[i].model);
                jx[k] = (next.x - at.x) / h / fit.scale;
                jy[k] = (next.y - at.y) / h / fit.scale;
            }
            for (int r = 0; r < 6; r++) {
                for (int c = 0; c < 6; c++) {
                    a[r][c] += weight * (jx[r] * jx[c] + jy[r] * jy[c]);
                }
                a[r][6] += weight * (jx[r] * dx + jy[r] * dy);
            }
        }
        // A step about the upright axis of the face turns it aside, one about the line of its eyes turns it down.
        const double aside = rotation.m[2] * look.right.x + rotation.m[5] * look.right.y;
        const double up = rotation.m[5] * look.right.x - rotation.m[2] * look.right.y;
        const double off[2] = { look.yaw - std::atan2(aside, rotation.m[8]), look.pitch - std::asin(std::max(-1.0, std::min(1.0, -up))) };
        const double axis[2][2] = { { -look.right.y, look.right.x }, { look.right.x, look.right.y } };
        for (int k = 0; k < 2; k++) {
            for (int r = 0; r < 2; r++) {
                for (int c = 0; c < 2; c++) {
                    a[r][c] += look.weight * axis[k][r] * axis[k][c];
                }
                a[r][6] += look.weight * axis[k][r] * off[k];
            }
        }
        // Heads look at the camera more often than not: a light pull there keeps a poor view from spinning.
        const Vec3 turn = toVector(fit.turn);
        const double pull[3] = { 0.012, 0.006, 0.0 };
        const double turned[3] = { turn.x, turn.y, turn.z };
        for (int k = 0; k < 3; k++) {
            a[k][k] += pull[k];
            a[k][6] -= pull[k] * turned[k];
        }
        for (int k = 0; k < 6; k++) {
            a[k][k] += 1e-6;
        }
        if (!solve(a)) {
            return false;
        }
        double step[6], size = 0.0;
        for (int k = 0; k < 6; k++) {
            step[k] = std::max(-0.4, std::min(0.4, a[k][6]));
            size += step[k] * step[k];
        }
        fit = moved(fit, step);
        if (size < 1e-10) {
            break;
        }
    }
    return std::isfinite(fit.scale) && std::isfinite(fit.x) && std::isfinite(fit.turn.w) && fit.scale > 1.0;
}

Point mean(const float *points, int count) {
    Point sum = { 0.0, 0.0 };
    for (int i = 0; i < count; i++) {
        sum.x += points[i * 2];
        sum.y += points[i * 2 + 1];
    }
    return { sum.x / count, sum.y / count };
}

/// Measures a face along its own axes: `right` runs through the eyes, `down` across them.
struct Axes {
    Point origin, right, down;

    double across(Point p) const {
        return (p.x - origin.x) * right.x + (p.y - origin.y) * right.y;
    }
    double along(Point p) const {
        return (p.x - origin.x) * down.x + (p.y - origin.y) * down.y;
    }
};

struct Extent {
    Point left, right, top, bottom;
    double width, height;
};

Extent extent(const Axes &axes, const float *points, int count) {
    Extent e = {};
    double low = 1e30, high = -1e30, up = 1e30, down = -1e30;
    for (int i = 0; i < count; i++) {
        const Point p = { points[i * 2], points[i * 2 + 1] };
        const double x = axes.across(p), y = axes.along(p);
        if (x < low) {
            low = x;
            e.left = p;
        }
        if (x > high) {
            high = x;
            e.right = p;
        }
        if (y < up) {
            up = y;
            e.top = p;
        }
        if (y > down) {
            down = y;
            e.bottom = p;
        }
    }
    e.width = high - low;
    e.height = down - up;
    return e;
}

double smoothed(double low, double high, double value) {
    const double t = std::max(0.0, std::min(1.0, (value - low) / (high - low)));
    return t * t * (3.0 - 2.0 * t);
}

/// Still when the face is still, quick when it moves (the "one euro" filter).
class Follower {
public:
    void configure(double calm, double eager) {
        _calm = calm;
        _eager = eager;
    }
    double update(double value, double dt) {
        if (!_started) {
            _started = true;
            _value = value;
            _speed = 0.0;
            return value;
        }
        const double speed = (value - _raw) / dt;
        _speed += (speed - _speed) * share(4.0, dt);
        _value += (value - _value) * share(_calm + _eager * std::fabs(_speed), dt);
        _raw = value;
        return _value;
    }
    void start(double value) {
        _started = true;
        _value = value;
        _raw = value;
        _speed = 0.0;
    }
    static double share(double cutoff, double dt) {
        const double t = 1.0 / (2.0 * 3.14159265358979 * cutoff);
        return 1.0 / (1.0 + t / dt);
    }
    double value() const {
        return _value;
    }
    double speed() const {
        return _speed;
    }

private:
    bool _started = false;
    double _calm = 1.0, _eager = 0.0, _value = 0.0, _raw = 0.0, _speed = 0.0;
};

} // namespace

struct RGFaceTracker {
    bool started = false;
    double time = 0.0, focal = 1000.0;
    Fit fit = {};
    Follower x, y, scale, mouth, leftEye, rightEye;
    Quat turn = { 1.0, 0.0, 0.0, 0.0 }, rawTurn = { 1.0, 0.0, 0.0, 0.0 };
    Vec3 spin = { 0.0, 0.0, 0.0 };
    /// How wide this person's eyes are when open.
    double openEye = 0.30;

    void fill(RGFacePose *pose, double ahead) const {
        const double size = scale.value();
        const Quat q = normalized(product(fromVector({ spin.x * ahead, spin.y * ahead, spin.z * ahead }), turn));
        const Mat3 rotation = toMatrix(q);
        pose->centerX = (float)(x.value() + x.speed() * ahead);
        pose->centerY = (float)(y.value() + y.speed() * ahead);
        pose->scale = (float)size;
        pose->perspective = (float)(size / focal);
        for (int i = 0; i < 9; i++) {
            pose->rotation[i] = (float)rotation.m[i];
        }
        const double gap = mouth.value();
        // The lips of the head are 1.2 before its hinge.
        pose->jaw = (float)std::min(0.46, std::atan2(std::max(0.0, gap - 0.035), 1.2));
        pose->mouth = (float)smoothed(0.03, 0.55, gap);
        pose->leftEye = (float)leftEye.value();
        pose->rightEye = (float)rightEye.value();
    }
};

RGFaceTracker *RGFaceTrackerCreate(void) {
    RGFaceTracker *tracker = new RGFaceTracker();
    return tracker;
}

void RGFaceTrackerDestroy(RGFaceTracker *tracker) {
    delete tracker;
}

int RGFaceTrackerUpdate(RGFaceTracker *tracker, const RGFaceLandmarks *landmarks, float focal, double time, RGFacePose *pose) {
    if (landmarks->firstEyeCount < 3 || landmarks->secondEyeCount < 3 || landmarks->noseCount < 3 || landmarks->outerLipsCount < 4) {
        return 0;
    }
    const float *left = landmarks->firstEye, *right = landmarks->secondEye;
    int leftCount = landmarks->firstEyeCount, rightCount = landmarks->secondEyeCount;
    Point a = mean(left, leftCount), b = mean(right, rightCount);
    const Point mouthCenter = mean(landmarks->outerLips, landmarks->outerLipsCount);
    // The mouth is below the eyes, also when the head hangs upside down: that tells the left of the face.
    if ((b.x - a.x) * (mouthCenter.y - a.y) - (b.y - a.y) * (mouthCenter.x - a.x) < 0.0) {
        std::swap(a, b);
        std::swap(left, right);
        std::swap(leftCount, rightCount);
    }
    const double distance = std::hypot(b.x - a.x, b.y - a.y);
    if (!(distance > 4.0)) {
        return 0;
    }
    Axes axes;
    axes.origin = { (a.x + b.x) * 0.5, (a.y + b.y) * 0.5 };
    axes.right = { (b.x - a.x) / distance, (b.y - a.y) / distance };
    axes.down = { -axes.right.y, axes.right.x };

    const Extent eyeA = extent(axes, left, leftCount), eyeB = extent(axes, right, rightCount);
    const Extent nose = extent(axes, landmarks->nose, landmarks->noseCount);
    const Extent lips = extent(axes, landmarks->outerLips, landmarks->outerLipsCount);

    const Match matches[] = {
        { { -0.50, 0.00, 0.00 }, a, 3.0 },
        { { 0.50, 0.00, 0.00 }, b, 3.0 },
        { { -0.74, 0.01, -0.12 }, eyeA.left, 0.8 },
        { { -0.27, -0.03, 0.00 }, eyeA.right, 0.8 },
        { { 0.27, -0.03, 0.00 }, eyeB.left, 0.8 },
        { { 0.74, 0.01, -0.12 }, eyeB.right, 0.8 },
        { { -0.27, -0.60, 0.20 }, nose.left, 0.7 },
        { { 0.27, -0.60, 0.20 }, nose.right, 0.7 },
        { { 0.00, -0.70, 0.30 }, nose.bottom, 1.0 },
        { { 0.00, -0.98, 0.28 }, lips.top, 0.9 },
        { { -0.40, -1.08, 0.12 }, lips.left, 0.35 },
        { { 0.40, -1.08, 0.12 }, lips.right, 0.35 },
    };

    Fit fit;
    const double sinceLast = time - tracker->time;
    const bool follows = tracker->started && sinceLast > 0.0 && sinceLast < 0.5;
    if (follows) {
        fit = tracker->fit;
    } else {
        fit.turn = fromVector({ 0.0, 0.0, -std::atan2(b.y - a.y, b.x - a.x) });
        fit.x = axes.origin.x;
        fit.y = axes.origin.y;
        fit.scale = distance;
    }
    // The measured turn outweighs the points: they say how far the nose stands out, which is a long or a crooked nose as
    // often as a turned head.
    const Look look = { landmarks->yaw, landmarks->pitch, landmarks->knowsTurn ? 1.5 : 0.0, { axes.right.x, -axes.right.y } };
    if (!adjust(fit, matches, (int)(sizeof(matches) / sizeof(matches[0])), focal, look)) {
        return 0;
    }
    // Turned away beyond what a camera can tell, or no face at all.
    const Mat3 rotation = toMatrix(fit.turn);
    if (rotation.m[8] < 0.25 || fit.scale > distance * 4.0) {
        return 0;
    }

    const double gap = landmarks->innerLipsCount >= 4 ? extent(axes, landmarks->innerLips, landmarks->innerLipsCount).height / fit.scale : 0.0;
    const double shapeA = eyeA.height / std::max(1.0, eyeA.width), shapeB = eyeB.height / std::max(1.0, eyeB.width);
    const double widest = std::max(shapeA, shapeB);
    tracker->openEye += (widest - tracker->openEye) * (widest > tracker->openEye ? 0.10 : 0.004);
    const double open = std::max(0.16, std::min(0.45, tracker->openEye));
    const double openA = smoothed(0.42, 0.72, shapeA / open), openB = smoothed(0.42, 0.72, shapeB / open);

    if (!follows) {
        tracker->x.configure(1.6, 0.040 / fit.scale * 100.0);
        tracker->y.configure(1.6, 0.040 / fit.scale * 100.0);
        tracker->scale.configure(1.0, 0.030 / fit.scale * 100.0);
        tracker->mouth.configure(5.0, 6.0);
        tracker->leftEye.configure(9.0, 2.0);
        tracker->rightEye.configure(9.0, 2.0);
        tracker->x.start(fit.x);
        tracker->y.start(fit.y);
        tracker->scale.start(fit.scale);
        tracker->mouth.start(gap);
        tracker->leftEye.start(openA);
        tracker->rightEye.start(openB);
        tracker->turn = fit.turn;
        tracker->rawTurn = fit.turn;
        tracker->spin = { 0.0, 0.0, 0.0 };
    } else {
        tracker->x.update(fit.x, sinceLast);
        tracker->y.update(fit.y, sinceLast);
        tracker->scale.update(fit.scale, sinceLast);
        tracker->mouth.update(gap, sinceLast);
        tracker->leftEye.update(openA, sinceLast);
        tracker->rightEye.update(openB, sinceLast);

        const Quat was = tracker->rawTurn;
        const Vec3 change = toVector(product(fit.turn, { was.w, -was.x, -was.y, -was.z }));
        const double calm = Follower::share(4.0, sinceLast);
        tracker->spin.x += (change.x / sinceLast - tracker->spin.x) * calm;
        tracker->spin.y += (change.y / sinceLast - tracker->spin.y) * calm;
        tracker->spin.z += (change.z / sinceLast - tracker->spin.z) * calm;
        const double speed = std::sqrt(tracker->spin.x * tracker->spin.x + tracker->spin.y * tracker->spin.y + tracker->spin.z * tracker->spin.z);
        const double share = Follower::share(0.9 + 3.4 * std::max(0.0, speed - 0.2), sinceLast);
        const Quat now = tracker->turn;
        const Vec3 left_ = toVector(product(fit.turn, { now.w, -now.x, -now.y, -now.z }));
        tracker->turn = normalized(product(fromVector({ left_.x * share, left_.y * share, left_.z * share }), now));
        tracker->rawTurn = fit.turn;
    }
    tracker->fit = fit;
    tracker->time = time;
    tracker->focal = focal;
    tracker->started = true;
    tracker->fill(pose, 0.0);
    return 1;
}

void RGFaceTrackerPredict(const RGFaceTracker *tracker, double time, RGFacePose *pose) {
    tracker->fill(pose, std::max(0.0, std::min(0.05, time - tracker->time)));
}
