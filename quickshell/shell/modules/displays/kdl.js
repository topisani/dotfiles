.pragma library

// Minimal reader/writer for niri `output` blocks. Only the settings the display UI
// manages are parsed; any other line inside a block (struts, comments, …) and any text
// outside blocks is kept verbatim.

const MANAGED = /^(off|create-virtual|mode|scale|transform|position|variable-refresh-rate)\b/;

function unquote(s) {
    return s.replace(/^"/, "").replace(/"$/, "").replace(/\\"/g, '"');
}

function quote(s) {
    return '"' + String(s).replace(/"/g, '\\"') + '"';
}

function parseManaged(line, cfg) {
    let m;
    if (line === "off")
        cfg.off = true;
    else if (line === "create-virtual")
        cfg.createVirtual = true;
    else if ((m = line.match(/^mode\s+"(\d+)x(\d+)(?:@([\d.]+))?"/)))
        cfg.mode = { width: +m[1], height: +m[2], refresh: m[3] ? +m[3] : null };
    else if ((m = line.match(/^scale\s+([\d.]+)/)))
        cfg.scale = +m[1];
    else if ((m = line.match(/^transform\s+"([^"]+)"/)))
        cfg.transform = m[1];
    else if ((m = line.match(/^position\s+x=(-?\d+)\s+y=(-?\d+)/)))
        cfg.position = { x: +m[1], y: +m[2] };
    else if ((m = line.match(/^variable-refresh-rate(\s+on-demand=true)?/)))
        cfg.vrr = m[1] ? "on-demand" : true;
}

// Returns { items: [{ raw } | { name, config, extra: [lines] }] }.
function parse(text) {
    const items = [];
    let raw = [];
    let block = null;
    let depth = 0;
    for (const line of text.split("\n")) {
        const t = line.trim();
        if (!block) {
            const m = t.match(/^output\s+("(?:[^"\\]|\\.)*")\s*\{\s*$/);
            if (m) {
                if (raw.length) items.push({ raw: raw.join("\n") });
                raw = [];
                block = { name: unquote(m[1]), config: {}, extra: [] };
                depth = 1;
            } else {
                raw.push(line);
            }
            continue;
        }
        const opens = (t.match(/\{/g) || []).length;
        const closes = (t.match(/\}/g) || []).length;
        if (depth === 1 && t === "}") {
            items.push(block);
            block = null;
            depth = 0;
            continue;
        }
        if (depth === 1 && MANAGED.test(t))
            parseManaged(t.replace(/\s*\/\/.*$/, ""), block.config);
        else
            block.extra.push(line);
        depth += opens - closes;
    }
    if (block) items.push(block); // unterminated: keep what we have
    if (raw.length) items.push({ raw: raw.join("\n") });
    return { items };
}

function formatRefresh(r) {
    return Number(r).toFixed(3);
}

function serializeBlock(b) {
    const c = b.config;
    const out = ["output " + quote(b.name) + " {"];
    if (c.off) out.push("    off");
    if (c.createVirtual) out.push("    create-virtual");
    if (c.mode) out.push("    mode " + quote(c.mode.width + "x" + c.mode.height + (c.mode.refresh ? "@" + formatRefresh(c.mode.refresh) : "")));
    if (c.scale !== undefined) out.push("    scale " + +Number(c.scale).toFixed(4));
    if (c.transform !== undefined) out.push("    transform " + quote(c.transform));
    if (c.position) out.push("    position x=" + Math.round(c.position.x) + " y=" + Math.round(c.position.y));
    if (c.vrr) out.push("    variable-refresh-rate" + (c.vrr === "on-demand" ? " on-demand=true" : ""));
    // Drop leading blank lines from preserved content so blocks stay tidy.
    const extra = b.extra.slice();
    while (extra.length && extra[0].trim() === "") extra.shift();
    while (extra.length && extra[extra.length - 1].trim() === "") extra.pop();
    if (extra.length) out.push(...extra);
    out.push("}");
    return out.join("\n");
}

function serialize(doc) {
    return doc.items.map(i => i.raw !== undefined ? i.raw : serializeBlock(i)).join("\n")
        .replace(/\n{3,}/g, "\n\n").replace(/\n*$/, "\n");
}

// Find the block configuring an output, matching niri's rules: the connector name or
// "make model serial", case-insensitively.
function findBlock(doc, keys) {
    const lower = keys.filter(k => k).map(k => k.toLowerCase());
    return doc.items.find(i => i.name !== undefined && lower.includes(i.name.toLowerCase())) ?? null;
}

// Set the managed config of an output, creating its block (named `name`) if needed.
function setOutput(doc, keys, name, config) {
    let b = findBlock(doc, keys);
    if (!b) {
        b = { name, config: {}, extra: [] };
        if (doc.items.length && doc.items[doc.items.length - 1].raw === undefined)
            doc.items.push({ raw: "" });
        doc.items.push(b);
    }
    b.config = config;
    return b;
}

function removeOutput(doc, keys) {
    const b = findBlock(doc, keys);
    if (b) doc.items.splice(doc.items.indexOf(b), 1);
}
