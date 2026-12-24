// Intel D3D12 input adapter. Colour math below is derived from Mochizuki
// DLSSNR-AMD cc27501dc116bdcfbb43612e497c5ca12497574a, Windows RenoDX
// v6_common / v6_encode / v6_autoscale / v6_exposure_scale. Host glue,
// descriptor layout, replay tokens, SDR residual and fused sampling are local.
// The local vendor patch-26 Hold and compute-format patches are not enabled here.
// MIT License -- Copyright (c) 2026 mochizuki0323
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
Texture2D<float4> Original : register(t0);
Texture2D<float4> Motion : register(t1);
Texture2D<float4> Neural : register(t2);
Texture2D<float4> Exposure : register(t3);
Texture2D<float4> Proxy : register(t4);
Texture2D<float> Depth : register(t5);
RWTexture2D<float4> ProxyOut : register(u0);
RWTexture2D<float2> MotionOut : register(u1);
RWTexture2D<float3> Destination : register(u2);
RWTexture2D<float4> Destination4 : register(u3);
RWTexture2D<float4> Norm : register(u4); // 2x1: frame divisor + frozen previous stream state
RWTexture2D<float4> Commit : register(u5); // 2x1: governor + replay serial
RWTexture2D<float> DepthOut : register(u6);
cbuffer Params : register(b0) {
    uint2 Size; uint2 SourceBase;
    uint2 SourceSize; uint2 MotionSize;
    uint2 MotionBase; float2 MotionScale;
    uint Encoding; uint Curve; uint Hdr; uint Feed;
    float Divisor; float PreExposure; float ExposureScale; float Strength;
    float ShadowFloor; float ShadowRange; float HdrKnee; float ChromaClampStops;
    uint Token; uint UseMotion; float SlewStops; float ReleaseStops;
    uint GovernorMode; float SnapNow; float StyleSat; uint StyleMode;
    float GradeStrength; float StyleExposure; float StyleContrast; float Extrapolation;
    float4 Grade0; // x=ColorStrength, y=DetailStrength, z=HighlightGuard, w=ExposureEv
    float4 Grade1; // x=Shadows, y=Midtones, z=Highlights, w=Blacks
    float4 Grade2; // x=Whites, y=Contrast, z=Saturation, w=Vibrance
    float4 Grade3; // x=Temperature, y=Tint, z=GradingMode(0=off,1=post,2=pre), w=LookBrighten
    uint2 DepthSize;uint2 DepthBase;
    uint UseDepth; float LookDarken; float LookMaxBrighten; float LookMaxDarken;
    float Sharpness; float InputGain;
    float FastPasses; float FastPassesFine; float FastPassesHaloLimit;
    uint BilateralRecover;
    float ColourLimit; float HdrProtect;
    uint HudFix; uint AutoExposure; uint FrameReuseActive;
    float ReservedFlagship;
    float SkinDetail; float SkinColour; float EnvDetail; float EnvColour;
    float PreExposureEv; float PreContrast; float PreSaturation; float PreBias;
    uint PreEnabled; uint ShowSkinMask; uint DynResActive; uint DepthInverted;
    float SkinStructure; float SkinLift; float FigurineAo; float FigurineClarity;
    float FigurineBloom; float FigurineCurveStrength; uint FigurineToneCurve; uint FigurineEnabled;
};
#define Width Size.x
#define Height Size.y
#define ProxySize Size
#define NeuralSize Size
#define ColorStrength clamp(Grade0.x, 0.0f, 2.0f)
#define DetailStrength clamp(Grade0.y, 0.0f, 2.0f)
#define TransferStrength clamp(Grade0.y, 0.0f, 2.0f)
#define TransferMode 1u
#define HighlightGuardStops clamp(Grade0.z, 0.0f, 2.0f)
#define LookBrighten clamp(Grade3.w, 0.0f, 2.0f)
#define LookDarkenVal clamp(LookDarken, 0.0f, 2.0f)
#define LookMaxBrightenVal clamp(LookMaxBrighten, 0.0f, 2.0f)
#define LookMaxDarkenVal clamp(LookMaxDarken, 0.0f, 2.0f)
#define SharpnessVal clamp(Sharpness, 0.0f, 1.0f)
#define InputGainVal clamp(InputGain > 0.0f ? InputGain : 1.0f, 0.25f, 4.0f)
float style_curve(float x) {
    if (StyleMode == 1u) {
        float v = saturate(x * StyleExposure);
        return saturate(v + (v*v*(3.0f-2.0f*v)-v)*StyleContrast);
    }
    return saturate(x);
}
float hue_to_rgb(float p, float q, float t) {
    t = frac(t);
    if (t < 1.0f / 6.0f) return p + (q - p) * 6.0f * t;
    if (t < 0.5f) return q;
    if (t < 2.0f / 3.0f) return p + (q - p) * (2.0f / 3.0f - t) * 6.0f;
    return p;
}
float3 style_grade(float3 nr) {
    if (StyleMode == 0u) return nr;
    float3 c = float3(style_curve(nr.r), style_curve(nr.g), style_curve(nr.b));
    float maximum = max(c.r, max(c.g, c.b));
    float minimum = min(c.r, min(c.g, c.b));
    float lightness = (maximum + minimum) * 0.5f;
    float difference = maximum - minimum;
    float hue = 0.0f, saturation = 0.0f;
    if (difference > 0.0f) {
        saturation = (lightness > 0.5f)
            ? difference / max(2.0f - maximum - minimum, 1e-6f)
            : difference / max(maximum + minimum, 1e-6f);
        if (maximum == c.r)
            hue = (c.g - c.b) / difference + ((c.g < c.b) ? 6.0f : 0.0f);
        else if (maximum == c.g)
            hue = (c.b - c.r) / difference + 2.0f;
        else
            hue = (c.r - c.g) / difference + 4.0f;
        hue *= 1.0f / 6.0f;
    }
    saturation = saturate(saturation * StyleSat);
    float q = (lightness < 0.5f) ? lightness * (1.0f + saturation)
                                 : lightness + saturation - lightness * saturation;
    float p = 2.0f * lightness - q;
    return saturate(float3(hue_to_rgb(p, q, hue + 1.0f / 3.0f),
                           hue_to_rgb(p, q, hue),
                           hue_to_rgb(p, q, hue - 1.0f / 3.0f)));
}

// Display proxy curve (the Curve == 1 branch of v6_encode) as a function of
// the max channel m in proxy units: f = shoulder(toe(m)).  The encode scales
// all three channels by g(m) = f(m) / m, so P = x * g(m) and max(P) = f(m):
// the curve is recoverable from the proxy alone, at proxy resolution.
static const float kDisplayToeA = 0.014;
static const float kDisplayToeB = 0.001;
static const float kDisplayKnee = 0.75;
static const float kDisplayShoulderRate = 5.770780;

float DisplayCurve(float m) {
  const float t = m + kDisplayToeA * m / (m + kDisplayToeB);
  return t > kDisplayKnee
      ? kDisplayKnee
          + (1.0 - kDisplayKnee)
              * (1.0 - exp(-kDisplayShoulderRate * (t - kDisplayKnee)))
      : t;
}

// s(m) = d(srgb(f)) / d(ln m): how much ENCODED proxy signal one neper of
// scene brightness produces.  The model reads and writes the sRGB-encoded
// plane, so its error is uniform there, not in linear light; 1/s is then the
// nepers of scene change per unit of model error - the conditioning of the
// inverse - and it collapses on the shoulder.
float DisplayCurveLogSlope(float m) {
  const float t = m + kDisplayToeA * m / (m + kDisplayToeB);
  const float toe_slope =
      1.0 + kDisplayToeA * kDisplayToeB / ((m + kDisplayToeB) * (m + kDisplayToeB));
  const float shoulder_slope = t > kDisplayKnee
      ? (1.0 - kDisplayKnee) * kDisplayShoulderRate
          * exp(-kDisplayShoulderRate * (t - kDisplayKnee))
      : 1.0;
  const float f = DisplayCurve(m);
  const float encode_slope = f > 0.0031308
      ? (1.055 / 2.4) * pow(f, 1.0 / 2.4 - 1.0)
      : 12.92;
  return m * toe_slope * shoulder_slope * encode_slope;
}

// Exact inverse: the shoulder by its log, the toe by the positive root of
// m^2 + (A + B - t) m - t B = 0, taken in the cancellation-free form on each
// sign of b (the dark range has b < 0 and would lose every digit otherwise).
// u == 1 maps to a finite value; the damping weight is ~0 there anyway.
float DisplayCurveInverse(float u) {
  const float t = u > kDisplayKnee
      ? kDisplayKnee
          - log(max(1.0 - (u - kDisplayKnee) / (1.0 - kDisplayKnee), 1e-7))
              / kDisplayShoulderRate
      : u;
  const float b = t - kDisplayToeA - kDisplayToeB;
  const float root = sqrt(b * b + 4.0 * t * kDisplayToeB);
  return b < 0.0 ? 2.0 * t * kDisplayToeB / (root - b) : 0.5 * (b + root);
}

// Pure colour math shared by the codec families (legacy_common, v6_common)
// and the NR look stage (look_common).  No resources and no constants here:
// each family declares its own bindings and cbuffer over the same registers,
// so only functions can be shared.

float Luminance(float3 color) {
  return dot(color, float3(0.212639, 0.715169, 0.072192));
}

float3 SrgbEncode(float3 color) {
  color = saturate(color);
  return color <= 0.0031308
      ? color * 12.92
      : 1.055 * pow(color, 1.0 / 2.4) - 0.055;
}

float3 SrgbDecode(float3 color) {
  color = saturate(color);
  return color <= 0.04045
      ? color / 12.92
      : pow((color + 0.055) / 1.055, 2.4);
}

