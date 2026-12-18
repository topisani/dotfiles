.pragma library

// Match quality of `query` against `text` in [0, 1], 0 meaning no match. Every
// whitespace-separated query token has to match; the result is their average.
function score(query, text) {
    if (!text)
        return 0;
    const tokens = query.toLowerCase().split(/\s+/).filter(t => t);
    if (!tokens.length)
        return 0;
    const lower = text.toLowerCase();
    let total = 0;
    for (const t of tokens) {
        const s = tokenScore(t, text, lower);
        if (!s)
            return 0;
        total += s;
    }
    return total / tokens.length;
}

function isAlnum(c) {
    return c.toLowerCase() !== c.toUpperCase() || (c >= "0" && c <= "9");
}

// Start of the text, after a separator, or a camelCase hump.
function isWordStart(text, i) {
    if (i === 0)
        return true;
    const prev = text[i - 1], c = text[i];
    return !isAlnum(prev) || (c !== c.toLowerCase() && prev !== prev.toUpperCase());
}

function tokenScore(t, text, lower) {
    if (lower.startsWith(t))
        return t.length === lower.length ? 1 : 0.9;
    // Substring starting a word, or (for 3+ characters, to keep short queries precise)
    // anywhere.
    let best = 0;
    for (let i = lower.indexOf(t); i >= 0; i = lower.indexOf(t, i + 1)) {
        if (isWordStart(text, i))
            return 0.8;
        if (t.length >= 3)
            best = 0.55;
    }
    if (best || t.length < 2)
        return best;
    // In-order subsequence: initials ("vsc" -> Visual Studio Code) score well, scattered
    // characters poorly.
    let pos = 0, starts = 0, first = -1;
    for (const c of t) {
        pos = lower.indexOf(c, pos);
        if (pos < 0)
            return 0;
        if (first < 0)
            first = pos;
        if (isWordStart(text, pos))
            starts++;
        pos++;
    }
    if (starts === t.length)
        return 0.7;
    if (t.length < 3)
        return 0;
    const density = t.length / (pos - first);
    return density < 0.3 ? 0 : 0.2 + 0.3 * density * (starts + 1) / (t.length + 1);
}

// Frecency: an exponentially decaying use count. Entries are { score, last } (ms epoch).
const halfLife = 5 * 24 * 3600 * 1000;

function frecency(entry, now) {
    return entry ? entry.score * Math.pow(0.5, (now - entry.last) / halfLife) : 0;
}

function bump(entry, now) {
    return { score: frecency(entry, now) + 1, last: now };
}

// Multiplier applied to match scores: frequently/recently used items rank higher, but
// a much better match still wins.
function boost(frec) {
    return 1 + 0.15 * Math.log2(1 + frec);
}
