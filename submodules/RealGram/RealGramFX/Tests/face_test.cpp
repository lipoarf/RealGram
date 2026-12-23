// Turns a made-up face about and checks that the tracker follows it.
#include <RealGramFX/RGFacePose.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <random>
#include <vector>

struct Head {
    double yaw, pitch, roll, x, y, scale, mouth, eyes;
};

static void rotate(const Head &h, double *m) {
    const double cy = cos(h.yaw), sy = sin(h.yaw), cp = cos(h.pitch), sp = sin(h.pitch), cr = cos(h.roll), sr = sin(h.roll);
    const double a[9] = { cy, 0, sy, sp * sy, cp, -sp * cy, -cp * sy, sp, cp * cy };
    for (int j = 0; j < 3; j++) {
        m[j] = cr * a[j] - sr * a[3 + j];
        m[3 + j] = sr * a[j] + cr * a[3 + j];
        m[6 + j] = a[6 + j];
    }
}

static const double kFocal = 950.0;

static std::vector<float> see(const Head &h, const std::vector<std::vector<double>> &points, std::mt19937 &random, double noise) {
    double m[9];
    rotate(h, m);
    std::normal_distribution<double> shake(0.0, 1.0);
    std::vector<float> result;
    for (const auto &p : points) {
        const double x = m[0] * p[0] + m[1] * p[1] + m[2] * p[2], y = m[3] * p[0] + m[4] * p[1] + m[5] * p[2], z = m[6] * p[0] + m[7] * p[1] + m[8] * p[2];
        const double k = h.scale / (1.0 - z * h.scale / kFocal);
        result.push_back((float)(h.x + x * k + shake(random) * noise));
        result.push_back((float)(h.y - y * k + shake(random) * noise));
    }
    return result;
}

/// `crooked` moves the nose and the lips aside, as on a face that is not quite even; `turnNoise` is how far off somebody
/// else measures the turn, less than 0 when nobody does.
static int run(RGFaceTracker *tracker, const Head &h, double time, std::mt19937 &random, double noise, RGFacePose *pose, double turnNoise = -1.0, double crooked = 0.0) {
    const double e = 0.075 * h.eyes, g = h.mouth * 0.5;
    auto eye = [&](double side) {
        return see(h, { { side * 0.74, 0.01, -0.12 }, { side * 0.62, e, -0.02 }, { side * 0.42, e, 0.0 }, { side * 0.27, -0.03, 0.0 }, { side * 0.42, -e, 0.0 }, { side * 0.62, -e, -0.02 } }, random, noise);
    };
    const auto a = eye(1.0), b = eye(-1.0);
    const auto nose = see(h, { { -0.1 + crooked, -0.2, 0.15 }, { -0.27 + crooked, -0.60, 0.20 }, { crooked, -0.70, 0.30 }, { 0.27 + crooked, -0.60, 0.20 }, { 0.1 + crooked, -0.2, 0.15 } }, random, noise);
    const auto lips = see(h, { { -0.40 + crooked, -1.08, 0.12 }, { crooked, -0.98, 0.28 }, { 0.40 + crooked, -1.08, 0.12 }, { crooked, -1.22 - h.mouth, 0.24 } }, random, noise);
    const auto inner = see(h, { { -0.3, -1.08, 0.14 }, { 0.0, -1.06, 0.24 }, { 0.3, -1.08, 0.14 }, { 0.0, -1.08 - g * 2.0, 0.22 } }, random, noise);
    RGFaceLandmarks landmarks = { a.data(), 6, b.data(), 6, nose.data(), 5, lips.data(), 4, inner.data(), 4, 0.0f, 0.0f, 0 };
    if (turnNoise >= 0.0) {
        std::normal_distribution<double> shake(0.0, 1.0);
        landmarks.yaw = (float)(h.yaw + shake(random) * turnNoise);
        landmarks.pitch = (float)(h.pitch + shake(random) * turnNoise);
        landmarks.knowsTurn = 1;
    }
    return RGFaceTrackerUpdate(tracker, &landmarks, (float)kFocal, time, pose);
}

static double angleTo(const RGFacePose &pose, const Head &h) {
    double m[9], trace = 0.0;
    rotate(h, m);
    for (int i = 0; i < 9; i++) {
        trace += m[i] * pose.rotation[i];
    }
    return acos(std::max(-1.0, std::min(1.0, (trace - 1.0) / 2.0))) * 57.2958;
}

#define CHECK(condition, ...) do { if (!(condition)) { printf("FAILED line %d: %s; ", __LINE__, #condition); printf(__VA_ARGS__); printf("\n"); failed += 1; } } while (0)