// The restore's maximum gate is spatial data, so a hard comparison after
// interpolation still makes a full-pedestal step when it crosses the gate.
// Smooth mode tapers only inside the admitted dark range: full restoration
// below half the gate, none at or above it. The previous hard gate remains
// selectable for both codec families.
float BlackRestoreWeight(float block_maximum, float dark_gate, bool smooth_gate) {
  return smooth_gate && dark_gate > 0.0
      ? 1.0 - smoothstep(0.5 * dark_gate, dark_gate, block_maximum)
      : (block_maximum <= dark_gate ? 1.0 : 0.0);
}

// Per-pixel denominator-floor trust for the N/P ratio gain (luma and chroma):
// where the proxy sits at the floor the ratio is noise and cannot support any
// bounded correction. It is a mathematical bound, not a frame-health or
// engagement heuristic.  Users: v6_resolve (the Display transfer), the
// look stage (N' = n * 2^(t * (e' - e)), so floor pixels keep the network's
// value) and UpgradeToneMap's neural-floor chroma guard (v6_common, Curve 2).
float ProxyFloorTrust(float3 proxy_linear) {
  const float m = max(proxy_linear.x, max(proxy_linear.y, proxy_linear.z));
  return smoothstep(1.0 / 1024.0, 1.0 / 64.0, m);
}


// ST.2084 (PQ) transfer, reference white normalized to 1.0 = 10000 nits.
float3 LinearToPQ(float3 lin) {
  lin = saturate(lin);
  const float m1 = 0.1593017578125;
  const float m2 = 78.84375;
  const float c1 = 0.8359375;
  const float c2 = 18.8515625;
  const float c3 = 18.6875;
  float3 x = pow(lin, m1);
  float3 y = (c1 + c2 * x) / (1.0 + c3 * x);
  return pow(y, m2);
}

float3 PQToLinear(float3 pq) {
  pq = saturate(pq);
  const float m1 = 0.1593017578125;
  const float m2 = 78.84375;
  const float c1 = 0.8359375;
  const float c2 = 18.8515625;
  const float c3 = 18.6875;
  float3 x = pow(pq, 1.0 / m2);
  float3 y = max(x - c1, 0.0) / (c2 - c3 * x);
  return pow(y, 1.0 / m1);
}

// Display-referred SDR in a float buffer (NRSourceEncoding=1, Encoding 3):
// the sRGB transfer extended past [0, 1] by mirroring it through zero and
// continuing the power segment (the scRGB convention), so a float buffer's
// negative or over-white values survive the linearize -> commit round trip
// that SrgbEncode / SrgbDecode, which clip for the proxy, would cut off.
float3 SrgbDecodeExtended(float3 encoded) {
  const float3 a = abs(encoded);
  return sign(encoded) * (a <= 0.04045 ? a / 12.92 : pow((a + 0.055) / 1.055, 2.4));
}

float3 SrgbEncodeExtended(float3 lin) {
  const float3 a = abs(lin);
  return sign(lin) * (a <= 0.0031308 ? a * 12.92 : 1.055 * pow(a, 1.0 / 2.4) - 0.055);
}

// Encoding 4 (rc11, an HDR10 swapchain at the Present hook point): PQ with
// BT.2020 primaries.  The whole v6 chain between linearize and commit is
// BT.709 linear (the proxy is BT.709 display-referred), so the linearize
// converts after the PQ decode and the commit converts back before the PQ
// encode.  Colours outside BT.709 go negative in between, which ClampAp1
// already carries (AP1 contains BT.2020); linear D65, ITU-R BT.2087.
float3 Bt2020ToBt709(float3 color) {
  const float3x3 m = {
    1.6604910, -0.5876411, -0.0728499,
    -0.1245505, 1.1328999, -0.0083494,
    -0.0181508, -0.1005789, 1.1187297,
  };
  return mul(m, color);
}

float3 Bt709ToBt2020(float3 color) {
  const float3x3 m = {
    0.6274040, 0.3292820, 0.0433136,
    0.0690970, 0.9195400, 0.0113612,
    0.0163916, 0.0880132, 0.8955950,
  };
  return mul(m, color);
}

float3 CbrtSigned(float3 value) {
  return sign(value) * pow(abs(value), 1.0 / 3.0);
}

float3 ToOkLab(float3 color) {
  const float3x3 rgb_to_lms = {
    0.4122214708, 0.5363325363, 0.0514459929,
    0.2119034982, 0.6806995451, 0.1073969566,
    0.0883024619, 0.2817188376, 0.6299787005
  };
  const float3x3 lms_to_lab = {
    0.2104542553, 0.7936177850, -0.0040720468,
    1.9779984951, -2.4285922050, 0.4505937099,
    0.0259040371, 0.7827717662, -0.8086757660
  };
  return mul(lms_to_lab, CbrtSigned(mul(rgb_to_lms, color)));
}

float3 FromOkLab(float3 lab) {
  const float3x3 lab_to_lms = {
    1.0, 0.3963377774, 0.2158037573,
    1.0, -0.1055613458, -0.0638541728,
    1.0, -0.0894841775, -1.2914855480
  };
  const float3x3 lms_to_rgb = {
    4.0767416621, -3.3077115913, 0.2309699292,
    -1.2684380046, 2.6097574011, -0.3413193965,
    -0.0041960863, -0.7034186147, 1.7076147010
  };
  float3 lms = mul(lab_to_lms, lab);
  return mul(lms_to_rgb, lms * lms * lms);
}

float3 ClampAp1(float3 color) {
  const float3x3 bt709_to_ap1 = {
    0.613097, 0.339523, 0.047379,
    0.070194, 0.916354, 0.013452,
    0.020616, 0.109570, 0.869815
  };
  const float3x3 ap1_to_bt709 = {
    1.705051, -0.621792, -0.083259,
    -0.130256, 1.140805, -0.010548,
    -0.024003, -0.128969, 1.152972
  };
  return mul(ap1_to_bt709, max(0.0, mul(bt709_to_ap1, color)));
}

float3 HueOkLab(float3 incorrect, float3 correct) {
  float3 incorrect_lab = ToOkLab(incorrect);
  const float3 correct_lab = ToOkLab(correct);
  const float incorrect_chroma = length(incorrect_lab.yz);
  const float correct_chroma = length(correct_lab.yz);
  incorrect_lab.yz = correct_lab.yz
      * (correct_chroma == 0.0 ? 1.0 : incorrect_chroma / correct_chroma);
  return ClampAp1(FromOkLab(incorrect_lab));
}

float3 UpgradeToneMap(float3 original, float3 proxy, float3 neural) {
  const float original_y = Luminance(original);
  const float proxy_y = Luminance(proxy);
  const float neural_y = Luminance(neural);
  // The DLSSNR proxy output can be degenerate/empty for some HDR inputs (e.g. a
  // PQ buffer linearized through sRGB).  With TransferStrength=1 the ratio path
  // below sets ratio=0 when neural_y==0, which makes `scaled` (and therefore
  // `upgraded`) collapse to black; with ColorStrength=0 the final result is then
  // original*0 -> a fully black frame.  Preserve the original scene instead.
  // Single-exit: FXC X4000-proof (every path returns an initialized value).
  float3 result = original;
  [branch]
  if (neural_y > 1e-5) {
    float ratio = original_y / max(proxy_y, 1e-6);
    if (original_y >= proxy_y) {
      const float new_y = neural_y + max(0.0, original_y - proxy_y);
      ratio = new_y / neural_y;
    }
    float3 scaled = HueOkLab(neural * ratio, neural);
    // Neural-floor chroma guard (Curve 2; ported from v6.6.0's C6).  `ratio`
    // carries the neural colour to the target luminance; for a degenerate
    // neural result (near-black, one channel at a few 8-bit codes) over a
    // bright original it reaches 1e3-1e5 and turned an orange highlight
    // green (harness C6: 40 stops of chroma error).  The colour falls back
    // to the original's only where the neural value sits at the floor AND
    // the pixel is amplified past a stop; the transferred luminance
    // (neural_y * ratio) is kept either way, so this is no tone curve.
    // Trust 1 - above the floor, ratio <= 2, or Curve 0 - is the previous
    // math exactly.
    const float trust = Curve == 2u
        ? max(ProxyFloorTrust(neural), 1.0 - smoothstep(1.0, 3.0, log2(max(ratio, 1.0))))
        : 1.0;
    if (trust < 1.0) {
      scaled = lerp(original * (neural_y * ratio / max(original_y, 1e-6)), scaled, trust);
    }
    result = lerp(original, scaled, TransferStrength);
  }
  return result;
}

// Proxy-domain decode back to linear display units.  This is a FIXED decode
// (plain sRGB) applied identically to the conditioned proxy (P) and the raw
// neural output (N) - it is NOT the inverse of the encode curve.  It never
// needs to be: the Display path only consumes P and N through their ratio,
// and N ~ P keeps that ratio near 1 even where the decode mismatches the
// encoder.
float3 DecodeProxyLinear(float3 encoded) {
  return SrgbDecode(encoded);
}

float3 SampleProxyLinearBilinear(uint2 tex_size, uint2 pixel) {
  float3 result;
  if (all(tex_size == Size)) {
    result = DecodeProxyLinear(Proxy.Load(int3(pixel, 0)).rgb);
  } else {
  const float2 pos = ((float2(pixel) + 0.5) * float2(tex_size)) / float2(Size) - 0.5;
  const int2 max_coord = int2(tex_size) - int2(1, 1);
  const int2 b0 = clamp(int2(floor(pos)), int2(0, 0), max_coord);
  const int2 b1 = min(b0 + int2(1, 1), max_coord);
  const float2 f = saturate(pos - float2(b0));
  const float3 s00 = DecodeProxyLinear(Proxy.Load(int3(b0, 0)).rgb);
  const float3 s10 = DecodeProxyLinear(Proxy.Load(int3(int2(b1.x, b0.y), 0)).rgb);
  const float3 s01 = DecodeProxyLinear(Proxy.Load(int3(int2(b0.x, b1.y), 0)).rgb);
  const float3 s11 = DecodeProxyLinear(Proxy.Load(int3(b1, 0)).rgb);
    result = s00 * (1.0 - f.x) * (1.0 - f.y) + s10 * f.x * (1.0 - f.y)
      + s01 * (1.0 - f.x) * f.y + s11 * f.x * f.y;
  }
  return result;
}

