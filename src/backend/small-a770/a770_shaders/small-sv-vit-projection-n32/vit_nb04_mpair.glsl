layout(local_size_x = 256) in;
#include "vit_common.glsl"

#define A770_A coopmat<float16_t, gl_ScopeSubgroup, 8, 16, gl_MatrixUseA>
#define A770_B coopmat<float16_t, gl_ScopeSubgroup, 16, 8, gl_MatrixUseB>
#define A770_C coopmat<float, gl_ScopeSubgroup, 8, 8, gl_MatrixUseAccumulator>

shared float shF[8][128]; // 4096 B

void main() {
    uint sg = gl_SubgroupID;
    uint lane = gl_SubgroupInvocationID;
    uint m = gl_WorkGroupID.x * 64u + sg * 8u;
    uint n0 = gl_WorkGroupID.y * 32u;
#if VIT_STAGE == 0
    const uint K = 1024u; uint wb = pc.p1.x;
#elif VIT_STAGE == 1
    const uint K = 4096u; uint wb = pc.p1.y;
#else
    const uint K = 1024u; uint wb = pc.p1.w;
#endif
    A770_C acc0_0 = A770_C(0.0), acc0_1 = A770_C(0.0);
    A770_C acc1_0 = A770_C(0.0), acc1_1 = A770_C(0.0);

    if (m < pc.p0.x) {
        for (uint k0 = 0u; k0 < K; k0 += 16u) {
            uint wb0 = vit_wbase(wb, n0,       k0, K);
            uint wb1 = vit_wbase(wb, n0 + 16u, k0, K);
            A770_B b00, b01, b10, b11;
            coopMatLoad(b00, w, wb0 + 0u,   16u, CM);
            coopMatLoad(b01, w, wb0 + 128u, 16u, CM);
            coopMatLoad(b10, w, wb1 + 0u,   16u, CM);
            coopMatLoad(b11, w, wb1 + 128u, 16u, CM);
            A770_A af;
#if VIT_STAGE == 0
            coopMatLoad(af, x, pc.p5.x + m * K + k0, K, RM);
#elif VIT_STAGE == 1
            coopMatLoad(af, aHidden, pc.p5.z + m * K + k0, K, RM);
#else
            coopMatLoad(af, context, pc.p6.y + m * K + k0, K, RM);
#endif
            acc0_0 = coopMatMulAdd(af, b00, acc0_0); acc0_1 = coopMatMulAdd(af, b01, acc0_1);
            acc1_0 = coopMatMulAdd(af, b10, acc1_0); acc1_1 = coopMatMulAdd(af, b11, acc1_1);
        }

        for (uint side = 0u; side < 2u; ++side) {
            if (side == 0u) {
                coopMatStore(acc0_0, shF[sg], 0u, 16u, RM);
                coopMatStore(acc0_1, shF[sg], 8u, 16u, RM);
            } else {
                coopMatStore(acc1_0, shF[sg], 0u, 16u, RM);
                coopMatStore(acc1_1, shF[sg], 8u, 16u, RM);
            }
            subgroupMemoryBarrierShared(); subgroupBarrier();
            for (uint e = lane; e < 128u; e += 32u) {
                uint t = m + e / 16u, col = n0 + side * 16u + (e % 16u);
                if (t < pc.p0.x) {
#if VIT_STAGE == 0
                    float16_t v = float16_t(shF[sg][e]);
                    if (pc.p0.w != 0u) dbg[pc.p6.z + pc.p3.x + t * 4096u + col] = v;
                    aHidden[pc.p5.z + t * 4096u + col] = vit_cubic(v);
#elif VIT_STAGE == 1
                    y[pc.p5.w + t * 1024u + col] = float16_t(fma(float(w[pc.p2.x + col]),
                                                                   float(x[pc.p5.x + t * 1024u + col]),
                                                                   shF[sg][e]));
#else
                    o[pc.p5.y + t * 1024u + col] = float16_t(fma(float(w[pc.p2.y + col]),
                                                                   float(y[pc.p5.w + t * 1024u + col]),
                                                                   shF[sg][e]));
#endif
                }
            }
            subgroupMemoryBarrierShared(); subgroupBarrier();
        }
    }
}
