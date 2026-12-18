.pragma library

// Output layout geometry, in niri logical pixels. Rects are { x, y, w, h }.

function overlaps(a, b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}

// Shares an edge segment (not just a corner) with b.
function touches(a, b) {
    const xEdge = a.x + a.w === b.x || b.x + b.w === a.x;
    const yEdge = a.y + a.h === b.y || b.y + b.h === a.y;
    const xSpan = a.x < b.x + b.w && b.x < a.x + a.w;
    const ySpan = a.y < b.y + b.h && b.y < a.y + a.h;
    return (xEdge && ySpan) || (yEdge && xSpan);
}

function clamp(v, lo, hi) {
    return Math.max(lo, Math.min(hi, v));
}

// Snap a rect being dragged to edges/centres of the others, per axis, within `threshold`.
function snap(r, others, threshold) {
    let x = r.x, y = r.y, dx = threshold, dy = threshold;
    for (const o of others) {
        for (const c of [o.x - r.w, o.x + o.w, o.x, o.x + o.w - r.w, o.x + (o.w - r.w) / 2]) {
            if (Math.abs(c - r.x) < dx) { dx = Math.abs(c - r.x); x = c; }
        }
        for (const c of [o.y - r.h, o.y + o.h, o.y, o.y + o.h - r.h, o.y + (o.h - r.h) / 2]) {
            if (Math.abs(c - r.y) < dy) { dy = Math.abs(c - r.y); y = c; }
        }
    }
    return { x: Math.round(x), y: Math.round(y), w: r.w, h: r.h };
}

// Final position for a dropped rect: keep it if it touches another output without
// overlapping any, otherwise move it to the nearest valid spot along another output's edge.
function resolve(r, others) {
    if (!others.length) return { x: 0, y: 0, w: r.w, h: r.h };
    const free = c => !others.some(o => overlaps(c, o));
    if (free(r) && others.some(o => touches(r, o))) return r;

    let best = null, bestDist = Infinity;
    const consider = (x, y) => {
        const c = { x: Math.round(x), y: Math.round(y), w: r.w, h: r.h };
        const d = Math.hypot(c.x - r.x, c.y - r.y);
        if (d < bestDist && free(c)) { best = c; bestDist = d; }
    };
    for (const o of others) {
        // Keep at least a 1px shared edge so the outputs stay connected.
        const y = clamp(r.y, o.y - r.h + 1, o.y + o.h - 1);
        const x = clamp(r.x, o.x - r.w + 1, o.x + o.w - 1);
        consider(o.x - r.w, y);
        consider(o.x + o.w, y);
        consider(x, o.y - r.h);
        consider(x, o.y + o.h);
        // Edge-aligned variants, in case the clamped spot collides with a third output.
        for (const ay of [o.y, o.y + o.h - r.h]) { consider(o.x - r.w, ay); consider(o.x + o.w, ay); }
        for (const ax of [o.x, o.x + o.w - r.w]) { consider(ax, o.y - r.h); consider(ax, o.y + o.h); }
    }
    return best ?? { x: Math.max(...others.map(o => o.x + o.w)), y: 0, w: r.w, h: r.h };
}

// Shift all rects so the layout starts at 0,0.
function normalize(rects) {
    if (!rects.length) return rects;
    const minX = Math.min(...rects.map(r => r.x));
    const minY = Math.min(...rects.map(r => r.y));
    return rects.map(r => Object.assign({}, r, { x: r.x - minX, y: r.y - minY }));
}

function bounds(rects) {
    if (!rects.length) return { x: 0, y: 0, w: 1, h: 1 };
    const x = Math.min(...rects.map(r => r.x));
    const y = Math.min(...rects.map(r => r.y));
    return {
        x, y,
        w: Math.max(...rects.map(r => r.x + r.w)) - x,
        h: Math.max(...rects.map(r => r.y + r.h)) - y,
    };
}