float3 FinishNeural(float3 proxy, float3 neural) {
    if (StyleMode != 0u)
        neural = lerp(proxy, style_grade(neural), GradeStrength);
    if (Extrapolation != 1.0f)
        neural = saturate(proxy + Extrapolation * (neural - proxy));
    return neural;
}

float3 SampleNeuralLinearBilinear(uint2 tex_size, uint2 pixel) {
  float3 result;
  if (all(tex_size == Size)) {
    result = DecodeProxyLinear(FinishNeural(Proxy.Load(int3(pixel, 0)).rgb, Neural.Load(int3(pixel, 0)).rgb));
  } else {
  const float2 pos = ((float2(pixel) + 0.5) * float2(tex_size)) / float2(Size) - 0.5;
  const int2 max_coord = int2(tex_size) - int2(1, 1);
  const int2 b0 = clamp(int2(floor(pos)), int2(0, 0), max_coord);
  const int2 b1 = min(b0 + int2(1, 1), max_coord);
  const float2 f = saturate(pos - float2(b0));
  const float3 s00 = DecodeProxyLinear(Neural.Load(int3(b0, 0)).rgb);
  const float3 s10 = DecodeProxyLinear(Neural.Load(int3(int2(b1.x, b0.y), 0)).rgb);
  const float3 s01 = DecodeProxyLinear(Neural.Load(int3(int2(b0.x, b1.y), 0)).rgb);
  const float3 s11 = DecodeProxyLinear(Neural.Load(int3(b1, 0)).rgb);
    result = s00 * (1.0 - f.x) * (1.0 - f.y) + s10 * f.x * (1.0 - f.y)
      + s01 * (1.0 - f.x) * f.y + s11 * f.x * f.y;
  }
  return result;
}

// One pixel of the v6 resolve, in linear source units.  Users: v6_resolve,
// and v6_pedestal_reduce built with MEASURE_UNSHAPED (the pedestal measuring
// NR's own lift while the look shapes).
float3 ResolvePixelWithPN(uint2 pixel, float3 original, float3 proxyEnc, float3 neuralEnc) {
  if (any((asuint(original) & 0x7F800000u) == 0x7F800000u)) return original;
  const float3 proxy = DecodeProxyLinear(proxyEnc);
  const float3 neural = DecodeProxyLinear(FinishNeural(proxyEnc, neuralEnc));
  float3 result;
  [branch]
  if (Curve == 1u) {
    // Display codec: apply the neural residual directly in bounded log space.
    // N == P is exact identity.  Luma is bounded to +/-2 stops and chroma to
    // +/-ChromaClampStops so invalid ratios cannot explode the untouched HDR
    // source.  There is deliberately no host-side health/authority multiplier.
    const float3 safe_ratio =
        max(neural, 1.0 / 1024.0) / max(proxy, 1.0 / 1024.0);
    const float3 lg = log2(safe_ratio);
    const float luma = dot(lg, float3(0.212639, 0.715169, 0.072192));
    const float3 chroma = lg - luma;
    // Consistent transfer (TransferMode 1).  The ratio N/P undoes the encode
    // gain g(m_P) the proxy was built with, but a brightness edit moves the
    // pixel along the curve, where the gain is g(m_N): the exact inverse of
    // the encode is x * (N/P) * g(m_P)/g(m_N).  Without the last factor a
    // +1 stop edit is ~half lost at 0.5-1x white and entirely lost above it
    // (harness: exposure+1.00, curve 1).  m_N is a damped inverse: MAP in
    // ln m with weight w = s^2 / (s^2 + lambda), s = d(encoded f)/d(ln m) at
    // the worse end, so w -> 1 where the curve is invertible and w -> 0 on
    // the flat shoulder, where this reduces to the bounded ratio above.
    // lambda is a noise budget: output change per unit of encoded proxy error
    // peaks at 1 / (2 sqrt(lambda)) nepers, so 1.28e-4 bounds the
    // correction's share at 0.25 stops per 8-bit code of model error.
    // Both gains come from the same forward function, so N == P stays an
    // exact identity.
    float correction = 0.0;
    if (TransferMode == 1u) {
      const float m_proxy =
          DisplayCurveInverse(max(proxy.x, max(proxy.y, proxy.z)));
      const float m_target =
          DisplayCurveInverse(max(neural.x, max(neural.y, neural.z)));
      if (m_proxy > 1e-7 && m_target > 1e-7) {
        const float s = min(
            DisplayCurveLogSlope(m_proxy), DisplayCurveLogSlope(m_target));
        const float m_neural =
            m_proxy * pow(m_target / m_proxy, s * s / (s * s + 1.28e-4));
        correction = log2(
            (DisplayCurve(m_proxy) / m_proxy)
            / (DisplayCurve(m_neural) / m_neural));
      }
    }
    float l_edit = (luma + correction) * DetailStrength;
    if (l_edit > 0.0f) {
      l_edit *= LookBrighten;
      if (LookMaxBrightenVal > 0.0f) l_edit = min(l_edit, LookMaxBrightenVal);
    } else if (l_edit < 0.0f) {
      l_edit *= LookDarkenVal;
      if (LookMaxDarkenVal > 0.0f) l_edit = max(l_edit, -LookMaxDarkenVal);
    }
    const float lBound = min(2.5f, 2.0f * max(DetailStrength * max(LookBrighten, LookDarkenVal), 1.0f));
    const float l = clamp(l_edit, -lBound, lBound);
    // Style highlight guard: bound only the NEGATIVE luma edit, and only
    // where the proxy is on the Display shoulder.  The bound eases in from
    // the knee so no visible seam rides the 0.75 edge; at the default 0 the
    // branch never runs, so the math is the previous one bit for bit.
    float l_guarded = l;
    if (HighlightGuardStops > 0.0 && l < 0.0) {
      const float m = max(proxy.x, max(proxy.y, proxy.z));
      const float w = smoothstep(kDisplayKnee, kDisplayKnee * 2.0, m);
      l_guarded = max(l, lerp(-2.0, -HighlightGuardStops, w));
    }
    const float3 c = clamp(chroma * ColorStrength, -ChromaClampStops, ChromaClampStops);
    // The whole bounded gain rides the denominator-floor trust: the luma term
    // used to bypass it, so in the floor-dominated band of a very dark title
    // every pixel carried a +/-2-stop multiplier built from ratio noise, with
    // no reason to be temporally stable. Trust == 1 (well-lit pixels) keeps
    // the exact previous math.
    const float floor_trust = ProxyFloorTrust(proxy);
    const float3 gain = exp2(floor_trust * (l_guarded + c));
    result = original * gain;
  } else {
    // Divisor family: UpgradeToneMap compares in proxy units (the encode
    // divided by Divisor); scale the neural result back to source units
    // immediately so the work surface keeps a single unit system.
    const float divisor = (Divisor > 0.0
        ? Divisor
        : max(Norm[uint2(0,0)].r, 1e-8)) * InputGainVal;
    const float3 upgraded = UpgradeToneMap(max(original, 0.0) / divisor, proxy, neural) * divisor;
    const float original_y = max(Luminance(original), 0.0);
    const float upgraded_y = Luminance(upgraded);
    const float ratio = original_y == 0.0 ? 1.0 : clamp(upgraded_y / original_y, 0.0, 4.0);
    const float3 luminance_only = original * ratio;
    result = lerp(luminance_only, upgraded, ColorStrength);
  }
  // The work surfaces are R16G16B16A16_FLOAT (kWorkingFormat): a channel
  // past 65504 is clipped on the write, per channel, which bends a bright
  // colour toward white or a primary.  Scale the whole pixel down to the
  // ceiling instead, keeping its hue (rc11, DATA-09).  Below the ceiling
  // this is the identity.
  const float peak = max(result.x, max(result.y, result.z));
  if (peak > 65504.0) result *= 65504.0 / peak;
  return result;
}

float3 Clean(float3 c) {
    return (asuint(c)&0x7F800000u)!=0x7F800000u?c:(c>0.0?65504.0:0.0);
}
float3 DecodeSource(float3 c) {
    if(Encoding==2u||Encoding==4u)c=PQToLinear(c);
    if(Encoding==3u)c=SrgbDecodeExtended(c);
    if(Encoding==5u)c=sign(c)*pow(abs(c),2.2);
    if(Encoding==4u)c=Bt2020ToBt709(c);
    return c;
}
float3 EncodeSource(float3 c) {
    if(Encoding==4u)c=Bt709ToBt2020(c);
    if(Encoding==2u||Encoding==4u)c=LinearToPQ(c);
    if(Encoding==3u)c=SrgbEncodeExtended(c);
    if(Encoding==5u)c=sign(c)*pow(abs(c),1.0/2.2);
    return c;
}
uint2 Mirror(uint2 p,uint2 size) {
    uint2 period=max(size*2u,uint2(3,3))-2u;
    uint2 folded=p%period;
    return min(folded<size?folded:period-folded,size-1u);
}
float3 ReadLinear(uint2 p) {
    return Clean(DecodeSource(Clean(Original.Load(int3(SourceBase+Mirror(p,SourceSize),0)).rgb)));
}
float2 ReadMotion(uint2 p) {
    // Same linear/clamp sampling convention as Mochizuki runtime_mv_rescale.
    float2 pos=(float2(p)+0.5)*float2(MotionSize)/float2(Size)-0.5;
    int2 a=clamp(int2(floor(pos)),int2(0,0),int2(MotionSize)-1);
    int2 b=min(a+1,int2(MotionSize)-1);
    float2 f=saturate(pos-float2(a));
    float2 m=lerp(lerp(Motion.Load(int3(MotionBase+a,0)).xy,
                            Motion.Load(int3(MotionBase+int2(b.x,a.y),0)).xy,f.x),
                  lerp(Motion.Load(int3(MotionBase+int2(a.x,b.y),0)).xy,
                       Motion.Load(int3(MotionBase+b,0)).xy,f.x),f.y)*MotionScale;
    return all(isfinite(m))?clamp(m,-65504.0,65504.0):0.0;
}
bool HasProGrading() {
    if (Grade3.z < 0.5f) return false;
    return Grade0.w != 0.0f || Grade1.x != 0.0f || Grade1.y != 0.0f || Grade1.z != 0.0f ||
           Grade1.w != 0.0f || Grade2.x != 0.0f || Grade2.y != 0.0f || Grade2.z != 1.0f ||
           Grade2.w != 0.0f || Grade3.x != 0.0f || Grade3.y != 0.0f;
}
bool IsPreNrGrading() { return Grade3.z > 1.5f && HasProGrading(); }
bool IsPostNrGrading() { return Grade3.z > 0.5f && Grade3.z <= 1.5f && HasProGrading(); }

