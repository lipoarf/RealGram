#include <RealGramFX/RGVoiceFX.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <vector>

namespace {

const double kPi = 3.14159265358979323846;

inline float clampf(float value, float low, float high) {
    return value < low ? low : (value > high ? high : value);
}

/// Straight up to `knee`, then bends towards 1: no recording clips.
inline float softLimit(float x) {
    const float knee = 0.7f;
    const float a = std::fabs(x);
    if (a <= knee) {
        return x;
    }
    const float y = knee + (1.0f - knee) * std::tanh((a - knee) / (1.0f - knee));
    return x < 0.0f ? -y : y;
}

class Random {
public:
    float next() {
        _state = _state * 1664525u + 1013904223u;
        return (float)(int32_t)_state / 2147483648.0f;
    }

private:
    uint32_t _state = 0x1234567u;
};

class Biquad {
public:
    void lowPass(double rate, double frequency, double q) {
        const double w = angle(rate, frequency), c = std::cos(w), alpha = std::sin(w) / (2.0 * q);
        set((1.0 - c) / 2.0, 1.0 - c, (1.0 - c) / 2.0, 1.0 + alpha, -2.0 * c, 1.0 - alpha);
    }
    void highPass(double rate, double frequency, double q) {
        const double w = angle(rate, frequency), c = std::cos(w), alpha = std::sin(w) / (2.0 * q);
        set((1.0 + c) / 2.0, -(1.0 + c), (1.0 + c) / 2.0, 1.0 + alpha, -2.0 * c, 1.0 - alpha);
    }
    void bandPass(double rate, double frequency, double q) {
        const double w = angle(rate, frequency), c = std::cos(w), alpha = std::sin(w) / (2.0 * q);
        set(alpha, 0.0, -alpha, 1.0 + alpha, -2.0 * c, 1.0 - alpha);
    }
    void peak(double rate, double frequency, double q, double decibels) {
        const double w = angle(rate, frequency), c = std::cos(w), alpha = std::sin(w) / (2.0 * q);
        const double a = std::pow(10.0, decibels / 40.0);
        set(1.0 + alpha * a, -2.0 * c, 1.0 - alpha * a, 1.0 + alpha / a, -2.0 * c, 1.0 - alpha / a);
    }
    void lowShelf(double rate, double frequency, double decibels) {
        shelf(rate, frequency, decibels, 1.0);
    }
    void highShelf(double rate, double frequency, double decibels) {
        shelf(rate, frequency, decibels, -1.0);
    }

    inline float process(float x) {
        const double y = _b0 * x + _z1;
        _z1 = _b1 * x - _a1 * y + _z2;
        _z2 = _b2 * x - _a2 * y;
        return (float)y;
    }
    void reset() {
        _z1 = 0.0;
        _z2 = 0.0;
    }

private:
    static double angle(double rate, double frequency) {
        return 2.0 * kPi * std::min(frequency, rate * 0.45) / rate;
    }
    void shelf(double rate, double frequency, double decibels, double side) {
        const double w = angle(rate, frequency), c = std::cos(w) * side;
        const double a = std::pow(10.0, decibels / 40.0);
        const double beta = std::sin(w) / 2.0 * std::sqrt(2.0) * 2.0 * std::sqrt(a);
        set(a * ((a + 1.0) - (a - 1.0) * c + beta), side * 2.0 * a * ((a - 1.0) - (a + 1.0) * c), a * ((a + 1.0) - (a - 1.0) * c - beta),
            (a + 1.0) + (a - 1.0) * c + beta, side * -2.0 * ((a - 1.0) + (a + 1.0) * c), (a + 1.0) + (a - 1.0) * c - beta);
    }
    void set(double b0, double b1, double b2, double a0, double a1, double a2) {
        _b0 = b0 / a0;
        _b1 = b1 / a0;
        _b2 = b2 / a0;
        _a1 = a1 / a0;
        _a2 = a2 / a0;
    }

