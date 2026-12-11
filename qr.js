/* Small QR code generator (byte mode, error level M, versions 1-10) plus the UPI payment link. */
(function () {
  "use strict";
  const ECC = [10,16,26,18,24,16,18,22,22,26], BLOCKS = [1,1,1,2,2,4,4,4,5,5];
  function mul(x, y) { let z = 0; for (let i = 7; i >= 0; i--) { z = (z << 1) ^ ((z >>> 7) * 0x11d); z ^= ((y >>> i) & 1) * x; } return z; }
  function divisor(n) {
    const r = new Array(n).fill(0); r[n - 1] = 1; let root = 1;
    for (let i = 0; i < n; i++) { for (let j = 0; j < n; j++) { r[j] = mul(r[j], root); if (j + 1 < n) r[j] ^= r[j + 1]; } root = mul(root, 2); }
    return r;
  }
  function remainder(data, div) {
    const r = div.map(() => 0);
    for (const b of data) { const f = b ^ r.shift(); r.push(0); div.forEach((c, i) => r[i] ^= mul(c, f)); }
    return r;
  }
  function rawBytes(v) { let r = (16 * v + 128) * v + 64; if (v >= 2) { const a = Math.floor(v / 7) + 2; r -= (25 * a - 10) * a - 55; if (v >= 7) r -= 36; } return Math.floor(r / 8); }

  function codewords(bytes) {
    let v = 1, cap = 0;
    for (; v <= 10; v++) { cap = rawBytes(v) - ECC[v - 1] * BLOCKS[v - 1]; if (4 + (v < 10 ? 8 : 16) + bytes.length * 8 <= cap * 8) break; }
    if (v > 10) throw new Error("Text too long for a QR code");
    const bits = [], push = (val, len) => { for (let i = len - 1; i >= 0; i--) bits.push((val >>> i) & 1); };
    push(4, 4); push(bytes.length, v < 10 ? 8 : 16); bytes.forEach(b => push(b, 8));
    push(0, Math.min(4, cap * 8 - bits.length)); push(0, (8 - bits.length % 8) % 8);
    for (let pad = 0xec; bits.length < cap * 8; pad ^= 0xec ^ 0x11) push(pad, 8);
    const data = []; for (let i = 0; i < bits.length; i += 8) data.push(parseInt(bits.slice(i, i + 8).join(""), 2));
    const n = BLOCKS[v - 1], ecc = ECC[v - 1], total = rawBytes(v), shortN = n - total % n, shortLen = Math.floor(total / n) - ecc, div = divisor(ecc);
    const blocks = []; let k = 0;
    for (let i = 0; i < n; i++) { const d = data.slice(k, k += shortLen + (i < shortN ? 0 : 1)); blocks.push({ d, e: remainder(d, div) }); }
    const out = [];
    for (let i = 0; i <= shortLen; i++) blocks.forEach(b => { if (i < b.d.length) out.push(b.d[i]); });
    for (let i = 0; i < ecc; i++) blocks.forEach(b => out.push(b.e[i]));
    return { v, out };
  }

  function build(v, data, mask) {
    const size = v * 4 + 17, m = Array.from({ length: size }, () => new Array(size).fill(false)), fn = m.map(r => r.slice());
    const set = (x, y, d) => { m[y][x] = !!d; fn[y][x] = true; };
    for (let i = 0; i < size; i++) { set(6, i, i % 2 === 0); set(i, 6, i % 2 === 0); }
    for (const [cx, cy] of [[3, 3], [size - 4, 3], [3, size - 4]])
      for (let dy = -4; dy <= 4; dy++) for (let dx = -4; dx <= 4; dx++) {
        const d = Math.max(Math.abs(dx), Math.abs(dy)), x = cx + dx, y = cy + dy;
        if (x >= 0 && x < size && y >= 0 && y < size) set(x, y, d !== 2 && d !== 4);
      }
    if (v > 1) {
      const num = Math.floor(v / 7) + 2, step = Math.floor((v * 8 + num * 3 + 5) / (num * 4 - 4)) * 2, pos = [6];
      for (let p = size - 7; pos.length < num; p -= step) pos.splice(1, 0, p);
      pos.forEach((x, i) => pos.forEach((y, j) => {
        if ((i === 0 && j === 0) || (i === 0 && j === num - 1) || (i === num - 1 && j === 0)) return;
        for (let dy = -2; dy <= 2; dy++) for (let dx = -2; dx <= 2; dx++) set(x + dx, y + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1);
      }));
    }
    let rem = mask; for (let i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >>> 9) * 0x537);
    const f = ((mask << 10) | rem) ^ 0x5412, bit = (n, i) => (n >>> i) & 1;
    for (let i = 0; i <= 5; i++) set(8, i, bit(f, i));
    set(8, 7, bit(f, 6)); set(8, 8, bit(f, 7)); set(7, 8, bit(f, 8));
    for (let i = 9; i < 15; i++) set(14 - i, 8, bit(f, i));
    for (let i = 0; i < 8; i++) set(size - 1 - i, 8, bit(f, i));
    for (let i = 8; i < 15; i++) set(8, size - 15 + i, bit(f, i));
    set(8, size - 8, true);
    if (v >= 7) {
      let r = v; for (let i = 0; i < 12; i++) r = (r << 1) ^ ((r >>> 11) * 0x1f25);
      const bits = (v << 12) | r;
      for (let i = 0; i < 18; i++) { const a = size - 11 + i % 3, b = Math.floor(i / 3); set(a, b, bit(bits, i)); set(b, a, bit(bits, i)); }
    }
    let i = 0;
    for (let right = size - 1; right >= 1; right -= 2) {
      if (right === 6) right = 5;
      for (let k = 0; k < size; k++) for (let j = 0; j < 2; j++) {
        const x = right - j, y = ((right + 1) & 2) === 0 ? size - 1 - k : k;
        if (!fn[y][x] && i < data.length * 8) { m[y][x] = !!((data[i >>> 3] >>> (7 - (i & 7))) & 1); i++; }
      }
    }
    const rule = [(x, y) => (x + y) % 2, (x, y) => y % 2, x => x % 3, (x, y) => (x + y) % 3, (x, y) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2,
      (x, y) => x * y % 2 + x * y % 3, (x, y) => (x * y % 2 + x * y % 3) % 2, (x, y) => ((x + y) % 2 + x * y % 3) % 2][mask];
    for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) if (!fn[y][x] && rule(x, y) === 0) m[y][x] = !m[y][x];
    return m;
  }
  function penalty(m) {
    const n = m.length; let score = 0, dark = 0;
    const lines = m.map(r => r.map(Number).join("")).concat(m.map((_, x) => m.map(r => Number(r[x])).join("")));
    for (const l of lines) {
      (l.match(/0{5,}|1{5,}/g) || []).forEach(run => score += run.length - 2);
      score += 40 * (l.split("10111010000").length - 1 + l.split("00001011101").length - 1);
    }
    for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
      if (m[y][x]) dark++;
      if (x && y && m[y][x] === m[y][x - 1] && m[y][x] === m[y - 1][x] && m[y][x] === m[y - 1][x - 1]) score += 3;
    }
    return score + Math.floor(Math.abs(dark * 20 - n * n * 10) / (n * n)) * 10;
  }
  function matrix(text) {
    const { v, out } = codewords([...new TextEncoder().encode(text)]);
    let best, low = Infinity;
    for (let mask = 0; mask < 8; mask++) { const m = build(v, out, mask), s = penalty(m); if (s < low) { low = s; best = m; } }
    return best;
  }
  function svg(text, label = "Payment QR code") {
    const m = matrix(text), n = m.length + 8;
    let d = ""; m.forEach((r, y) => r.forEach((on, x) => { if (on) d += `M${x + 4} ${y + 4}h1v1h-1z`; }));
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n} ${n}" shape-rendering="crispEdges" role="img" aria-label="${label}"><rect width="${n}" height="${n}" fill="#fff"/><path d="${d}" fill="#000"/></svg>`;
  }

  window.QR = { matrix, svg };
  window.UPI = {
    valid: id => /^[A-Za-z0-9._-]{2,}@[A-Za-z][A-Za-z0-9._-]+$/.test(id || ""),
    link: (id, name, amount, code) => `upi://pay?pa=${encodeURIComponent(id).replace("%40", "@")}&pn=${encodeURIComponent(name.slice(0, 40))}&am=${amount}&cu=INR&tn=${encodeURIComponent("Order " + code)}`
  };
})();