float GradingNormScale() {
    if (Hdr == 0u) return 1.0f;
    return Divisor > 0.0f ? Divisor : max(Norm[uint2(0,0)].r, 1e-6f);
}

float3 ApplyProGrading(float3 lin, float normScale) {
    if (!HasProGrading()) return lin;
    const float scale = max(normScale, 1e-6f);
    float3 c = max(lin, 0.0f) / scale;
    const float exposureEv = clamp(Grade0.w, -2.0f, 2.0f);
    if (exposureEv != 0.0f) c *= exp2(exposureEv);

    const float temp = clamp(Grade3.x, -1.0f, 1.0f);
    const float tint = clamp(Grade3.y, -1.0f, 1.0f);
    if (temp != 0.0f || tint != 0.0f) {
        float3 wb = float3(
            exp2(temp * 0.25f + tint * 0.10f),
            exp2(-tint * 0.20f),
            exp2(-temp * 0.25f + tint * 0.10f)
        );
        wb /= max(Luminance(wb), 1e-5f);
        c *= wb;
    }

    const float shadows    = clamp(Grade1.x, -1.0f, 1.0f);
    const float midtones   = clamp(Grade1.y, -1.0f, 1.0f);
    const float highlights = clamp(Grade1.z, -1.0f, 1.0f);
    const float blacks     = clamp(Grade1.w, -1.0f, 1.0f);
    const float whites     = clamp(Grade2.x, -1.0f, 1.0f);
    const float contrast   = clamp(Grade2.y, -1.0f, 1.0f);

    float y = max(Luminance(c), 0.0f);
    if (blacks != 0.0f || shadows != 0.0f || midtones != 0.0f || highlights != 0.0f || whites != 0.0f) {
        const float p = y / (y + 0.5f);
        const float invp = 1.0f - p;
        const float wBlack  = invp * invp * invp * invp;
        const float wShadow = invp * invp;
        const float wMid    = 4.0f * p * invp;
        const float wHigh   = p * p;
        const float wWhite  = p * p * p;
        const float evDelta = blacks * 0.90f * wBlack + shadows * 0.75f * wShadow +
                              midtones * 0.55f * wMid + highlights * 0.75f * wHigh + whites * 0.55f * wWhite;
        c *= exp2(clamp(evDelta, -2.5f, 2.5f));
        y = max(Luminance(c), 0.0f);
    }

    if (contrast != 0.0f && y > 1e-6f) {
        const float yc = 0.18f * pow(max(y / 0.18f, 1e-6f), exp2(contrast * 0.75f));
        c *= clamp(yc / y, 0.1f, 10.0f);
    }

    const float sat = clamp(Grade2.z, 0.0f, 2.0f);
    const float vib = clamp(Grade2.w, -1.0f, 1.0f);
    if (sat != 1.0f || vib != 0.0f) {
        const float lum = max(Luminance(c), 0.0f);
        float totalSat = sat;
        if (vib != 0.0f) {
            const float maxc = max(c.r, max(c.g, c.b));
            const float minc = min(c.r, min(c.g, c.b));
            const float satEst = (maxc - minc) / max(maxc, 1e-5f);
            totalSat *= max(0.0f, 1.0f + vib * (1.0f - satEst));
        }
        c = max(lerp(float3(lum, lum, lum), c, totalSat), 0.0f);
    }
    return c * scale;
}

float CasPerceptualLuma(float3 linearRgb, float normScale) {
    const float3 c = max(linearRgb, 0.0f) / max(normScale, 1e-6f);
    const float y = max(Luminance(c), 0.0f);
    return y / (y + 0.5f);
}

float3 ApplyCasLumaSharpen(float3 result, uint2 p, float normScale) {
    const int2 ip = int2(p);
    const int2 mx = int2(Size) - int2(1, 1);
    const float3 cC = DecodeSource(Original.Load(int3(SourceBase + p, 0)).rgb);
    const float3 cN = DecodeSource(Original.Load(int3(SourceBase + uint2(clamp(ip + int2( 0, -1), int2(0, 0), mx)), 0)).rgb);
    const float3 cS = DecodeSource(Original.Load(int3(SourceBase + uint2(clamp(ip + int2( 0,  1), int2(0, 0), mx)), 0)).rgb);
    const float3 cW = DecodeSource(Original.Load(int3(SourceBase + uint2(clamp(ip + int2(-1,  0), int2(0, 0), mx)), 0)).rgb);
    const float3 cE = DecodeSource(Original.Load(int3(SourceBase + uint2(clamp(ip + int2( 1,  0), int2(0, 0), mx)), 0)).rgb);

    const float lC = CasPerceptualLuma(cC, normScale);
    const float lN = CasPerceptualLuma(cN, normScale);
    const float lS = CasPerceptualLuma(cS, normScale);
    const float lW = CasPerceptualLuma(cW, normScale);
    const float lE = CasPerceptualLuma(cE, normScale);

    const float minL = min(lC, min(min(lN, lS), min(lW, lE)));
    const float maxL = max(lC, max(max(lN, lS), max(lW, lE)));
    const float amp = sqrt(saturate(min(minL, 1.0f - maxL) / max(maxL, 1e-4f)));
    const float s = SharpnessVal;
    const float w = -amp * lerp(0.08f, 0.19f, s) * s;
    const float lSharp = (lC + w * (lN + lS + lW + lE)) / max(1.0f + 4.0f * w, 0.25f);
    const float rel = clamp((lSharp - lC) / max(lC, 0.02f), -0.25f, 0.35f);

    const float yNorm = max(Luminance(max(result, 0.0f)) / max(normScale, 1e-6f), 0.0f);
    const float shadowGuard = smoothstep(0.008f, 0.04f, yNorm);
    return max(result * (1.0f + rel * shadowGuard), 0.0f);
}

float3 ApplyPreprocess(float3 linearRgb, float normScale) {
    const float scale = max(normScale, 1e-6f);
    float3 c = max(linearRgb, 0.0f) / scale;
    const float ev = clamp(PreExposureEv, -2.0f, 2.0f);
    if (ev != 0.0f) c *= exp2(ev);
    const float bias = clamp(PreBias, -0.25f, 0.25f);
    if (bias != 0.0f) c = max(c + bias, 0.0f);
    const float con = clamp(PreContrast, 0.5f, 2.0f);
    if (abs(con - 1.0f) > 1e-4f) {
        const float y = max(Luminance(c), 1e-5f);
        const float yc = pow(max(y / 0.18f, 1e-5f), con) * 0.18f;
        c *= clamp(yc / y, 0.1f, 10.0f);
    }
    const float sat = clamp(PreSaturation, 0.0f, 2.0f);
    if (abs(sat - 1.0f) > 1e-4f) {
        const float lum = max(Luminance(c), 0.0f);
        c = max(lerp(float3(lum, lum, lum), c, sat), 0.0f);
    }
    return max(c, 0.0f) * scale;
}

[numthreads(8,8,1)]
void prepare(uint3 p:SV_DispatchThreadID) {
    if(any(p.xy>=Size))return;
    float3 sceneLinear=ReadLinear(p.xy);
    if(IsPreNrGrading()) sceneLinear=ApplyProGrading(sceneLinear, GradingNormScale());
    if(PreEnabled!=0u) sceneLinear=ApplyPreprocess(sceneLinear, GradingNormScale());
    float3 proxy=max(sceneLinear,0.0) / InputGainVal;
    if(Hdr!=0u) {
        float divisor=(Divisor>0.0?Divisor:max(Norm[uint2(0,0)].r,1e-8))*InputGainVal;
        proxy=max(sceneLinear,0.0)/divisor;
        float m=max(proxy.r,max(proxy.g,proxy.b));
        if(Curve==1u) {
            float m2=m+0.014*m/(m+0.001);
            proxy*=m2/max(m,1e-6);m=m2;
        }
        if(m>0.75)proxy*=(0.75+0.25*(1.0-exp(-5.770780*(m-0.75))))/max(m,1e-6);
    }
    ProxyOut[p.xy]=float4(SrgbEncode(proxy),1.0);
    MotionOut[p.xy]=UseMotion!=0u?ReadMotion(p.xy):float2(0,0);
    if(UseDepth!=0u) {
      uint2 d=min(uint2((float2(p.xy)+0.5)*float2(DepthSize)/float2(Size)),DepthSize-1u);
      float z=Depth.Load(int3(DepthBase+d,0));DepthOut[p.xy]=isfinite(z)?z:0.0;
    }
}

// Exposure-invariant soft skin heuristic (adapted from NrResidualShader.h).
float SkinConfidence(float3 c) {
    float3 cc = max(c, 0.0f);
    float total = cc.x + cc.y + cc.z;
    float3 n = cc / max(total, 1e-6f);
    float rg = n.r - n.g, gb = n.g - n.b;
    float weight = smoothstep(0.006f, 0.055f, rg) * (1.0f - smoothstep(0.20f, 0.35f, rg)) *
                   smoothstep(-0.025f, 0.025f, gb) * (1.0f - smoothstep(0.15f, 0.28f, gb));
    return (total > 1e-6f) ? weight : 0.0f;
}