    double _b0 = 1.0, _b1 = 0.0, _b2 = 0.0, _a1 = 0.0, _a2 = 0.0;
    double _z1 = 0.0, _z2 = 0.0;
};

/// How loud the voice is, rising and falling at its own speeds.
class Envelope {
public:
    void configure(double rate, double attack, double release) {
        _attack = (float)(1.0 - std::exp(-1.0 / (attack * rate)));
        _release = (float)(1.0 - std::exp(-1.0 / (release * rate)));
    }
    inline float process(float x) {
        const float a = std::fabs(x);
        _value += (a - _value) * (a > _value ? _attack : _release);
        return _value;
    }
    void reset() {
        _value = 0.0f;
    }
    float value() const {
        return _value;
    }

private:
    float _attack = 1.0f, _release = 1.0f, _value = 0.0f;
};

class Delay {
public:
    void configure(int length) {
        _data.assign((size_t)std::max(length, 1), 0.0f);
        _position = 0;
    }
    inline float process(float x) {
        const float y = _data[_position];
        _data[_position] = x;
        _position = _position + 1 == _data.size() ? 0 : _position + 1;
        return y;
    }
    void reset() {
        std::fill(_data.begin(), _data.end(), 0.0f);
    }

private:
    std::vector<float> _data;
    size_t _position = 0;
};

/// Reads the voice faster or slower than it comes in, which moves its pitch and its timbre together. The reading head
/// would run out of the recording, so it jumps by whole periods of the voice: the jump whose surroundings look most
/// alike is searched for, and the two places are crossfaded.
class PitchShifter {
public:
    void configure(double rate, double ratio) {
        _ratio = ratio;
        _fade = (int)(rate * 0.009);
        _window = (int)(rate * 0.010);
        _minJump = (int)(rate * 0.0035);
        _maxJump = (int)(rate * 0.0175);
        _center = (int)(rate * latencySeconds());
        _step = std::max(1, (int)(rate / 16000.0));
        int size = 1;
        while (size < (int)(rate * 0.12)) {
            size *= 2;
        }
        _data.assign((size_t)size, 0.0f);
        _mask = size - 1;
        reset();
    }
    /// Every voice comes out this much late.
    static double latencySeconds() {
        return 0.036;
    }
    void reset() {
        std::fill(_data.begin(), _data.end(), 0.0f);
        _write = 0;
        _head = -(double)_center;
        _other = 0.0;
        _fading = 0;
    }

    inline float process(float x) {
        _data[(size_t)(_write & _mask)] = x;
        _write += 1;

        float y = read(_head);
        _head += _ratio;
        if (_fading > 0) {
            const float t = 1.0f - (float)_fading / (float)_fade;
            const float rising = t * t * (3.0f - 2.0f * t);
            y = y * (1.0f - rising) + read(_other) * rising;
            _other += _ratio;
            _fading -= 1;
            if (_fading == 0) {
                _head = _other;
            }
        } else {
            const double lag = (double)_write - _head;
            // While the head fades out it goes on moving: it must not pass the newest sample meanwhile.
            if (_ratio > 1.0 && lag < (_ratio - 1.0) * _fade + _window * 0.5 + 8.0) {
                startJump(-1);
            } else if (_ratio < 1.0 && lag > (double)_center * 2.0 - 8.0) {
                startJump(1);
            }
        }
        return y;
    }

private:
    inline float sample(int64_t index) const {
        return _data[(size_t)(index & _mask)];
    }
    inline float read(double position) const {
        const double floored = std::floor(position);
        const int64_t i = (int64_t)floored;
        const float t = (float)(position - floored);
        const float a = sample(i - 1), b = sample(i), c = sample(i + 1), d = sample(i + 2);
        const float c1 = 0.5f * (c - a);
        const float c2 = a - 2.5f * b + 2.0f * c - 0.5f * d;
        const float c3 = 0.5f * (d - a) + 1.5f * (b - c);
        return ((c3 * t + c2) * t + c1) * t + b;
    }
    void startJump(int direction) {
        const int64_t head = (int64_t)std::floor(_head);
        const int half = _window / 2;
        int best = _maxJump;
        float bestScore = -2.0f;
        const float energy = energyAround(head, half);
        // Coarse, then to the sample around the best.
        for (int pass = 0; pass < 2; pass++) {
            const int step = pass == 0 ? _step : 1;
            const int from = pass == 0 ? _minJump : std::max(_minJump, best - _step);
            const int to = pass == 0 ? _maxJump : std::min(_maxJump, best + _step);
            for (int jump = from; jump <= to; jump += step) {
                const int64_t place = head + (int64_t)direction * jump;
                if (place + half + 2 >= _write) {
                    break;
                }
                float product = 0.0f;
                for (int i = -half; i < half; i += _step) {
                    product += sample(head + i) * sample(place + i);
                }
                const float score = product / (std::sqrt(energy * energyAround(place, half)) + 1e-6f);
                if (score > bestScore) {
                    bestScore = score;
                    best = jump;
                }
            }
        }
        _other = _head + (double)(direction * best);
        _fading = _fade;
    }
    float energyAround(int64_t place, int half) const {
        float energy = 0.0f;
        for (int i = -half; i < half; i += _step) {
            const float value = sample(place + i);
            energy += value * value;
        }
        return energy;
    }

