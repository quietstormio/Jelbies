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

// Modes 5...17 (wave 2 + Berry): all SOFT and pulled toward the skin's own colour (the owner's note on Opal: gentle, pastel, never a hard stripe).
//  5 sunset (a warm orange-to-pink band sweeping top-down)   6 tide (a light wave band travelling side to side)   7 lagoon (soft water caustics)   8 marble (pale turning ribbons)
//  9 silver (a mirror flash band)   10 ruby (a slow heartbeat glow)   11 sapphire (a faceted blue-white sweep)   12 penny (Silver's mirror shine in copper)   13 rosy (a pink bloom)   14 cocoa (a warm glow)
//  15 clover (a mint glow)   16 daydream (a lilac haze)   17 berry (a green spring glow on the leafy top)   18 blue (soft waves of blues)   19 alien hover (Matcha's glowing antenna tips)
static float4 sweepFX2(float3 col, float mode, float p, float3 Q) {
    float lum = dot(col, float3(0.299, 0.587, 0.114));
    float env = smoothstep(0.0, 0.14, p) * (1.0 - smoothstep(0.86, 1.0, p));
    float k = 0.0;
    float3 tint = float3(1.0);
    float amt = 0.3;
    if (mode < 5.5) {                       // sunset
        float yc = mix(1.55, -0.3, p);
        float d = (Q.y - yc) / 0.5;
        k = exp(-d * d);
        tint = mix(float3(1.0, 0.78, 0.50), float3(1.0, 0.55, 0.78), smoothstep(-1.0, 1.0, d));
        amt = 0.62;
    } else if (mode < 6.5) {                // tide
        float xc = 0.8 * sin(p * 6.2831853 * 1.5);
        float d = (Q.x + 0.12 * sin(Q.y * 4.0 + p * 6.0) - xc) / 0.32;
        k = exp(-d * d) * env;
        tint = float3(0.78, 0.93, 1.0);
        amt = 0.38;
    } else if (mode < 7.5) {                // lagoon caustics
        float v = sin(Q.x * 10.0 + Q.y * 6.0 + p * 9.0) + sin(Q.x * 6.0 - Q.y * 9.0 - p * 7.0) + 0.6 * sin(Q.x * 14.0 + Q.y * 12.0 + p * 11.0);
        k = smoothstep(0.6, 1.7, v) * env;
        tint = float3(0.84, 1.0, 0.97);
        amt = 0.62;
    } else if (mode < 8.5) {                // marble ribbons
        float ang = atan2(Q.x, Q.z) / 6.2831853;
        float s = fract(ang * 2.0 + Q.y * 1.1 - p * 0.9);
        k = smoothstep(0.0, 0.1, s) * (1.0 - smoothstep(0.18, 0.32, s)) * env;
        tint = float3(0.95, 0.95, 1.0);
        amt = 0.45;
    } else if (mode < 9.5) {                // silver mirror flash
        float xc = mix(-0.85, 0.85, p);
        float d = (Q.x * 0.92 + Q.y * 0.22 - xc);
        k = max(exp(-pow(d / 0.10, 2.0)), 0.25 * exp(-pow(d / 0.32, 2.0)));
        float edge = exp(-pow((abs(d) - 0.24) / 0.07, 2.0));                      // (thin cool shadow lines either side of the flash: a mirror's reflection edge, so it reads on a light silver body)
        col *= 1.0 - 0.26 * edge * smoothstep(0.0, 0.15, p) * (1.0 - smoothstep(0.85, 1.0, p));
        tint = float3(1.0, 1.0, 1.0);
        amt = 0.90;
    } else if (mode < 10.5) {               // ruby heartbeat
        float b = pow(abs(sin(p * 3.0 * 3.14159265)), 6.0);
        k = b * env * (0.65 + 0.35 * (1.0 - min(1.0, abs(Q.x) * 1.1)));
        tint = float3(1.0, 0.42, 0.50);
        amt = 0.62;
    } else if (mode < 11.5) {               // sapphire facets
        float u = Q.x * 0.8 + Q.y;
        float fq = floor(u * 5.0) / 5.0;
        float d = (fq - mix(-0.6, 1.7, p)) / 0.2;
        k = exp(-d * d) * (0.65 + 0.35 * step(0.5, fract(u * 5.0)));
        tint = float3(0.80, 0.89, 1.0);
        amt = 0.55;
    } else if (mode < 12.5) {               // penny shine: the SAME mirror-shine band as Silver (mode 9), with its shadow edges, tinted toward the copper skin
        float xc = mix(-0.85, 0.85, p);
        float d = (Q.x * 0.92 + Q.y * 0.22 - xc);
        k = max(exp(-pow(d / 0.10, 2.0)), 0.25 * exp(-pow(d / 0.32, 2.0)));
        float edge = exp(-pow((abs(d) - 0.24) / 0.07, 2.0));
        col *= 1.0 - 0.26 * edge * smoothstep(0.0, 0.15, p) * (1.0 - smoothstep(0.85, 1.0, p));
        tint = float3(1.0, 0.86, 0.72);
        amt = 0.90;
    } else if (mode < 13.5) {               // rosy bloom
        k = env * (0.6 + 0.4 * smoothstep(-0.2, 0.6, Q.z));
        tint = float3(1.0, 0.72, 0.80);
        amt = 0.24;
    } else if (mode < 14.5) {               // cocoa warmth
        k = env * (0.7 + 0.3 * sin(p * 6.2831853 * 2.0));
        tint = float3(0.97, 0.76, 0.60);
        amt = 0.22;
    } else if (mode < 15.5) {               // clover mint
        k = env * (0.7 + 0.3 * sin(p * 6.2831853 * 2.0 + Q.y * 2.0));
        tint = float3(0.72, 1.0, 0.80);
        amt = 0.22;
    } else if (mode < 16.5) {               // daydream haze
        k = env * (0.65 + 0.35 * sin(Q.y * 3.0 + p * 5.0));
        tint = float3(0.86, 0.80, 1.0);
        amt = 0.26;
    } else if (mode < 17.5) {               // berry: the leafy top springs green
        float top = smoothstep(0.55, 1.0, Q.y);
        float pulse = 0.6 + 0.4 * sin(p * 6.2831853 * 3.0);
        k = top * env * pulse;
        tint = float3(0.55, 0.95, 0.50);
        amt = 0.70;
    } else if (mode > 18.5) {               // alien hover (Matcha): the antenna tips glow pale green and blink twice (p 0.05 ... 0.33), a soft steady glow while it floats, and a faint mint wash on the body
        float tips = smoothstep(1.26, 1.38, Q.y);
        float x = (p - 0.05) / 0.28;
        float b = (x > 0.0 && x < 1.0) ? pow(abs(sin(x * 6.2831853)), 1.2) : 0.0;
        float hold = smoothstep(0.30, 0.38, p) * (1.0 - smoothstep(0.84, 0.96, p));
        float glow = max(b, 0.55 * hold);
        float wash = hold * 0.5 * smoothstep(0.35, 0.65, p + 0.0);
        k = max(tips * glow, wash * (1.0 - tips));
        tint = float3(0.80, 1.0, 0.84);
        amt = mix(0.20, 0.95, tips);
    } else {                                // blue flash: smooth waves of blues (own, sky, ocean, navy, teal, own) rolling up the whole body, never a strobe
        float s = clamp(p * 5.0 - (Q.y - 0.4) * 0.9 + 0.45, 0.0, 5.0);
        float i0 = min(floor(s), 4.0);
        float f = smoothstep(0.0, 1.0, s - i0);
        float3 a = col, b = col;
        float3 pal[6] = { col, float3(0.62, 0.84, 1.0), float3(0.22, 0.52, 0.92), float3(0.16, 0.26, 0.62), float3(0.26, 0.80, 0.84), col };
        a = pal[int(i0)]; b = pal[int(i0) + 1];
        tint = mix(a, b, f);
        k = env;
        amt = 0.80;
        float3 lit = mix(tint * (0.80 + 0.32 * lum), col, 0.20);
        col = mix(col, lit, clamp(k * amt, 0.0, 0.85));
        return float4(col, saturate(k * 0.5));
    }
    float3 lit = mix(tint * (0.86 + 0.30 * lum), col, 0.28);
    col = mix(col, lit, clamp(k * amt, 0.0, 0.85));
    return float4(col, saturate(k * 0.5));
}

static float4 sweepFX(float3 col, float v, float3 Q) {
    float mode = floor(v / 10.0 + 0.001);
    float p = clamp(v - 10.0 * mode, 0.0, 1.0);
    if (mode > 4.5) { return sweepFX2(col, mode, p, Q); }
    float lum = dot(col, float3(0.299, 0.587, 0.114));
    float k = 0.0;
    if (mode < 1.5) {                     // rainbow band
        float yc = mix(-0.35, 1.55, p);
        float d = (Q.y - yc) / 0.42;                                                  // (a wide, feathered band)
        k = exp(-d * d * 0.8) * 0.6;
        float3 rb = fxHue(clamp(0.78 - (d * 0.5 + 0.5) * 0.78, 0.0, 0.78));          // red (low) ... violet (high)
        float3 pastel = mix(rb, float3(1.0), 0.62);                                    // soft, low saturation
        float3 lit = mix(pastel * (0.86 + 0.30 * lum), col, 0.40);                     // and pulled toward the skin's own colour: an opalescent shimmer, not a stripe
        col = mix(col, lit, clamp(k * 0.75, 0.0, 0.45));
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