float3 SampleOrigNorm(int2 ip, float normScale) {
    int2 mx = int2(Size) - 1;
    uint2 q = uint2(clamp(ip, int2(0, 0), mx));
    float3 c = DecodeSource(Original.Load(int3(SourceBase + q, 0)).rgb);
    return max(c, 0.0f) / max(normScale, 1e-6f);
}

float3 SampleTexBilinearRgb(Texture2D<float4> tex, float2 pos, int2 maxP) {
    int2 b0 = clamp(int2(floor(pos)), int2(0, 0), maxP);
    int2 b1 = min(b0 + int2(1, 1), maxP);
    float2 f = saturate(pos - float2(b0));
    float3 s00 = tex.Load(int3(b0, 0)).rgb;
    float3 s10 = tex.Load(int3(int2(b1.x, b0.y), 0)).rgb;
    float3 s01 = tex.Load(int3(int2(b0.x, b1.y), 0)).rgb;
    float3 s11 = tex.Load(int3(b1, 0)).rgb;
    return lerp(lerp(s00, s10, f.x), lerp(s01, s11, f.x), f.y);
}

void SampleNeuralSmart(uint2 p, float normScale, out float3 outProxy, out float3 outNeural, out float2 outReusePos, out float outReuseTrust) {
    outProxy = 0.0f;
    outNeural = 0.0f;
    outReusePos = float2(p);
    outReuseTrust = 1.0f;
    int2 maxP = int2(Size) - 1;
    int2 centerP = int2(p);
    if (FrameReuseActive != 0u) {
        float3 curP = Proxy.Load(int3(p, 0)).rgb;
        float2 mv = (UseMotion != 0u) ? Motion.Load(int3(p, 0)).xy : float2(0.0f, 0.0f);
        float mvLen = all(isfinite(mv)) ? length(mv) : 9999.0f;
        bool mvOk = (UseMotion != 0u) && all(isfinite(mv)) && mvLen < 96.0f;
        float2 basePos = mvOk ? clamp(float2(p) + mv, float2(0.0f, 0.0f), float2(maxP)) : float2(p);
        float3 bestP = SampleTexBilinearRgb(Exposure, basePos, maxP);
        float bestErr = length(bestP - curP);
        float2 bestPos = basePos;
        bool usedPoint = false;
        if (mvOk && mvLen > 0.5f) {
            float3 statP = Exposure.Load(int3(p, 0)).rgb;
            float statErr = length(statP - curP);
            if (statErr + 0.015f < bestErr) {
                bestErr = statErr;
                bestP = statP;
                bestPos = float2(p);
                usedPoint = true;
            }
        }
        [branch] if (bestErr > 0.035f) {
            int r1 = (UseMotion != 0u) ? 3 : 4;
            int r2 = (UseMotion != 0u) ? 6 : 8;
            int2 anchor = clamp(int2(floor(bestPos + 0.5f)), int2(0, 0), maxP);
            static const int2 kOff[12] = {
                int2( 1,  0), int2(-1,  0), int2( 0,  1), int2( 0, -1),
                int2( 1,  1), int2(-1,  1), int2( 1, -1), int2(-1, -1),
                int2( 2,  0), int2(-2,  0), int2( 0,  2), int2( 0, -2)
            };
            [unroll] for (int i = 0; i < 12; ++i) {
                int step = (i < 8) ? r1 : r2;
                int2 dir = (i < 8) ? kOff[i] : (kOff[i] / 2);
                int2 q = clamp(anchor + dir * step, int2(0, 0), maxP);
                float3 cp = Exposure.Load(int3(q, 0)).rgb;
                float ce = length(cp - curP);
                if (ce + 0.008f < bestErr) {
                    bestErr = ce;
                    bestP = cp;
                    bestPos = float2(q);
                    usedPoint = true;
                }
            }
        }
        float3 bestN = usedPoint
            ? Neural.Load(int3(clamp(int2(bestPos), int2(0, 0), maxP), 0)).rgb
            : SampleTexBilinearRgb(Neural, bestPos, maxP);
        float3 curLin = max(SrgbDecode(curP), 1.0f / 1024.0f);
        float3 bpLin  = max(SrgbDecode(bestP), 1.0f / 1024.0f);
        float3 bnLin  = max(SrgbDecode(bestN), 1.0f / 1024.0f);
        float curY = Luminance(curLin);
        float bpY  = Luminance(bpLin);
        float lumaErr = abs(bpY - curY) / max(max(curY, bpY), 0.04f);
        float lumaTrust   = (1.0f - smoothstep(0.10f, 0.35f, bestErr)) * (1.0f - smoothstep(0.35f, 0.90f, lumaErr));
        float chromaTrust = (1.0f - smoothstep(0.03f, 0.10f, bestErr)) * (1.0f - smoothstep(0.12f, 0.35f, lumaErr));
        float3 prevLg = log2(bnLin / bpLin);
        float prevLgY = dot(prevLg, float3(0.212639f, 0.715169f, 0.072192f));
        float prevLuma = clamp(prevLgY, -2.0f, 2.0f) * lumaTrust;
        float3 prevChroma = clamp(prevLg - prevLgY, -ChromaClampStops, ChromaClampStops) * chromaTrust;
        outProxy = curP;
        outNeural = SrgbEncode(saturate(curLin * exp2(prevLuma + prevChroma)));
        outReusePos = bestPos;
        outReuseTrust = lumaTrust;
        return;
    }
    outReusePos = float2(p);
    outReuseTrust = 1.0f;
    if (BilateralRecover == 0u) {
        outProxy = Proxy.Load(int3(centerP, 0)).rgb;
        outNeural = Neural.Load(int3(centerP, 0)).rgb;
        return;
    }
    float3 origC = SampleOrigNorm(int2(p), normScale);
    float origY = Luminance(origC);
    float sigma = max(0.035f, 0.12f * max(origY, 0.08f));
    float invSig2 = 1.0f / (sigma * sigma);
    float wSum = 0.0f;
    float3 pSum = 0.0f, nSum = 0.0f;
    [unroll] for (int dy = -1; dy <= 1; ++dy) {
        [unroll] for (int dx = -1; dx <= 1; ++dx) {
            int2 op = clamp(int2(p) + int2(dx, dy), int2(0, 0), maxP);
            int2 np = clamp(centerP + int2(dx, dy), int2(0, 0), maxP);
            float3 oc = SampleOrigNorm(op, normScale);
            float3 d = oc - origC;
            float spatial = (dx == 0 && dy == 0) ? 1.0f : ((dx == 0 || dy == 0) ? 0.65f : 0.40f);
            float w = spatial * exp(-dot(d, d) * invSig2);
            pSum += Proxy.Load(int3(np, 0)).rgb * w;
            nSum += Neural.Load(int3(np, 0)).rgb * w;
            wSum += w;
        }
    }
    float invW = 1.0f / max(wSum, 1e-6f);
    outProxy = pSum * invW;
    outNeural = nSum * invW;
}