    double _ratio = 1.0, _head = 0.0, _other = 0.0;
    int _fade = 1, _window = 1, _minJump = 1, _maxJump = 1, _center = 1, _step = 1, _fading = 0;
    int64_t _write = 0, _mask = 0;
    std::vector<float> _data;
};

/// A dark hall.
class Reverb {
public:
    void configure(double rate, double seconds, double damping) {
        static const double times[4] = { 0.0297, 0.0371, 0.0411, 0.0437 };
        for (int i = 0; i < 4; i++) {
            _combs[i].configure((int)(rate * times[i]));
            _gains[i] = (float)std::pow(10.0, -3.0 * times[i] / seconds);
            _damped[i] = 0.0f;
            _out[i] = 0.0f;
        }
        _allPass[0].configure((int)(rate * 0.005));
        _allPass[1].configure((int)(rate * 0.0017));
        _damping = (float)damping;
    }
    void reset() {
        for (int i = 0; i < 4; i++) {
            _combs[i].reset();
            _damped[i] = 0.0f;
            _out[i] = 0.0f;
        }
        _allPass[0].reset();
        _allPass[1].reset();
        _state[0] = 0.0f;
        _state[1] = 0.0f;
    }
    inline float process(float x) {
        float sum = 0.0f;
        for (int i = 0; i < 4; i++) {
            _out[i] = _combs[i].process(x + _damped[i] * _gains[i]);
            _damped[i] += (_out[i] - _damped[i]) * (1.0f - _damping);
            sum += _out[i];
        }
        sum *= 0.25f;
        for (int i = 0; i < 2; i++) {
            const float input = sum + _state[i] * 0.6f;
            const float output = _state[i] - input * 0.6f;
            _state[i] = _allPass[i].process(input);
            sum = output;
        }
        return sum;
    }

private:
    Delay _combs[4], _allPass[2];
    float _gains[4] = {}, _damped[4] = {}, _out[4] = {}, _state[2] = {}, _damping = 0.0f;
};

class Voice {
public:
    virtual ~Voice() {
    }
    virtual void reset() = 0;
    virtual float process(float x) = 0;
    /// How long the voice sounds after the last word, in seconds.
    virtual double tail() const {
        return 0.0;
    }
    /// The recording is over: `process` now gets silence for `tail` seconds.
    virtual void finish() {
    }
};

class HeliumVoice : public Voice {
public:
    explicit HeliumVoice(double rate) {
        _shifter.configure(rate, 1.62);
        _low.highPass(rate, 220.0, 0.707);
        _air.highShelf(rate, 5200.0, -3.0);
        _presence.peak(rate, 2600.0, 0.9, 2.5);
    }
    void reset() override {
        _shifter.reset();
        _low.reset();
        _air.reset();
        _presence.reset();
    }
    float process(float x) override {
        return _air.process(_presence.process(_low.process(_shifter.process(x)))) * 1.15f;
    }

private:
    PitchShifter _shifter;
    Biquad _low, _air, _presence;
};

/// Two throats an octave apart, a growl in the loudness and a dark hall behind.
class DemonVoice : public Voice {
public:
    explicit DemonVoice(double rate): _rate(rate) {
        _deep.configure(rate, 0.64);
        _abyss.configure(rate, 0.5);
        _rough.configure(rate, 0.67);
        _body.lowShelf(rate, 170.0, 6.0);
        _rumble.highPass(rate, 45.0, 0.707);
        _abyssLow.lowPass(rate, 700.0, 0.707);
        _words.peak(rate, 2100.0, 0.8, 5.0);
        _hall.configure(rate, 1.5, 0.55);
        _envelope.configure(rate, 0.004, 0.08);
    }
    void reset() override {
        _deep.reset();
        _abyss.reset();
        _rough.reset();
        _body.reset();
        _rumble.reset();
        _abyssLow.reset();
        _words.reset();
        _hall.reset();
        _envelope.reset();
        _phase = 0.0;
        _drift = 0.0f;
    }
    float process(float x) override {
        // The growl wanders in speed, or it sounds like a motor.
        _drift += (_random.next() - _drift) * 0.0004f;
        _phase += (31.0 + (double)_drift * 260.0) / _rate;
        _phase -= std::floor(_phase);
        const float growl = 0.78f + 0.22f * (float)std::sin(2.0 * kPi * _phase);

        float y = _deep.process(x) + _rough.process(x) * 0.55f;
        y += _abyssLow.process(_abyss.process(x)) * 0.9f;
        y = _words.process(_body.process(y * growl));
        const float driven = std::tanh(y * 2.2f) * 0.42f;
        y = _rumble.process(y * 0.35f + driven);
        return (y * 0.92f + _hall.process(y) * 0.55f) * 0.74f;
    }
    double tail() const override {
        return 1.1;
    }

private:
    double _rate, _phase = 0.0;
    float _drift = 0.0f;
    PitchShifter _deep, _abyss, _rough;
    Biquad _body, _rumble, _abyssLow, _words;
    Reverb _hall;
    Envelope _envelope;
    Random _random;
};

/// A vocoder: the loudness of the voice in each of its bands plays the same band of a machine's hum.
class RobotVoice : public Voice {
public:
    explicit RobotVoice(double rate): _rate(rate) {
        const double low = 130.0, high = 7600.0;
        const double step = std::pow(high / low, 1.0 / (double)(kBands - 1));
        for (int i = 0; i < kBands; i++) {
            const double frequency = low * std::pow(step, (double)i);
            const double q = 1.0 / (std::sqrt(step) - 1.0 / std::sqrt(step)) * 1.15;
            for (int stage = 0; stage < 2; stage++) {
                _analysis[i][stage].bandPass(rate, frequency, q);
                _synthesis[i][stage].bandPass(rate, frequency, q);
            }
            _levels[i].configure(rate, 0.004, 0.018);
            // The hum has less of the high bands than a voice.
            _gains[i] = (float)std::pow(frequency / 500.0, 0.42);
            _hiss[i] = (float)clampf((float)((frequency - 2200.0) / 4000.0), 0.0f, 1.0f);
        }
        _delay.configure((int)(rate * PitchShifter::latencySeconds()));
        _metal.configure((int)(rate * 0.0062));
        _low.highPass(rate, 90.0, 0.707);
        _consonants.highPass(rate, 4200.0, 0.707);
    }
    void reset() override {
        for (int i = 0; i < kBands; i++) {
            for (int stage = 0; stage < 2; stage++) {
                _analysis[i][stage].reset();
                _synthesis[i][stage].reset();
            }
            _levels[i].reset();
        }
        _delay.reset();
        _metal.reset();
        _low.reset();
        _consonants.reset();
        _phases[0] = 0.0;
        _phases[1] = 0.33;
        _phases[2] = 0.71;
        _echo = 0.0f;
    }
    float process(float input) override {
        const float x = _delay.process(input);
        static const double notes[3] = { 98.0, 98.9, 147.0 };
        static const float weights[3] = { 0.5f, 0.35f, 0.3f };
        float hum = 0.0f;
        for (int i = 0; i < 3; i++) {
            hum += saw(_phases[i], notes[i] / _rate) * weights[i];
        }
        const float noise = _random.next();

        float y = 0.0f;
        for (int i = 0; i < kBands; i++) {
            const float band = _analysis[i][1].process(_analysis[i][0].process(x));
            const float level = _levels[i].process(band);
            const float carrier = hum * (1.0f - _hiss[i] * 0.7f) + noise * _hiss[i] * 0.55f;
            y += _synthesis[i][1].process(_synthesis[i][0].process(carrier)) * level * _gains[i];
        }
        y = y * 13.0f + _consonants.process(x) * 0.35f;
        _echo = _metal.process(y + _echo * 0.42f);
        return _low.process(y * 0.8f + _echo * 0.38f) * 2.2f;
    }
    double tail() const override {
        return 0.12;
    }

private:
    static const int kBands = 22;

