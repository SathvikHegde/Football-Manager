#pragma once
#include <bit>
#include <cstdint>
#include <limits>

namespace fm::math {

constexpr float PI          = 3.14159265358979323846f;
constexpr float TWO_PI      = 6.28318530717958647692f;
constexpr float HALF_PI     = 1.57079632679489661923f;
constexpr float QUARTER_PI  = 0.78539816339744830962f;
constexpr float INV_HALF_PI = 0.63661977236758134308f;

[[nodiscard]] inline float fabs(float x) noexcept {
    return std::bit_cast<float>(std::bit_cast<uint32_t>(x) & 0x7FFFFFFFu);
}

namespace detail {

// Three-part Cody-Waite split of PI/2 (top 12 bits per term for exact k*A, k*B up to |k| <= 4096)
constexpr float PI_2_A = 1.5703125f;
constexpr float PI_2_B = 4.837512969970703125e-4f;
constexpr float PI_2_C = 7.54978995489179e-8f;

// Two-part split of ln(2) (15-bit HI so e*LN2_HI is exact for all |e| <= 255)
constexpr float LN2_HI = 0.693145751953125f;
constexpr float LN2_LO = 1.42860682030941723212e-6f;

inline void reduce_pi_2(float x, int32_t& out_k, float& out_r) noexcept {
    // Handle very large arguments cleanly without integer overflow
    if (fabs(x) > 6000.0f) {
        constexpr float TWO_PI_A = 4.0f * PI_2_A;
        constexpr float TWO_PI_B = 4.0f * PI_2_B;
        constexpr float TWO_PI_C = 4.0f * PI_2_C;
        const float cycles = x * (1.0f / TWO_PI);
        const int32_t c_int = static_cast<int32_t>(cycles);
        const float cf = static_cast<float>(c_int);
        x = ((x - cf * TWO_PI_A) - cf * TWO_PI_B) - cf * TWO_PI_C;
    }
    const float y = x * INV_HALF_PI;
    const int32_t k = static_cast<int32_t>((y >= 0.0f) ? (y + 0.5f) : (y - 0.5f));
    const float kf = static_cast<float>(k);
    out_k = k;
    out_r = ((x - kf * PI_2_A) - kf * PI_2_B) - kf * PI_2_C;
}

[[nodiscard]] inline float sin_kernel(float r) noexcept {
    const float r2 = r * r;
    float s = 2.75573192e-6f;
    s = s * r2 - 1.98412698e-4f;
    s = s * r2 + 8.33333377e-3f;
    s = s * r2 - 1.66666667e-1f;
    return r + (r * r2) * s;
}

[[nodiscard]] inline float cos_kernel(float r) noexcept {
    const float r2 = r * r;
    float c = 2.48015873e-5f;
    c = c * r2 - 1.38888892e-3f;
    c = c * r2 + 4.16666679e-2f;
    c = c * r2 - 0.5f;
    return 1.0f + r2 * c;
}

} // namespace detail

[[nodiscard]] inline float sin(float x) noexcept {
    if (!(x == x) || fabs(x) == std::numeric_limits<float>::infinity()) {
        return std::numeric_limits<float>::quiet_NaN();
    }
    if (x == 0.0f) {
        return x;
    }
    int32_t k = 0;
    float r = 0.0f;
    detail::reduce_pi_2(x, k, r);
    const uint32_t q = static_cast<uint32_t>(k) & 3u;
    switch (q) {
        case 0u:  return detail::sin_kernel(r);
        case 1u:  return detail::cos_kernel(r);
        case 2u:  return -detail::sin_kernel(r);
        default:  return -detail::cos_kernel(r);
    }
}

[[nodiscard]] inline float cos(float x) noexcept {
    if (!(x == x) || fabs(x) == std::numeric_limits<float>::infinity()) {
        return std::numeric_limits<float>::quiet_NaN();
    }
    int32_t k = 0;
    float r = 0.0f;
    detail::reduce_pi_2(x, k, r);
    const uint32_t q = static_cast<uint32_t>(k + 1) & 3u;
    switch (q) {
        case 0u:  return detail::sin_kernel(r);
        case 1u:  return detail::cos_kernel(r);
        case 2u:  return -detail::sin_kernel(r);
        default:  return -detail::cos_kernel(r);
    }
}

[[nodiscard]] inline float atan2(float y, float x) noexcept {
    if (!(x == x) || !(y == y)) {
        return x + y;
    }
    if (x == 0.0f && y == 0.0f) {
        return 0.0f;
    }

    const float ax = fabs(x);
    const float ay = fabs(y);
    const float mn = (ax < ay) ? ax : ay;
    const float mx = (ax > ay) ? ax : ay;
    const float t = mn / mx;

    constexpr float TAN_PI_8 = 0.41421356237309504880f;
    float u = t;
    float offset = 0.0f;
    if (t > TAN_PI_8) {
        u = (t - 1.0f) / (t + 1.0f);
        offset = QUARTER_PI;
    }

    const float u2 = u * u;
    float p = 1.0f / 13.0f;
    p = p * u2 - (1.0f / 11.0f);
    p = p * u2 + (1.0f / 9.0f);
    p = p * u2 - (1.0f / 7.0f);
    p = p * u2 + (1.0f / 5.0f);
    p = p * u2 - (1.0f / 3.0f);
    const float atan_u = u + (u * u2) * p;

    const float a = offset + atan_u;
    float res = (ax < ay) ? (HALF_PI - a) : a;
    if (x < 0.0f) {
        res = PI - res;
    }
    if (y < 0.0f) {
        res = -res;
    }
    return res;
}

[[nodiscard]] inline float log(float x) noexcept {
    if (!(x == x)) {
        return x;
    }
    if (x < 0.0f) {
        return std::numeric_limits<float>::quiet_NaN();
    }
    if (x == 0.0f) {
        return -std::numeric_limits<float>::infinity();
    }
    if (x == std::numeric_limits<float>::infinity()) {
        return x;
    }

    int32_t e_adj = 0;
    if (x < 1.17549435e-38f) {
        x *= 16777216.0f;
        e_adj = -24;
    }

    const uint32_t bits = std::bit_cast<uint32_t>(x);
    int32_t e = static_cast<int32_t>((bits >> 23u) & 0xFFu) - 127 + e_adj;
    float m = std::bit_cast<float>((bits & 0x007FFFFFu) | 0x3F800000u);

    constexpr float SQRT2 = 1.41421356237309504880f;
    if (m > SQRT2) {
        m *= 0.5f;
        e += 1;
    }

    const float u = (m - 1.0f) / (m + 1.0f);
    const float u2 = u * u;
    float s = 1.0f / 11.0f;
    s = s * u2 + (1.0f / 9.0f);
    s = s * u2 + (1.0f / 7.0f);
    s = s * u2 + (1.0f / 5.0f);
    s = s * u2 + (1.0f / 3.0f);
    s = s * u2 + 1.0f;
    const float ln_m = (2.0f * u) * s;

    const float ef = static_cast<float>(e);
    return (ef * detail::LN2_LO + ln_m) + ef * detail::LN2_HI;
}

[[nodiscard]] inline float exp(float x) noexcept {
    if (!(x == x)) {
        return x;
    }
    if (x > 88.722839f) {
        return std::numeric_limits<float>::infinity();
    }
    if (x < -103.972077f) {
        return 0.0f;
    }
    if (x == 0.0f) {
        return 1.0f;
    }

    constexpr float INV_LN2 = 1.44269504088896340736f;
    const float y = x * INV_LN2;
    const int32_t k = static_cast<int32_t>((y >= 0.0f) ? (y + 0.5f) : (y - 0.5f));
    const float kf = static_cast<float>(k);
    const float r = (x - kf * detail::LN2_HI) - kf * detail::LN2_LO;

    float p = 1.0f / 5040.0f;
    p = p * r + (1.0f / 720.0f);
    p = p * r + (1.0f / 120.0f);
    p = p * r + (1.0f / 24.0f);
    p = p * r + (1.0f / 6.0f);
    p = p * r + 0.5f;
    p = p * r + 1.0f;
    p = p * r + 1.0f;

    if (k >= -126 && k <= 127) {
        const float scale = std::bit_cast<float>(static_cast<uint32_t>(k + 127) << 23u);
        return p * scale;
    }
    if (k > 127) {
        const float s1 = std::bit_cast<float>(static_cast<uint32_t>(127 + 127) << 23u);
        const float s2 = std::bit_cast<float>(static_cast<uint32_t>((k - 127) + 127) << 23u);
        return (p * s1) * s2;
    }
    // Subnormal range (k < -126)
    const int32_t k2 = k + 126;
    if (k2 < -24) {
        return 0.0f;
    }
    const float s1 = std::bit_cast<float>(1u << 23u); // 2^-126
    const float s2 = std::bit_cast<float>(static_cast<uint32_t>(k2 + 127) << 23u);
    return (p * s2) * s1;
}

} // namespace fm::math