float3 ApplyFlagshipShaping(uint2 p, float3 original, float3 resolved, float normScale, float2 reusePos, float reuseTrust) {
    float scale = max(normScale, 1e-6f);
    float3 origN = max(original, 0.0f) / scale;
    float3 resN = max(resolved, 0.0f) / scale;
    float y0 = max(Luminance(origN), 1e-5f);
    float y1 = max(Luminance(resN), 1e-5f);
    float skin = SkinConfidence(origN);

    // 1. Guided Fast Multipass (1/4-res equivalent bilateral separation) + HUD Edge Guard
    float fastP = clamp(FastPasses, 1.0f, 3.0f);
    if (fastP > 1.001f || HudFix != 0u) {
        int2 ip = int2(p);
        float3 oN = SampleOrigNorm(ip + int2(0, -1), scale);
        float3 oS = SampleOrigNorm(ip + int2(0,  1), scale);
        float3 oW = SampleOrigNorm(ip + int2(-1, 0), scale);
        float3 oE = SampleOrigNorm(ip + int2( 1, 0), scale);
        float yN = Luminance(oN), yS = Luminance(oS), yW = Luminance(oW), yE = Luminance(oE);
        float origEdge = max(max(abs(yN - y0), abs(yS - y0)), max(abs(yW - y0), abs(yE - y0)));

        if (fastP > 1.001f) {
            int2 maxP = int2(Size) - 1;
            int2 rp = (FrameReuseActive != 0u) ? clamp(int2(floor(reusePos + 0.5f)), int2(0, 0), maxP) : ip;
            int2 qN = clamp(rp + int2(0, -2), int2(0, 0), maxP);
            int2 qS = clamp(rp + int2(0,  2), int2(0, 0), maxP);
            int2 qW = clamp(rp + int2(-2, 0), int2(0, 0), maxP);
            int2 qE = clamp(rp + int2( 2, 0), int2(0, 0), maxP);
            float nN = Luminance(SrgbDecode(Neural.Load(int3(qN, 0)).rgb));
            float nS = Luminance(SrgbDecode(Neural.Load(int3(qS, 0)).rgb));
            float nW = Luminance(SrgbDecode(Neural.Load(int3(qW, 0)).rgb));
            float nE = Luminance(SrgbDecode(Neural.Load(int3(qE, 0)).rgb));
            float nC = Luminance(SrgbDecode(Neural.Load(int3(rp, 0)).rgb));
            float pN, pS, pW, pE, pC;
            if (FrameReuseActive != 0u) {
                pN = Luminance(SrgbDecode(Exposure.Load(int3(qN, 0)).rgb));
                pS = Luminance(SrgbDecode(Exposure.Load(int3(qS, 0)).rgb));
                pW = Luminance(SrgbDecode(Exposure.Load(int3(qW, 0)).rgb));
                pE = Luminance(SrgbDecode(Exposure.Load(int3(qE, 0)).rgb));
                pC = Luminance(SrgbDecode(Exposure.Load(int3(rp, 0)).rgb));
            } else {
                pN = Luminance(SrgbDecode(Proxy.Load(int3(qN, 0)).rgb));
                pS = Luminance(SrgbDecode(Proxy.Load(int3(qS, 0)).rgb));
                pW = Luminance(SrgbDecode(Proxy.Load(int3(qW, 0)).rgb));
                pE = Luminance(SrgbDecode(Proxy.Load(int3(qE, 0)).rgb));
                pC = Luminance(SrgbDecode(Proxy.Load(int3(rp, 0)).rgb));
            }

            float dC = log2(max(nC, 0.015f) / max(pC, 0.015f));
            float dN = log2(max(nN, 0.015f) / max(pN, 0.015f));
            float dS = log2(max(nS, 0.015f) / max(pS, 0.015f));
            float dW = log2(max(nW, 0.015f) / max(pW, 0.015f));
            float dE = log2(max(nE, 0.015f) / max(pE, 0.015f));
            float sig = max(0.04f, 0.15f * y0);
            float wN = exp(-abs(yN - y0) / sig);
            float wS = exp(-abs(yS - y0) / sig);
            float wW = exp(-abs(yW - y0) / sig);
            float wE = exp(-abs(yE - y0) / sig);
            if (FrameReuseActive != 0u) {
                float pSig = max(0.04f, 0.15f * pC);
                wN *= exp(-abs(pN - pC) / pSig);
                wS *= exp(-abs(pS - pC) / pSig);
                wW *= exp(-abs(pW - pC) / pSig);
                wE *= exp(-abs(pE - pC) / pSig);
            }
            float dLow = (dC + wN * dN + wS * dS + wW * dW + wE * dE) / (1.0f + wN + wS + wW + wE);
            float dHigh = dC - dLow;

            float fineMul = clamp(FastPassesFine, 0.0f, 2.0f);
            float haloLim = lerp(0.55f, 0.08f, saturate(FastPassesHaloLimit)) + origEdge * 0.65f;
            float dHighBoosted = clamp(dHigh * (1.0f + (fastP - 1.0f) * 0.45f * fineMul), -haloLim, haloLim);
            if (HudFix != 0u) {
                float hudGate = 1.0f - smoothstep(0.18f, 0.55f, origEdge);
                dHighBoosted *= lerp(0.25f, 1.0f, hudGate);
            }
            float dLowBoost = dLow * ((fastP - 1.0f) * 0.42f);
            if (dLow < 0.0f) {
                dLowBoost *= lerp(0.25f, 0.10f, skin);
            }
            float dExtra = clamp(dLowBoost + (dHighBoosted - dHigh), -0.65f, 0.95f) * reuseTrust;
            resN *= exp2(dExtra);
            y1 = max(Luminance(resN), 1e-5f);
        } else if (HudFix != 0u) {
            float hudGate = smoothstep(0.25f, 0.65f, origEdge);
            resN = lerp(resN, origN, hudGate * 0.55f);
        }
    }

    // 1b. Skin Anti-Blackening Guard (protect skin tones only, without lifting non-skin dark shadows to gray)
    // 1. Skin Anti-Darken Floor + Negative Skin Structure Porcelain Lift
    float negSkin = saturate(-SkinStructure / 1.5f);
    float antiDark = saturate(max(negSkin, SkinLift));
    if (skin > 0.05f && y0 > 0.03f && y1 < y0) {
        float minRatio = lerp(0.68f, 0.96f, antiDark);
        minRatio = lerp(0.0f, minRatio, skin);
        float ratio = y1 / y0;
        if (ratio < minRatio) {
            float targetY = y0 * minRatio;
            float3 lifted = resN * (targetY / max(y1, 1e-5f));
            float excess = saturate((minRatio - ratio) / max(minRatio, 1e-4f));
            resN = lerp(lifted, origN * minRatio, excess * (skin * 0.65f));
            y1 = max(Luminance(resN), 1e-5f);
        }
    }
    if (antiDark > 0.001f && skin > 0.05f) {
        float midW = smoothstep(0.025f, 0.16f, y1) * (1.0f - smoothstep(0.55f, 1.05f, y1));
        resN *= 1.0f + antiDark * skin * 0.20f * midW;
        y1 = max(Luminance(resN), 1e-5f);
    }

    // 2. HDR Highlight Protect (soft roll-off above diffuse shoulder)
    float hp = saturate(HdrProtect);
    if (hp > 0.001f && y0 > 0.70f) {
        float wHigh = smoothstep(0.70f, 1.60f, y0);
        float maxGain = 1.0f + (1.0f - hp) * 1.25f;
        float ratio = y1 / y0;
        if (ratio > maxGain) {
            float targetY = y0 * lerp(ratio, maxGain, wHigh * hp);
            resN *= targetY / y1;
        }
    }

    // 3. OkLab Hue-Drift Guard + Skin Protection (stops cyan/blue shift on pastel hair & skin)
    float cl = saturate(ColourLimit);
    if (cl > 0.001f) {
        float lockStrength = lerp(cl, min(1.0f, cl * 1.30f), skin);
        float3 origLab = ToOkLab(origN);
        float3 resLab = ToOkLab(resN);
        float origC = length(origLab.yz);
        float resC = length(resLab.yz);
        if (origC > 1e-4f && resC > 1e-4f) {
            float2 origDir = origLab.yz / origC;
            float2 resDir = resLab.yz / resC;
            float cosAngle = dot(origDir, resDir);
            float drift = saturate((0.96f - cosAngle) * 1.4f);
            float2 mixedDir = lerp(resDir, origDir, saturate(lockStrength * (0.45f + 0.55f * drift)));
            float mixedLen = length(mixedDir);
            float2 fixedDir = (mixedLen > 1e-4f) ? (mixedDir / mixedLen) : origDir;
            float clampedC = min(resC, origC * lerp(1.55f, 1.15f, lockStrength) + 0.015f);
            resLab.yz = fixedDir * lerp(resC, clampedC, lockStrength);
            resN = ClampAp1(FromOkLab(resLab));
        }
    }

    // 4. OpenNR Skin vs Environment Separate Detail & Colour Control
    float zDetail = lerp(clamp(EnvDetail, 0.0f, 2.0f), clamp(SkinDetail, 0.0f, 2.0f), skin);
    float zColour = lerp(clamp(EnvColour, 0.0f, 2.0f), clamp(SkinColour, 0.0f, 2.0f), skin);
    if (abs(zDetail - 1.0f) > 1e-3f || abs(zColour - 1.0f) > 1e-3f) {
        float3 oLab = ToOkLab(origN);
        float3 rLab = ToOkLab(resN);
        float3 outLab;
        outLab.x = max(0.0f, oLab.x + (rLab.x - oLab.x) * zDetail);
        outLab.yz = oLab.yz + (rLab.yz - oLab.yz) * zColour;
        resN = ClampAp1(FromOkLab(outLab));
    }
    if (!all(isfinite(resN))) resN = origN;
    return resN * scale;
}