    static inline float saw(double &phase, double step) {
        phase += step;
        if (phase >= 1.0) {
            phase -= 1.0;
        }
        double y = 2.0 * phase - 1.0;
        // Rounds the edge, which would whistle otherwise.
        if (phase < step) {
            const double t = phase / step;
            y -= t + t - t * t - 1.0;
        } else if (phase > 1.0 - step) {
            const double t = (phase - 1.0) / step;
            y -= t * t + t + t + 1.0;
        }
        return (float)y;
    }

    double _rate;
    double _phases[3] = { 0.0, 0.33, 0.71 };
    float _echo = 0.0f;
    float _gains[kBands] = {}, _hiss[kBands] = {};
    Biquad _analysis[kBands][2], _synthesis[kBands][2];
    Envelope _levels[kBands];
    Delay _delay, _metal;
    Biquad _low, _consonants;
    Random _random;
};

/// A walkie-talkie: the narrow band of its speaker, everything equally loud, air noise, and the clicks of its button.
class RadioVoice : public Voice {
public:
    explicit RadioVoice(double rate): _rate(rate) {
        for (int i = 0; i < 2; i++) {
            _low[i].highPass(rate, 430.0, i == 0 ? 0.54 : 1.31);
            _high[i].lowPass(rate, 2900.0, i == 0 ? 0.54 : 1.31);
            _outLow[i].highPass(rate, 380.0, 0.707);
            _outHigh[i].lowPass(rate, 3300.0, 0.707);
        }
        _honk.peak(rate, 1500.0, 1.1, 6.0);
        _envelope.configure(rate, 0.003, 0.12);
        _delay.configure((int)(rate * PitchShifter::latencySeconds()));
        reset();
    }
    void reset() override {
        for (int i = 0; i < 2; i++) {
            _low[i].reset();
            _high[i].reset();
            _outLow[i].reset();
            _outHigh[i].reset();
        }
        _honk.reset();
        _envelope.reset();
        _delay.reset();
        _time = 0.0;
        _finished = -1.0;
        _crackle = 0.0f;
    }
    float process(float input) override {
        float x = _delay.process(input);
        for (int i = 0; i < 2; i++) {
            x = _high[i].process(_low[i].process(x));
        }
        x = _honk.process(x);
        const float level = _envelope.process(x);
        x = std::tanh(x * 0.42f / (level + 0.012f) * 1.9f) * 0.62f;

        const float noise = _random.next();
        if (std::fabs(_random.next()) < 0.00012f) {
            _crackle = 0.5f * _random.next();
        }
        _crackle *= 0.985f;
        // The air is quieter under a voice, as a radio's own gain makes it.
        float y = x + noise * (0.03f - 0.018f * clampf(level * 12.0f, 0.0f, 1.0f)) + _crackle * noise * 0.4f;

        const double step = 1.0 / _rate;
        y += noise * burst(_time, 0.0, 0.07) * 0.3f;
        if (_finished >= 0.0) {
            // The button is let go: the short beep, then the squelch closes with a rush of noise.
            y *= _finished < 0.05 ? 1.0f : 0.15f;
            y += (float)std::sin(2.0 * kPi * 1240.0 * _finished) * window(_finished, 0.07, 0.16) * 0.17f;
            y += noise * burst(_finished, 0.18, 0.15) * 0.34f;
            _finished += step;
        }
        _time += step;
        for (int i = 0; i < 2; i++) {
            y = _outHigh[i].process(_outLow[i].process(y));
        }
        return y;
    }
    double tail() const override {
        return 0.37;
    }
    void finish() override {
        _finished = 0.0;
    }

private:
    static inline float window(double time, double from, double to) {
        if (time < from || time > to) {
            return 0.0f;
        }
        const double edge = 0.006;
        return (float)std::min(1.0, std::min((time - from) / edge, (to - time) / edge));
    }
    static inline float burst(double time, double from, double length) {
        if (time < from || time > from + length) {
            return 0.0f;
        }
        const double t = (time - from) / length;
        return (float)(std::min(1.0, t / 0.06) * (1.0 - t * t));
    }

