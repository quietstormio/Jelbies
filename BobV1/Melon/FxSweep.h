//
//  FxSweep.h
//  The signature moves' body effects (BlobBrain+SigMoves.swift -> Renderer.setBodyFX -> uniform `misc.w`): value = mode * 10 + progress (0...1), 0 = none (pixel-identical).
//    mode 1  Opal's rainbow glow: a soft rainbow band (red at the bottom ... violet at the top of the band) that rises through the body from the feet to above the crown
//    mode 2  Goldie's gleam: a bright diagonal gleam that sweeps across the body from the lower left to the upper right, a warm white core with a wider golden glow
//    mode 3  Sugar Cloud's candy swirl: pastel stripes (pink, mint, sky, lilac, butter) winding round the body, drifting as the turn goes, fading in and out
//  `Q` is the rest-space body point (the same space the blush and the markings use: the belly at y ~ 0.3, the eyes ~ 0.7, the crown ~ 1.2, x across, z to the front).
//  Returns the new colour in .rgb and the cover (0...1) in .w (the jelly's see-through alpha is raised by it so the effect is solid on the body).
//
#ifndef FX_SWEEP_H
#define FX_SWEEP_H

static float3 fxHue(float h) {
    float3 k = clamp(abs(fract(h + float3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
    return k;
}

static float4 sweepFX(float3 col, float v, float3 Q) {
    float mode = floor(v / 10.0 + 0.001);
    float p = clamp(v - 10.0 * mode, 0.0, 1.0);
    float lum = dot(col, float3(0.299, 0.587, 0.114));
    float k = 0.0;
    if (mode < 1.5) {                     // rainbow band
        float yc = mix(-0.25, 1.45, p);
        float d = (Q.y - yc) / 0.27;
        k = exp(-d * d * 1.1);
        float3 rb = fxHue(clamp(0.78 - (d * 0.5 + 0.5) * 0.78, 0.0, 0.78));          // red (low) ... violet (high)
        float3 lit = rb * (0.80 + 0.45 * lum) + float3(0.10);
        col = mix(col, lit, clamp(k * 1.05, 0.0, 0.92));
    } else if (mode < 2.5) {              // gold gleam
        float g = Q.x * 0.75 + Q.y;
        float c = mix(-0.55, 1.95, p);
        float d = (g - c);
        float core = exp(-pow(d / 0.11, 2.0));
        float glow = exp(-pow(d / 0.34, 2.0));
        k = max(core, glow * 0.6);
        col = mix(col, float3(1.0, 0.86, 0.45) * (0.9 + 0.5 * lum), glow * 0.55);
        col = mix(col, float3(1.0, 0.99, 0.92) * 1.25, core * 0.95);
    } else if (mode < 3.5) {              // candy swirl
        float ang = atan2(Q.x, Q.z) / 6.2831853;
        float s = fract(ang * 2.0 + Q.y * 1.35 - p * 1.6);
        float fade = smoothstep(0.0, 0.12, p) * (1.0 - smoothstep(0.88, 1.0, p));
        float band = smoothstep(0.0, 0.18, s) * (1.0 - smoothstep(0.55, 0.8, s));
        float idx = floor(fract(ang * 2.0 + Q.y * 1.35 - p * 1.6 + 0.0) * 5.0 + floor((ang * 2.0 + Q.y * 1.35 - p * 1.6)) * 0.0);
        float3 pal = idx < 0.5 ? float3(1.0, 0.62, 0.78) : idx < 1.5 ? float3(0.62, 1.0, 0.82) : idx < 2.5 ? float3(0.62, 0.84, 1.0) : idx < 3.5 ? float3(0.80, 0.68, 1.0) : float3(1.0, 0.95, 0.66);
        k = band * fade;
        col = mix(col, pal * (0.78 + 0.45 * lum), clamp(k * 0.85, 0.0, 0.85));
    } else {                              // pearl shimmer: a soft iridescent sheen (pink, sky, mint, butter) drifting over the whole body, breathing in and out
        float fade = smoothstep(0.0, 0.14, p) * (1.0 - smoothstep(0.86, 1.0, p));
        float ph = Q.y * 1.9 + Q.x * 1.1 + Q.z * 0.6 - p * 3.2;
        float3 irid = 0.5 + 0.5 * cos(6.2831853 * (fract(ph * 0.5) + float3(0.0, 0.33, 0.67)));
        irid = mix(float3(1.0), irid, 0.40);
        float pulse = 0.72 + 0.28 * sin(p * 6.2831853 * 3.0);
        k = fade * pulse * 0.6;
        col = mix(col, irid * (0.88 + 0.25 * lum), clamp(k * 0.62, 0.0, 0.40));
    }
    return float4(col, saturate(k));
}

#endif