float3 FigurineToneFilmic(float3 x) {
    x = max(x * 0.85f, 0.0f);
    float3 num = x * (2.51f * x + 0.03f);
    float3 den = x * (2.43f * x + 0.59f) + 0.14f;
    return saturate(num / max(den, 1e-5f));
}
float3 FigurineToneAces(float3 x) {
    static const float3x3 m1 = float3x3(
        0.59719f, 0.35458f, 0.04823f,
        0.07600f, 0.90834f, 0.01566f,
        0.02840f, 0.13383f, 0.83777f);
    static const float3x3 m2 = float3x3(
        1.60475f, -0.53108f, -0.07367f,
        -0.10208f, 1.10813f, -0.00605f,
        -0.00327f, -0.07276f, 1.07602f);
    float3 v = mul(m1, max(x, 0.0f));
    float3 a = v * (v + 0.0245786f) - 0.000090537f;
    float3 b = v * (0.983729f * v + 0.4329510f) + 0.238081f;
    return max(mul(m2, a / max(b, 1e-5f)), 0.0f);
}
float3 FigurineAgxSigmoid(float3 x) {
    float3 x2 = x * x;
    float3 x4 = x2 * x2;
    return 15.5f * x4 * x2 - 40.14f * x4 * x + 31.96f * x4 - 6.868f * x2 * x + 0.4298f * x2 + 0.1191f * x - 0.00232f;
}
float3 FigurineToneAgx(float3 x) {
    static const float3x3 agxIn = float3x3(
        0.84247906f, 0.07843360f, 0.07922375f,
        0.04232824f, 0.87846864f, 0.07916613f,
        0.04237565f, 0.07843360f, 0.87914297f);
    static const float3x3 agxOut = float3x3(
        1.19687900f, -0.09802088f, -0.09902974f,
        -0.05289685f, 1.15190313f, -0.09896118f,
        -0.05297163f, -0.09804345f, 1.15107368f);
    float3 v = mul(agxIn, max(x, 1e-6f));
    v = clamp(log2(v), -12.47393f, 4.026069f);
    v = (v - (-12.47393f)) / (4.026069f - (-12.47393f));
    v = FigurineAgxSigmoid(v);
    v = mul(agxOut, v);
    v = pow(max(v, 0.0f), 2.2f);
    return v * 1.18f;
}
float3 ApplyFigurineStudioLook(uint2 p, float3 col, float3 orig, float normScale) {
    if (FigurineEnabled == 0u) return col;
    float scale = max(normScale, 1e-4f);
    float3 c = max(col, 0.0f) / scale;
    float3 origN = max(orig, 0.0f) / scale;
    float skin = SkinConfidence(origN);

    static const int2 kAoOffs[8] = {
        int2(-2, -1), int2(2, 1), int2(-1, 2), int2(1, -2),
        int2(-5, 2), int2(5, -2), int2(-2, -5), int2(2, 5)
    };
    float aoStr = saturate(FigurineAo);
    if (aoStr > 0.001f) {
        float occ = 0.0f;
        if (UseDepth != 0u) {
            float d0 = Depth.Load(int3(p, 0));
            if (isfinite(d0)) {
                float d0Lin = (DepthInverted != 0u) ? (1.0f / max(d0, 1e-4f)) : d0;
                [unroll] for (uint i = 0u; i < 8u; ++i) {
                    int2 q = clamp(int2(p) + kAoOffs[i], int2(0, 0), int2(Size) - 1);
                    float dq = Depth.Load(int3(q, 0));
                    if (isfinite(dq)) {
                        float dqLin = (DepthInverted != 0u) ? (1.0f / max(dq, 1e-4f)) : dq;
                        float relDiff = (d0Lin - dqLin) / max(abs(d0Lin), 0.05f);
                        float rangeW = 1.0f - smoothstep(0.06f, 0.35f, abs(relDiff));
                        occ += saturate(relDiff * 6.5f) * rangeW;
                    }
                }
                occ *= (1.0f / 8.0f);
            }
        } else {
            float y0 = Luminance(origN);
            [unroll] for (uint i = 0u; i < 8u; ++i) {
                int2 q = clamp(int2(p) + kAoOffs[i], int2(0, 0), int2(Size) - 1);
                float3 oq = DecodeSource(Original.Load(int3(SourceBase + q, 0)).rgb) / scale;
                float yq = Luminance(max(oq, 0.0f));
                occ += saturate((yq - y0) * 3.5f) * (1.0f - smoothstep(0.15f, 0.6f, abs(yq - y0)));
            }
            occ *= (0.55f / 8.0f);
        }
        float hiAtten = 1.0f - smoothstep(0.65f, 1.35f, Luminance(c));
        float skinAtten = lerp(1.0f, 0.30f, skin);
        c *= 1.0f - saturate(occ) * aoStr * 0.42f * hiAtten * skinAtten;
    }

    float clarityStr = clamp(FigurineClarity, 0.0f, 1.5f);
    if (clarityStr > 0.001f) {
        static const int2 kClOffs[8] = {
            int2(-2, 0), int2(2, 0), int2(0, -2), int2(0, 2),
            int2(-5, -5), int2(5, -5), int2(-5, 5), int2(5, 5)
        };
        float yAvg = 0.0f;
        [unroll] for (uint i = 0u; i < 8u; ++i) {
            int2 q = clamp(int2(p) + kClOffs[i], int2(0, 0), int2(Size) - 1);
            float3 oq = DecodeSource(Original.Load(int3(SourceBase + q, 0)).rgb) / scale;
            yAvg += Luminance(max(oq, 0.0f));
        }
        yAvg *= 0.125f;
        float yOrig = Luminance(origN);
        float diff = clamp(yOrig - yAvg, -0.25f, 0.25f);
        float midMask = smoothstep(0.02f, 0.15f, yOrig) * (1.0f - smoothstep(0.80f, 1.40f, yOrig));
        float skinClarity = lerp(1.0f, 0.35f, skin);
        float mulGain = clamp(1.0f + diff * clarityStr * 1.45f * midMask * skinClarity, 0.72f, 1.38f);
        c *= mulGain;
    }

    float bloomStr = saturate(FigurineBloom);
    if (bloomStr > 0.001f) {
        static const int2 kBlOffs[8] = {
            int2(-4, 0), int2(4, 0), int2(0, -4), int2(0, 4),
            int2(-9, -9), int2(9, -9), int2(-9, 9), int2(9, 9)
        };
        float3 bloomSum = 0.0f;
        [unroll] for (uint i = 0u; i < 8u; ++i) {
            int2 q = clamp(int2(p) + kBlOffs[i], int2(0, 0), int2(Size) - 1);
            float3 oq = DecodeSource(Original.Load(int3(SourceBase + q, 0)).rgb) / scale;
            float3 hi = max(oq - 0.72f, 0.0f);
            bloomSum += hi / (1.0f + hi);
        }
        c += (bloomSum * 0.125f) * (bloomStr * 0.30f);
    }

    float curveStr = saturate(FigurineCurveStrength);
    if (FigurineToneCurve != 0u && curveStr > 0.001f) {
        float3 curved = c;
        if (FigurineToneCurve == 1u) curved = FigurineToneFilmic(c);
        else if (FigurineToneCurve == 2u) curved = FigurineToneAces(c);
        else curved = FigurineToneAgx(c);
        c = lerp(c, curved, curveStr);
    }

    if (!all(isfinite(c))) return col;
    return max(c, 0.0f) * scale;
}

// Both output variants share codec math; only the storage arity differs.
float4 Compose(uint2 p) {
    float4 src=Original.Load(int3(SourceBase+p,0));
    const float normScale = GradingNormScale();
    float3 proxy, neural;
    float2 reusePos; float reuseTrust;
    SampleNeuralSmart(p, normScale, proxy, neural, reusePos, reuseTrust);
    const bool hasGrade = HasProGrading();
    // Exact identity before decode/encode when neither NR nor Pro Grading edits the pixel.
    if(!all(isfinite(src.rgb)))return src;
    const bool skipNr = (Strength==0.0 || (FrameReuseActive==0u && all(proxy==neural)));
    if(skipNr && !hasGrade && SharpnessVal<=0.0f && ShowSkinMask==0u && FigurineEnabled==0u)return src;
    float3 original=DecodeSource(src.rgb);
    if(IsPreNrGrading()) original=ApplyProGrading(original, normScale);
    float3 result=original;
    if(!skipNr) {
        float3 resolved;
        if(Hdr!=0u) {
            resolved=ResolvePixelWithPN(p,original,proxy,neural);
        } else {
            float3 sdrRes=SrgbDecode(FinishNeural(proxy, neural));
            float3 sdrP=SrgbDecode(proxy);
            float3 sdrDelta=(sdrRes-sdrP)*InputGainVal;
            if(DetailStrength!=1.0f || ColorStrength!=1.0f || LookBrighten!=1.0f || LookDarkenVal!=1.0f || LookMaxBrightenVal>0.0f || LookMaxDarkenVal>0.0f) {
                float rawDy=Luminance(sdrDelta);
                float dy=rawDy*DetailStrength;
                if(dy>0.0f) { dy*=LookBrighten; if(LookMaxBrightenVal>0.0f) dy=min(dy, LookMaxBrightenVal); }
                else if(dy<0.0f) { dy*=LookDarkenVal; if(LookMaxDarkenVal>0.0f) dy=max(dy, -LookMaxDarkenVal); }
                float3 dc=sdrDelta-rawDy;
                resolved=max(original+dy+dc*ColorStrength, 0.0f);
            } else {
                resolved=max(original+sdrDelta, 0.0f);
            }
        }
        resolved = ApplyFlagshipShaping(p, original, resolved, normScale, reusePos, reuseTrust);
        float peak=max(SrgbDecode(proxy).r,max(SrgbDecode(proxy).g,SrgbDecode(proxy).b));
        float shadow=lerp(ShadowFloor,1.0,saturate(peak/max(ShadowRange,1e-4)));
        result=lerp(original,resolved,saturate(Strength)*shadow);
    }
    if(IsPostNrGrading()) result=ApplyProGrading(result, normScale);
    [branch] if(FigurineEnabled!=0u) result=ApplyFigurineStudioLook(p, result, original, normScale);
    [branch] if(SharpnessVal>0.0f) result=ApplyCasLumaSharpen(result, p, normScale);
    if(ShowSkinMask != 0u) {
        float visSkin = SkinConfidence(max(original, 0.0f) / max(normScale, 1e-6f));
        result = lerp(result, float3(1.0f, 0.15f, 0.65f) * normScale, visSkin * 0.55f);
    }
    float maximum=max(result.r,max(result.g,result.b));
    if(maximum>65504.0)result*=65504.0/maximum;
    return float4(EncodeSource(result),src.a);
}
[numthreads(8,8,1)]
void composite(uint3 p:SV_DispatchThreadID) {
    if(any(p.xy>=Size))return;
    Destination[SourceBase+p.xy]=Compose(p.xy).rgb;
}
[numthreads(8,8,1)]
void composite_f16(uint3 p:SV_DispatchThreadID) {
    if(any(p.xy>=Size))return;
    Destination4[SourceBase+p.xy]=Compose(p.xy);
}

static const float kEngageStops = 0.15;
static const float kSettleStops = 0.02;
static const float kReadableFloor = 1.0 / 1024.0;
static const uint kReadableSamples = 36u;  // 1/64 of the 64x36 lattice


groupshared uint Histogram[256];
groupshared uint ValidCount;
groupshared uint ShoulderCount;
groupshared float ExposureLogSum[64];
groupshared uint ExposureValidSum[64];
groupshared float SharedGeoMean;
groupshared float ClippedLumaSum[64];

uint AutoScaleBin(float value) {
  const float stops = clamp(log2(max(value, 5.96046448e-8)), -24.0, 24.0);
  return min((uint)floor((stops + 24.0) * (256.0 / 48.0)), 255u);
}