    double _rate, _time = 0.0, _finished = -1.0;
    float _crackle = 0.0f;
    Biquad _low[2], _high[2], _outLow[2], _outHigh[2], _honk;
    Envelope _envelope;
    Delay _delay;
    Random _random;
};

class PlainVoice : public Voice {
public:
    explicit PlainVoice(double rate) {
        _delay.configure((int)(rate * PitchShifter::latencySeconds()));
    }
    void reset() override {
        _delay.reset();
    }
    float process(float x) override {
        return _delay.process(x);
    }

private:
    Delay _delay;
};

Voice *makeVoice(RGVoiceKind kind, double rate) {
    switch (kind) {
    case RGVoiceKindRobot:
        return new RobotVoice(rate);
    case RGVoiceKindDemon:
        return new DemonVoice(rate);
    case RGVoiceKindRadio:
        return new RadioVoice(rate);
    case RGVoiceKindHelium:
        return new HeliumVoice(rate);
    case RGVoiceKindNone:
        break;
    }
    return new PlainVoice(rate);
}

} // namespace

struct RGVoiceFX {
    double rate = 48000.0;
    RGVoiceKind kind = RGVoiceKindNone;
    Voice *voice = nullptr;
    Voice *previous = nullptr;
    int fadeLength = 1;
    int fade = 0;

