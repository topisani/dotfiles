.pragma library

// Editable output drafts for the display settings, and their conversion to niri
// output actions and outputs.kdl config.

const TRANSFORMS = ["Normal", "90", "180", "270", "Flipped", "Flipped90", "Flipped180", "Flipped270"];
const TRANSFORM_LABELS = ["None", "90°", "180°", "270°", "Flipped", "Flipped 90°", "Flipped 180°", "Flipped 270°"];
const SCALES = [1, 1.25, 1.5, 1.75, 2, 2.5, 3];

// "Flipped90" -> "flipped-90", as written in niri's config.
function kdlTransform(t) {
    return t.replace(/^Flipped(\d+)$/, "flipped-$1").toLowerCase();
}

function fromKdlTransform(t) {
    const i = TRANSFORMS.findIndex(x => kdlTransform(x) === t);
    return i >= 0 ? TRANSFORMS[i] : "Normal";
}

// niri's "make model serial" output description, as matched by config blocks.
function description(d) {
    return [d.make || "Unknown", d.model || "Unknown", d.serial || "Unknown"].join(" ");
}

function keys(d) {
    return [d.name, description(d)];
}

// New config blocks name monitors by description (stable across ports) when they have a serial.
function blockName(d) {
    return d.serial ? description(d) : d.name;
}

function label(d) {
    return d.isVirtual ? d.name : [d.make, d.model].filter(s => s).join(" ") || d.name;
}

function fromOutput(o, saved) {
    const modes = o.modes ?? [];
    const m = modes[o.currentMode] ?? modes.find(m => m.isPreferred) ?? modes[0] ?? { width: 1920, height: 1080, refreshRate: 60000 };
    return {
        name: o.name,
        make: o.make,
        model: o.modelName,
        serial: o.serial,
        isVirtual: o.isVirtual,
        modes,
        vrrSupported: o.vrrSupported,
        enabled: o.isEnabled,
        mode: { width: m.width, height: m.height, refresh: m.refreshRate },
        scale: o.isEnabled ? o.outputScale : (saved?.scale ?? 1),
        transform: o.isEnabled ? o.outputTransform : fromKdlTransform(saved?.transform ?? "normal"),
        x: o.isEnabled ? o.logicalX : (saved?.position?.x ?? 0),
        y: o.isEnabled ? o.logicalY : (saved?.position?.y ?? 0),
        vrr: o.vrrEnabled,
        mirror: "",
        persist: !!saved?.createVirtual,
    };
}

function copy(d) {
    return Object.assign({}, d, { mode: Object.assign({}, d.mode) });
}

// Logical size, as niri computes it: mode size, rotated, divided by scale.
function rect(d) {
    const rotated = /90|270/.test(d.transform);
    const w = rotated ? d.mode.height : d.mode.width;
    const h = rotated ? d.mode.width : d.mode.height;
    return { x: d.x, y: d.y, w: Math.round(w / d.scale), h: Math.round(h / d.scale) };
}

function sameMode(a, b) {
    return a.width === b.width && a.height === b.height && a.refresh === b.refresh;
}

// Unique resolutions, largest first, as [{ width, height }].
function resolutions(modes) {
    const seen = new Set();
    return modes.filter(m => !seen.has(m.width + "x" + m.height) && seen.add(m.width + "x" + m.height))
        .map(m => ({ width: m.width, height: m.height }))
        .sort((a, b) => b.width * b.height - a.width * a.height);
}

// Refresh rates (mHz) available at a resolution, highest first.
function refreshRates(modes, width, height) {
    return modes.filter(m => m.width === width && m.height === height).map(m => m.refreshRate).sort((a, b) => b - a);
}

function hz(mhz) {
    return +(mhz / 1000).toFixed(mhz % 1000 ? 2 : 0);
}

// Calls on niri (the Niri plugin object) to go from `from` to `to`. Returns error strings.
function apply(niri, from, to) {
    const errors = [];
    const run = (ok, what) => { if (!ok) errors.push(to.name + ": " + what); };
    if (to.enabled !== from.enabled)
        run(niri.setOutputEnabled(to.name, to.enabled), to.enabled ? "enable" : "disable");
    if (!to.enabled)
        return errors;
    if (!sameMode(to.mode, from.mode)) {
        const r = to.mode.refresh / 1000;
        run(to.isVirtual ? niri.setOutputCustomMode(to.name, to.mode.width, to.mode.height, r)
                         : niri.setOutputMode(to.name, to.mode.width, to.mode.height, r), "mode");
    }
    if (to.scale !== from.scale) run(niri.setOutputScale(to.name, to.scale), "scale");
    if (to.transform !== from.transform) run(niri.setOutputTransform(to.name, to.transform), "rotation");
    if (to.x !== from.x || to.y !== from.y) run(niri.setOutputPosition(to.name, to.x, to.y), "position");
    if (to.vrr !== from.vrr && to.vrrSupported) run(niri.setOutputVrr(to.name, to.vrr, false), "VRR");
    return errors;
}

// outputs.kdl config for a draft, keeping saved fields the UI doesn't edit.
function toConfig(d, saved) {
    if (!d.enabled)
        return Object.assign({}, saved ?? {}, { off: true });
    const c = {
        mode: { width: d.mode.width, height: d.mode.height, refresh: d.mode.refresh / 1000 },
        scale: d.scale,
        transform: kdlTransform(d.transform),
        position: { x: d.x, y: d.y },
    };
    if (d.vrr) c.vrr = saved?.vrr === "on-demand" ? "on-demand" : true;
    if (d.isVirtual) c.createVirtual = true;
    return c;
}