[numthreads(64, 1, 1)]
void normalize(uint local : SV_GroupIndex) {
  float exposureLog=0.0;uint exposureValid=0u;
  // A retained recipe owns Norm. A replay recomputes from its frozen prior
  // stream state and live inputs; it never advances the shared governor.

  [unroll]
  for (uint bin = local; bin < 256u; bin += 64u) Histogram[bin] = 0u;
  if (local == 0u) { ValidCount = 0u; ShoulderCount = 0u; }
  GroupMemoryBarrierWithGroupSync();

  const uint2 source_size = max(SourceSize, uint2(1, 1));
  [loop]
  for (uint index = local; index < 64u * 36u; index += 64u) {
    const uint2 cell = uint2(index & 63u, index >> 6u);
    const uint2 pixel = min(
        uint2(
            ((cell.x * 2u + 1u) * source_size.x) / 128u,
            ((cell.y * 2u + 1u) * source_size.y) / 72u),
        source_size - 1u);
    const float3 rgb = DecodeSource(Original.Load(int3(SourceBase+Mirror(pixel,SourceSize),0)).rgb);
    float luma=dot(rgb,float3(0.2126,0.7152,0.0722));
    if(isfinite(luma)&&luma>0.0){exposureLog+=clamp(log2(luma),-24.0,24.0);++exposureValid;}
    const float value = max(rgb.x, max(rgb.y, rgb.z));
    const uint bits = asuint(value);
    const bool finite = (bits & 0x7F800000u) != 0x7F800000u;
    if (finite && value > 0.0) {
      InterlockedAdd(Histogram[AutoScaleBin(value)], 1u);
      InterlockedAdd(ValidCount, 1u);
      if (value > 0.75) InterlockedAdd(ShoulderCount, 1u);
    }
  }
  ExposureLogSum[local]=exposureLog;ExposureValidSum[local]=exposureValid;
  GroupMemoryBarrierWithGroupSync();

  if (local == 0u) {
    float gSum = 0.0f; uint gCnt = 0u;
    [unroll] for (uint k = 0u; k < 64u; ++k) { gSum += ExposureLogSum[k]; gCnt += ExposureValidSum[k]; }
    SharedGeoMean = (gCnt > 0u) ? exp2(gSum / float(gCnt)) : 0.2073f;
  }
  GroupMemoryBarrierWithGroupSync();

  if (AutoExposure != 0u) {
    float cSum = 0.0f;
    const float clipMax = 16.0f * SharedGeoMean;
    [loop]
    for (uint index = local; index < 64u * 36u; index += 64u) {
      const uint2 cell = uint2(index & 63u, index >> 6u);
      const uint2 pixel = min(
          uint2(
              ((cell.x * 2u + 1u) * source_size.x) / 128u,
              ((cell.y * 2u + 1u) * source_size.y) / 72u),
          source_size - 1u);
      const float3 rgb = DecodeSource(Original.Load(int3(SourceBase+Mirror(pixel,SourceSize),0)).rgb);
      float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
      if (isfinite(luma) && luma > 0.0f) cSum += min(luma, clipMax);
    }
    ClippedLumaSum[local] = cSum;
  } else {
    ClippedLumaSum[local] = 0.0f;
  }
  GroupMemoryBarrierWithGroupSync();

  if (local == 0u) {
    // >=1/32 of valid samples above the encode shoulder proves the current
    // scale is destructive (the flat-white class). The median->0.30 map then
    // clamps at 1.0, so the guardrail can reduce but never brighten; a frame
    // without proven over-range keeps divisor 1 (no rescale at all).  Mode 2
    // replaces the step gate with the continuous weight described above; the
    // guardrail stays one-sided (the stops term is never negative).
    const float gate_fraction =
        ValidCount != 0u ? float(ShoulderCount) / float(ValidCount) : 0.0;
    const float gate_weight = GovernorMode >= 2u
        ? smoothstep(-6.0, -4.0, log2(max(gate_fraction, 1e-6)))
        : (ValidCount != 0u && ShoulderCount * 32u >= ValidCount ? 1.0 : 0.0);
    float candidate = 1.0;
    if (gate_weight > 0.0) {
      const uint middle = (ValidCount - 1u) >> 1u;
      uint cumulative = 0u;
      uint median_bin = 0u;
      uint below = 0u;
      [loop]
      for (uint bin = 0u; bin < 256u; ++bin) {
        const uint next = cumulative + Histogram[bin];
        if (next > middle) {
          median_bin = bin;
          below = cumulative;
          break;
        }
        cumulative = next;
      }
      // Mode 2 places the median at its rank within the bin instead of the
      // bin centre, so the estimate moves continuously with the samples
      // rather than in 0.19-stop bin steps.
      const float within = GovernorMode >= 2u
          ? (float(middle - below) + 0.5) / float(max(Histogram[median_bin], 1u))
          : 0.5;
      const float median_stops =
          -24.0 + (float(median_bin) + within) * (48.0 / 256.0);
      // Modes 0/1 keep the shipped expression bit for bit.
      candidate = GovernorMode >= 2u
          ? exp2(gate_weight * max(median_stops - log2(0.30), 0.0))
          : max(exp2(median_stops) / 0.30, 1.0);
    }
    if (AutoExposure != 0u) {
      float clipSum = 0.0f; uint vCnt = 0u;
      [unroll] for (uint k = 0u; k < 64u; ++k) { clipSum += ClippedLumaSum[k]; vCnt += ExposureValidSum[k]; }
      if (vCnt > 0u) {
        float meanLuma = max(clipSum / float(vCnt), 1e-4f);
        // MochizukiAutoExposure key: 0.2073 puts encoded mean right at 0.45
        float meterDivisor = clamp(meanLuma / 0.2073f, 1.0f / 64.0f, 64.0f);
        candidate = max(candidate, meterDivisor);
      }
    }

    // Commit.  A previous value of 0 is an uninitialized texel (D3D12
    // zero-initializes a committed resource created with HEAP_FLAG_NONE),
    // which snaps like any other discontinuity rather than slewing up out
    // of nothing over hundreds of frames.
    const bool replay=asuint(Norm[uint2(0,0)].a)==Token;
    const float4 carried=replay?Norm[uint2(1,0)]:Commit[uint2(0,0)];
    if(!replay)Norm[uint2(1,0)]=carried;
    const float previous = carried.r;
    const bool cut_aware = GovernorMode >= 3u;
    // .g: 1 = hold bit, 2 = pending re-prime (modes 0-2 only ever store 0/1,
    // which decode exactly as the `carried.g > 0.5` of rc10).
    const uint flags = uint(clamp(carried.g, 0.0, 3.0) + 0.5);
    const bool was_tracking = (flags & 1u) != 0u;
    // Mode 3's limits come from the real dt and are 0 for two evaluates of
    // one frame, so a zero limit there means "no step", not Off.
    const bool requested = SnapNow != 0.0 || (cut_aware && (flags & 2u) != 0u);
    const bool snap = requested || (!cut_aware && SlewStops <= 0.0)
        || !(previous > 0.0);
    bool readable = true;
    if (cut_aware) {
      const uint floor_bin = AutoScaleBin(previous * kReadableFloor);
      uint lit = 0u;
      [loop]
      for (uint bin = floor_bin + 1u; bin < 256u; ++bin) lit += Histogram[bin];
      readable = lit >= kReadableSamples;
    }
    float committed = candidate;
    float tracking = 0.0;
    float pending = 0.0;
    if (!readable) {
      // Hold, keeping the hysteresis state; an uninitialized texel takes the
      // candidate and leaves the snap pending like a requested one.
      if (previous > 0.0) {
        committed = previous;
        tracking = was_tracking ? 1.0 : 0.0;
      }
      pending = requested || !(previous > 0.0) ? 1.0 : 0.0;
    } else if (!snap) {
      const float error = log2(candidate / previous);
      if (GovernorMode >= 2u) {
        tracking =
            abs(error) > (was_tracking ? kSettleStops : kEngageStops) ? 1.0 : 0.0;
        committed = tracking > 0.0
            ? previous * exp2(clamp(error, -ReleaseStops, SlewStops))
            : previous;
      } else {
        committed = previous * exp2(clamp(error, -SlewStops, SlewStops));
      }
    }
    // Feed v2 is evaluated after the independent v1 governor, as in
    // v6_exposure_scale. Its accepted signal bypasses the content clock.
    const float meterCommitted=committed;
    float heldExposure=carried.b;float rangeTripped=carried.a;
    if(Feed==1u) {
      float e=Exposure.Load(int3(0,0,0)).r;
      float reading=PreExposure/(e*ExposureScale);
      bool validReading=isfinite(reading)&&reading>=5.96046448e-8&&reading<=16777216.0;
      bool canHold=SnapNow==0.0&&isfinite(heldExposure)&&heldExposure>=5.96046448e-8&&heldExposure<=16777216.0;
      heldExposure=validReading?reading:canHold?heldExposure:1.0;
      float sum=0.0;uint count=0u;
      for(uint lane=0;lane<64u;++lane){sum+=ExposureLogSum[lane];count+=ExposureValidSum[lane];}
      bool wasTripped=SnapNow==0.0&&carried.a>0.5;
      rangeTripped=wasTripped?1.0:0.0;
      if(validReading&&count*16u>=64u*36u) {
        float exposed=sum/count-log2(reading);
        float margin=wasTripped?0.5:0.0;
        rangeTripped=exposed>=-7.1876+margin&&exposed<=-0.4150-margin?0.0:1.0;
      }
      if(!validReading&&!canHold)rangeTripped=1.0;
      committed=rangeTripped>0.0?meterCommitted:heldExposure;
    }
    // .b/.a belong to v6_exposure_scale (its held divisor and range-guard
    // state); on a guarded texture feed it runs right after this dispatch.
    if(Token>asuint(Commit[uint2(1,0)].r)) {
      Commit[uint2(0,0)]=float4(meterCommitted,tracking+2.0*pending,heldExposure,rangeTripped);
      Commit[uint2(1,0)]=float4(asfloat(Token),0,0,0);
    }
    // .r is the only channel the encode and resolve read (t3).  .g/.b/.a
    // carry the candidate, the tracking error in stops, and the shoulder-gate
    // fraction (engaged at >= 1/32) for diagnostic captures and the
    // NRNormTrace readback - the governor keeps no CPU-visible state, so
    // those are the only places this can be observed per frame.  A held
    // frame (mode 3) reports its gate fraction negated, -1 when it had no
    // valid sample at all, so the trace can tell a hold from a quiet commit.
    Norm[uint2(0, 0)] = float4(
        committed, candidate, abs(log2(candidate / max(committed, 1e-8))),
        asfloat(Token));
  }
}