int main() {
    std::mt19937 random(5);
    int failed = 0;
    RGFacePose pose;
    std::uniform_real_distribution<double> any(-1.0, 1.0);
    double worst = 0.0, total = 0.0;
    for (int i = 0; i < 400; i++) {
        Head h = { any(random) * 0.75, any(random) * 0.45, any(random) * 0.9, 480 + any(random) * 200, 600 + any(random) * 200, 130 + any(random) * 60, 0.0, 1.0 };
        RGFaceTracker *tracker = RGFaceTrackerCreate();
        const int found = run(tracker, h, 1.0, random, 0.0, &pose);
        CHECK(found == 1, "yaw %.2f pitch %.2f roll %.2f", h.yaw, h.pitch, h.roll);
        const double error = angleTo(pose, h);
        worst = std::max(worst, error);
        total += error;
        CHECK(std::hypot(pose.centerX - h.x, pose.centerY - h.y) < h.scale * 0.06, "centre off by %.1f", std::hypot(pose.centerX - h.x, pose.centerY - h.y));
        RGFaceTrackerDestroy(tracker);
    }
    printf("any pose: %.2f degrees off on average, %.2f at worst\n", total / 400.0, worst);
    CHECK(worst < 8.0, "%.2f", worst);

    // An uneven face is not a turned one, once its turn was measured, whatever way the head hangs.
    double alone = 0.0, helped = 0.0, worstHelped = 0.0;
    for (int i = 0; i < 400; i++) {
        const Head h = { any(random) * 0.6, any(random) * 0.3, any(random) * 0.7, 480, 600, 140, 0.0, 1.0 };
        const double crooked = any(random) > 0.0 ? 0.09 : -0.09;
        for (int measured = 0; measured < 2; measured++) {
            RGFaceTracker *tracker = RGFaceTrackerCreate();
            const int found = run(tracker, h, 1.0, random, 0.0, &pose, measured ? 0.05 : -1.0, crooked);
            CHECK(found == 1, "yaw %.2f pitch %.2f roll %.2f", h.yaw, h.pitch, h.roll);
            const double error = angleTo(pose, h);
            (measured ? helped : alone) += error / 400.0;
            if (measured) {
                worstHelped = std::max(worstHelped, error);
            }
            RGFaceTrackerDestroy(tracker);
        }
    }
    printf("uneven face: %.1f degrees off by its points, %.1f with its turn measured (%.1f at worst)\n", alone, helped, worstHelped);
    CHECK(helped < 5.5 && helped < alone * 0.6, "%.1f of %.1f", helped, alone);

    // A still head with jittering points must look still; a moving one must not be late.
    RGFaceTracker *tracker = nullptr;
    Head h = {};
    for (int measured = 0; measured < 2; measured++) {
        const double turnNoise = measured ? 0.012 : -1.0;
        random.seed(5);
        if (tracker) {
            RGFaceTrackerDestroy(tracker);
        }
        tracker = RGFaceTrackerCreate();
        h = { 0.2, 0.05, 0.1, 500, 600, 140, 0.0, 1.0 };
        double jitter = 0.0, lastX = 0.0, lastAngle[9] = {}, spin = 0.0;
        for (int i = 0; i < 90; i++) {
            run(tracker, h, i / 30.0, random, 1.0, &pose, turnNoise);
            if (i > 30) {
                jitter = std::max(jitter, std::fabs(pose.centerX - lastX));
                double trace = 0.0;
                for (int k = 0; k < 9; k++) {
                    trace += lastAngle[k] * pose.rotation[k];
                }
                spin = std::max(spin, acos(std::min(1.0, (trace - 1.0) / 2.0)) * 57.2958);
            }
            lastX = pose.centerX;
            std::copy(pose.rotation, pose.rotation + 9, lastAngle);
        }
        printf("%s\nstill: %.2f px and %.2f degrees between frames\n", measured ? "with the turn measured" : "by the points alone", jitter, spin);
        CHECK(jitter < 0.8, "%.2f", jitter);
        CHECK(spin < (measured ? 0.8 : 1.3), "%.2f", spin);
        double late = 0.0, lateTurn = 0.0;
        for (int i = 0; i < 60; i++) {
            const double t = i / 30.0;
            h.x = 500 + 150 * sin(t * 5.0);
            h.yaw = 0.5 * sin(t * 5.0);
            run(tracker, h, 3.0 + t, random, 0.7, &pose, turnNoise);
            if (i > 10) {
                late = std::max(late, std::fabs(pose.centerX - h.x));
                lateTurn = std::max(lateTurn, angleTo(pose, h));
            }
        }
        printf("shaking: %.1f px and %.1f degrees late at worst (moves %.0f px a frame)\n", late, lateTurn, 150 * 5.0 / 30.0);
        CHECK(late < 14.0, "%.1f", late);
        CHECK(lateTurn < (measured ? 6.0 : 9.0), "%.1f", lateTurn);
    }

    h = { 0, 0, 0, 500, 600, 140, 0.0, 1.0 };
    for (int i = 0; i < 30; i++) {
        run(tracker, h, 6.0 + i / 30.0, random, 0.3, &pose);
    }
    CHECK(pose.jaw < 0.03 && pose.mouth < 0.05, "jaw %.2f", pose.jaw);
    CHECK(pose.leftEye > 0.9 && pose.rightEye > 0.9, "eyes %.2f %.2f", pose.leftEye, pose.rightEye);
    h.mouth = 0.45;
    h.eyes = 0.2;
    for (int i = 0; i < 4; i++) {
        run(tracker, h, 7.0 + i / 30.0, random, 0.3, &pose);
    }
    printf("mouth open: jaw %.2f mouth %.2f, eyes shut: %.2f %.2f\n", pose.jaw, pose.mouth, pose.leftEye, pose.rightEye);
    CHECK(pose.jaw > 0.25 && pose.mouth > 0.7, "jaw %.2f mouth %.2f", pose.jaw, pose.mouth);
    CHECK(pose.leftEye < 0.15 && pose.rightEye < 0.15, "eyes %.2f %.2f", pose.leftEye, pose.rightEye);
    RGFaceTrackerDestroy(tracker);
    printf(failed ? "%d checks failed\n" : "all good\n", failed);
    return failed ? 1 : 0;
}