    float next(float x) {
        float y = voice->process(x);
        if (previous) {
            const float t = (float)fade / (float)fadeLength;
            y = y * (1.0f - t) + previous->process(x) * t;
            fade -= 1;
            if (fade <= 0) {
                delete previous;
                previous = nullptr;
            }
        }
        // An untouched voice stays untouched.
        return kind == RGVoiceKindNone && !previous ? y : softLimit(y);
    }
};

RGVoiceFX *RGVoiceFXCreate(RGVoiceKind kind, double sampleRate) {
    RGVoiceFX *fx = new RGVoiceFX();
    fx->rate = sampleRate >= 8000.0 ? sampleRate : 48000.0;
    fx->kind = kind;
    fx->voice = makeVoice(kind, fx->rate);
    fx->fadeLength = std::max(1, (int)(fx->rate * 0.06));
    return fx;
}

void RGVoiceFXDestroy(RGVoiceFX *fx) {
    if (!fx) {
        return;
    }
    delete fx->voice;
    delete fx->previous;
    delete fx;
}

RGVoiceKind RGVoiceFXGetKind(const RGVoiceFX *fx) {
    return fx->kind;
}

void RGVoiceFXSetKind(RGVoiceFX *fx, RGVoiceKind kind) {
    if (fx->kind == kind) {
        return;
    }
    delete fx->previous;
    fx->previous = fx->voice;
    fx->fade = fx->fadeLength;
    fx->voice = makeVoice(kind, fx->rate);
    fx->kind = kind;
}

int RGVoiceFXLatency(const RGVoiceFX *fx) {
    return (int)(fx->rate * PitchShifter::latencySeconds());
}

void RGVoiceFXProcess(RGVoiceFX *fx, float *samples, int count) {
    for (int i = 0; i < count; i++) {
        samples[i] = fx->next(samples[i]);
    }
}

static inline int16_t toInt16(float value) {
    return (int16_t)std::lrintf(clampf(value * 32768.0f, -32768.0f, 32767.0f));
}

void RGVoiceFXProcessInt16(RGVoiceFX *fx, int16_t *samples, int count) {
    for (int i = 0; i < count; i++) {
        samples[i] = toInt16(fx->next((float)samples[i] / 32768.0f));
    }
}

int RGVoiceFXMaxTail(const RGVoiceFX *fx) {
    return RGVoiceFXLatency(fx) + (int)(fx->rate * fx->voice->tail()) + 1;
}

int RGVoiceFXFinishInt16(RGVoiceFX *fx, int16_t *samples, int capacity) {
    const int latency = RGVoiceFXLatency(fx);
    const int total = std::min(capacity, latency + (int)(fx->rate * fx->voice->tail()));
    const int fadeOut = std::max(1, std::min(total, (int)(fx->rate * 0.04)));
    for (int i = 0; i < total; i++) {
        if (i == latency) {
            fx->voice->finish();
        }
        float y = fx->next(0.0f);
        if (total - i <= fadeOut) {
            y *= (float)(total - i) / (float)fadeOut;
        }
        samples[i] = toInt16(y);
    }
    delete fx->previous;
    fx->previous = nullptr;
    fx->voice->reset();
    return total;
}
