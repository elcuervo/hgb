const $ = (s) => document.querySelector(s),
  cv = $("main>canvas"),
  ctx = cv.getContext("2d"),
  W = cv.width,
  H = cv.height,
  buf = document.createElement("canvas");
const g = buf.getContext("2d", { willReadFrequently: true });
const { sin, cos, PI, exp, sqrt, abs, min, max, floor, hypot } = Math,
  T = PI * 2,
  clamp = (x) => max(0, min(1, x)),
  smooth = (x) => ((x = clamp(x)), x * x * (3 - 2 * x)),
  ease = (a, b, t) => smooth((t - a) / (b - a));
let seed = 171,
  rnd = () =>
    (seed = (Math.imul(1664525, seed) + 1013904223) >>> 0) / 4294967296;
let x = 0,
  y = 0,
  X = 0,
  Y = 0,
  t = 0,
  age = 99,
  last = 0,
  halt = matchMedia("(prefers-reduced-motion: reduce)").matches;
const mobileQuery = matchMedia("(max-width: 800px), (pointer: coarse)");
let mobile = mobileQuery.matches;
const screen = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5],
  grain = new Uint8Array(W * H);
for (let i = 0; i < grain.length; i++)
  grain[i] = screen[(i % 4) + 4 * (((i / W) | 0) % 4)] * 14 + floor(25 * rnd());
function printInk() {
  let im = g.getImageData(0, 0, buf.width, buf.height),
    v = im.data;
  for (let j = 0, i = 0; i < v.length; j++, i += 4) {
    let a = v[i],
      d = grain[j],
      red = a > d,
      hot = a > 211 + d * 0.19;
    v[i] = red ? 255 : 8;
    v[i + 1] = hot ? 74 + (a - 211) * 2 : red ? 32 : 5;
    v[i + 2] = hot ? 46 + (a - 211) * 1.6 : red ? 21 : 6;
    v[i + 3] = 255;
  }
  ctx.putImageData(im, 0, 0);
}
function ring(r, c, w) {
  g.strokeStyle = c;
  g.lineWidth = w;
  g.beginPath();
  g.arc(0, 0, r, 0, T);
  g.stroke();
}
function debris(h, n) {
  if (h < 0 || h > 1.4) return;
  g.globalAlpha = (1 - clamp(h / 1.4)) ** 2;
  for (let i = 0; i < n; i++) {
    let a = rnd() * T,
      r = (1 - exp(-h * 3.8)) * (100 + rnd() * 320),
      l = 1 + 18 * rnd() * exp(-h * 5);
    g.strokeStyle = i % 4 ? "#f00" : "#900";
    g.lineWidth = 0.6 + rnd() * 2;
    g.beginPath();
    g.moveTo(r * cos(a), r * sin(a));
    g.lineTo((r + l) * cos(a), (r + l) * sin(a));
    g.stroke();
  }
  g.globalAlpha = 1;
}
const diskSeed = seed;
let dust;
function prepareDisk() {
  // Keep the same orbit coordinates and four-pixel dither grid at either size.
  const scale = mobile ? 0.8 : 1;
  cv.width = buf.width = W * scale;
  cv.height = buf.height = H * scale;
  g.scale(scale, scale);
  seed = diskSeed;
  dust = Array.from({ length: mobile ? 3600 : 12600 }, () => {
    const u = rnd(),
      angle = T * rnd() + u * 6,
      z = rnd() - 0.5,
      width = (0.96 + 1.65 * rnd()) * (mobile ? 1.4 : 1),
      c = rnd();
    return {
      u,
      angle,
      width,
      color: c > 0.95 ? "#eb0000" : c > 0.75 ? "#880000" : "#430000",
      radius: 85 + u * u * 269,
      speed: 1.7 / (0.42 + u * u * 3),
      height: z * (7 + u * 32),
      halo: u * u * 145 + z * 10,
    };
  });
}

// Accretion disk and gravitational collapse
function sink() {
  let inwards = ease(0, 0.59, age) - ease(0.6, 1.52, age),
    hit = ease(0.57, 0.67, age) - ease(0.67, 1.35, age);
  g.rotate(-0.48 + 0.16 * x + 0.08 * sin(0.54 * t));
  cells(false, inwards, hit);
  let tilt = 0.245 + 0.14 * y + 0.095 * sin(0.95 * t),
    R = 73 + 4 * sin(3 * t) - 48 * inwards + 31 * hit,
    half = dust.length / 2,
    dilation = 1 - 0.79 * inwards + 0.32 * hit,
    orbit = t + 1.35 * inwards;
  for (let layer = 0; layer < 2; layer++) {
    if (layer) {
      g.fillStyle = "#000";
      g.beginPath();
      g.arc(0, 0, R, 0, T);
      g.fill();
      for (let i = 0; i < 22; i++)
        ring(R + i * 0.84, "rgb(" + floor(244 * exp(-i * 0.14)) + ",0,0)", 1.2);
    }
    g.globalCompositeOperation = "lighter";
    for (let i = layer * half; i < (layer + 1) * half; i++) {
      let particle = dust[i],
        u = particle.u,
        r = particle.radius * dilation,
        a = particle.angle + particle.speed * orbit,
        s = sin(a),
        l = cos(a),
        a1 = r * l,
        depth = 1 / (1 - r * s * 0.00125);
      let bend = max(0, 1 - (a1 / (R * 1.6)) ** 2);
      let v = r * s * tilt + particle.height + sin(r * 0.16 - t * 3) * 3;
      if (layer === 0) v -= bend * (R * 1.18 + u * 18) * (0.4 + 0.6 * abs(s));
      else v += bend * (R * 0.62 + u * 21) * (0.55 + 0.45 * abs(s));
      let px = a1 * depth,
        py = v * depth;
      if (layer && px * px + py * py < R * R * 0.7) continue;
      let width = particle.width * depth;
      g.fillStyle = particle.color;
      g.fillRect(px, py, width * (1.32 + inwards * 2), width);
      if (layer === 0 && !mobile && u < 0.7) {
        let f = R + particle.halo;
        g.fillStyle = "#450000";
        g.fillRect(f * l, f * s * (s < 0 ? 1 : 0.36), 1.7, 1.5);
      }
    }
    g.globalCompositeOperation = "source-over";
  }
  cells(true, inwards, hit);
  debris(age - 0.6, mobile ? 180 : 430);
}

// Cache projected red cell surfaces by tilt
const atlas = [],
  meridians = 420,
  circleX = new Float64Array(meridians),
  circleY = new Float64Array(meridians);
for (let i = 0; i < meridians; i++) {
  circleX[i] = cos((T * i) / meridians);
  circleY[i] = sin((T * i) / meridians);
}
function cellFrame(i) {
  if (atlas[i]) return atlas[i];
  let c = document.createElement("canvas");
  c.width = c.height = 88;
  let b = c.getContext("2d"),
    im = b.createImageData(88, 88),
    v = im.data,
    depth = new Float32Array(7744).fill(-100),
    a = (i * PI) / 68,
    s = sin(a),
    q = cos(a);
  for (let j = 0; j <= 156; j++) {
    let u = (PI * j) / 156,
      r = sin(u),
      h = cos(u),
      f = 0.115 + 0.62 * r * r - 0.42 * r ** 4,
      z = h * f;
    let nz = h,
      nr = r * f - h * h * (1.24 * r - 1.68 * r ** 3),
      normal = sqrt(nr * nr + nz * nz),
      shade = 30 + 32 * r ** 8 - 107 * exp(-r * r * 6);
    for (let l = 0; l < meridians; l++) {
      let A = circleX[l],
        B = circleY[l],
        X = 43 + r * A * 41,
        Y = 43 + (r * B * q - z * s) * 41,
        Z = r * B * s + z * q;
      let idx = floor(X) + 88 * floor(Y);
      if (depth[idx] >= Z) continue;
      depth[idx] = Z;
      let light =
        (-0.39 * nr * A -
          0.62 * (nr * B * q - nz * s) +
          0.66 * (nr * B * s + nz * q)) /
        normal;
      v[idx * 4] = shade + 185 * max(0, light);
      v[idx * 4 + 3] = 255;
    }
  }
  b.putImageData(im, 0, 0);
  return (atlas[i] = c);
}
function cells(front, pull, blast) {
  for (let i = 0; i < 19; i++) {
    let phase = i * 2.39996 + t * (0.25 + 0.065 * (i % 5)) + pull * 1.35,
      near = sin(phase);
    if (near > 0 !== front) continue;
    let radius = (141 + ((i * 61) % 158)) * (1 - pull * 0.94 + blast * 0.15),
      D = 1 / (1 - 0.31 * near);
    let px = radius * cos(phase) * D,
      py =
        (radius * near * 0.42 + sin(phase * 2 + i * 3.4) * 55 * (1 - pull)) * D;
    let size =
      (i % 4 === 0 ? 50 : 22 + 12 * sin(i * 12)) * D * (1 - 0.92 * pull);
    let angle = abs(sin(t * 0.68 + i * 3.7)) * 0.97;
    g.save();
    g.globalAlpha = halt
      ? 1
      : 1 - ease(0.03 + i * 0.006, 0.23 + i * 0.006, scrollY / innerHeight);
    g.translate(px, py);
    g.rotate(phase + t * 0.29 + i);
    g.scale(1 + pull * 1.4, 1);
    g.drawImage(
      cellFrame(Math.round(angle * 34)),
      -size / 2,
      -size / 2,
      size,
      size,
    );
    g.restore();
  }
}
let visible = true;
new IntersectionObserver(([e]) => (visible = e.isIntersecting)).observe(cv);
function draw() {
  seed = 71;
  g.fillStyle = "#000";
  g.fillRect(0, 0, W, H);
  g.save();
  let h = age - 0.58,
    kick = h > 0 ? exp(-h * 9) * 8 : 0;
  g.translate(
    280 + 18 * x + kick * sin(h * 91),
    238 + 15 * y + kick * cos(h * 116),
  );
  let fall = clamp(scrollY / innerHeight);
  g.rotate(fall * 0.52);
  g.scale(
    1 + fall * 0.31 + 0.018 * pulse(t),
    1 + fall * 0.31 + 0.018 * pulse(t),
  );
  sink();
  g.restore();
  printInk();
}
function sync() {
  $("#motion").textContent = halt ? "Play motion" : "Pause motion";
  $("#pause").textContent = halt ? "Play" : "Pause";
}
$("#pause").onclick = () => {
  halt = !halt;
  sync();
};
$("#motion").onclick = $("#pause").onclick;
cv.onpointermove = (e) => {
  if (halt) return;
  let r = cv.getBoundingClientRect();
  X = ((e.clientX - r.left) / r.width) * 2 - 1;
  Y = ((e.clientY - r.top) / r.height) * 2 - 1;
};
cv.onpointerleave = () => (X = Y = 0);
$("#collapse").onclick = cv.onclick = () => {
  if (!halt && age < 0.7) return;
  age = halt ? (age < 3 ? 99 : 0.59) : 0;
  draw();
};
const frameInterval = 1000 / 30;
let nextRender = 0;
mobileQuery.addEventListener("change", (e) => {
  mobile = e.matches;
  prepareDisk();
  draw();
});
function loop(now) {
  requestAnimationFrame(loop);
  if (document.hidden) return;
  const dt = min(0.05, (now - last) * 0.001),
    render = !mobile || now + 1 >= nextRender;
  last = now;
  // Carry fractional frame time forward, but never replay missed frames.
  if (mobile && render) {
    if (now - nextRender >= frameInterval) nextRender = now;
    nextRender += frameInterval;
  }
  if (!halt) {
    let f = 1 - exp(-dt * 6);
    x += (X - x) * f;
    y += (Y - y) * f;
    t += dt;
    age += dt;
    if (visible && render) draw();
    if (wordVisible && render) bleed();
  }
  animateSections(dt, render);
  deliver(dt);
}
let rows = [],
  metric = 0,
  idx = 0;
const sel = $("#results select"),
  dots = $("#dots"),
  metrics = [...document.querySelectorAll("#results .tools button")],
  measurements = [...document.querySelectorAll("#measurements > div")],
  notes = [
    "Median of 15 launches per engine, in rotating order. Includes startup, excludes compilation.",
    "Unstripped native executables. CRuby runs the source file directly, so there’s no application binary to compare.",
    "Median peak resident memory across 15 launches per engine, including the runtime.",
  ];
async function loadBenchmarks() {
  const response = await fetch("native.csv?v=three-way");
  if (!response.ok) throw new Error("Benchmark data unavailable");
  const [header, ...lines] = (await response.text()).trim().split(/\r?\n/);
  const columns = header.split(",");
  rows = lines.map((line) => {
    const cells = line.split(",");
    const values = (suffix, engines) => engines.map((engine) => {
      const value = Number(cells[columns.indexOf(`${engine}_${suffix}`)]);
      if (!(value > 0 && Number.isFinite(value))) throw new Error("Invalid measurement");
      return value;
    });
    const all = ["hgb", "spinel", "ruby"];
    const data = [values("ms", all), values("bytes", all.slice(0, 2)), values("rss_bytes", all)];
    return {
      name: cells[0], data,
      ratios: data.map(([hgb, spinel, ruby = Infinity]) => min(spinel, ruby) / hgb),
    };
  });
  idx = rows.findIndex((r) => r.name === "bm_fib");
  rows.forEach(({name: n}, i) => {
    sel.add(new Option(n, i));
    let b = document.createElement("button");
    b.title = n;
    b.setAttribute("aria-label", n);
    b.onclick = () => choose(i);
    dots.append(b);
  });
  $("#results").hidden = false;
  choose(Math.max(0, idx));
}
function choose(i) {
  idx = i;
  sel.value = i;
  figures[2].dirty = true;
  if (!halt) figures[2].k = 0.8;
  const row = rows[i], values = row.data[metric], largest = max(...values);
  $("#benchmark-source").href =
    `https://github.com/matz/spinel/blob/955e161b4b8b7ddd0b366c81505caae6a6588631/benchmark/${row.name}.rb`;
  let wins = 0;
  rows.forEach((r, j) => {
    const win = r.ratios[metric] > 1;
    wins += win;
    dots.children[j].className = win ? "red" : "";
    dots.children[j].setAttribute("aria-current", i === j);
  });
  const best = ["shortest time", "smaller binary", "lowest peak memory"][metric];
  $("#legend").textContent = `Red: hgb had the ${best} on ${wins} of ${rows.length} programs.`;
  $("#measurement-note").textContent = notes[metric];
  measurements.forEach((group, j) => {
    group.hidden = j >= values.length;
    if (group.hidden) return;
    const value = values[j];
    group.querySelector(".end").textContent = metric === 0
      ? `${value.toFixed(3)} ms`
      : metric === 1 ? `${(value / 1024).toFixed(1)} KiB` : `${(value / 1048576).toFixed(2)} MiB`;
    group.querySelector(".track div").style.width = `${100 * value / largest}%`;
    if (j) {
      const ratio = (value / values[0]).toFixed(2);
      group.querySelector(".relative").textContent =
        `${ratio}× hgb ${["time", "size", "memory"][metric]}`;
    }
  });
}
metrics.forEach(
  (b, j) =>
    (b.onclick = () => {
      metric = j;
      metrics.forEach((v, k) => v.setAttribute("aria-pressed", k === j));
      choose(idx);
    }),
);
sel.onchange = () => choose(+sel.value);
document.querySelectorAll("[data-copy]").forEach((b) => {
  let label = b.textContent;
  b.onclick = async () => {
    let el = $("#" + b.dataset.copy);
    try {
      await navigator.clipboard.writeText(el.value ?? el.textContent);
      b.textContent = "Copied";
    } catch {
      if (el.select) el.select();
      else {
        let range = document.createRange();
        range.selectNodeContents(el);
        getSelection().removeAllRanges();
        getSelection().addRange(range);
      }
      b.textContent = "Selected · copy manually";
    }
    setTimeout(() => (b.textContent = label), 2200);
  };
});

// Render the four lower exhibits into a shared dither buffer
const stage = document.createElement("canvas"),
  sw = (stage.width = 448),
  sh = (stage.height = 262),
  ink = stage.getContext("2d", { willReadFrequently: true });
const tone = (v) => "rgb(" + floor(max(0, min(255, v))) + ",0,0)";
function stroke(points, c, w = 1) {
  ink.beginPath();
  for (let p of points) ink.lineTo(...p);
  ink.strokeStyle = tone(c);
  ink.lineWidth = w;
  ink.stroke();
}
function capsule(t, p, k) {
  ink.rotate(-0.44 + 0.24 * (p - 0.5) + 0.045 * sin(t));
  let split = 12 + 59 * (1 - ease(0.13, 0.75, p)) + k * 36,
    beat = t * 1.6 + p * 7;
  for (let j = 0; j < 1100; j++) {
    let u = rnd() * 2 - 1,
      a = rnd() * T + beat * 0.6,
      r = (16 + rnd() * 36) * (1 - 0.6 * abs(u));
    ink.fillStyle = tone(48 + rnd() * 151);
    ink.fillRect(u * (split + 40), cos(a) * r, 1.4, 1.4);
  }
  let blobs = [];
  for (let j = 0; j < 34; j++) {
    let a = j * 2.4 + beat * 0.63,
      u = sin(j * 3.31 + beat * 0.41),
      z = sin(a);
    blobs.push([z, u * (split + 18), cos(a) * 33, 18 + 9 * z, j]);
  }
  for (let [z, x, y, d, j] of blobs.sort((a, b) => a[0] - b[0])) {
    ink.save();
    ink.translate(x, y);
    ink.rotate(j + t * 0.9);
    ink.drawImage(
      cellFrame(floor(10 + 19 * abs(sin(t + j)))),
      -d / 2,
      -d / 2,
      d,
      d,
    );
    ink.restore();
  }
  for (let side of [-1, 1]) {
    ink.save();
    ink.scale(side, 1);
    ink.translate(split, 0);
    for (let j = -53; j <= 53; j++) {
      let u = j / 54,
        h = sqrt(1 - u * u),
        L = 61 + 54 * h;
      let v =
        (74 + 133 * h - 60 * u + 28 * sin(11 * u + t)) *
        (0.72 + 0.28 * cos(j * 0.15));
      stroke(
        [
          [0, j],
          [L, j],
        ],
        v,
        1.25,
      );
    }
    for (let j = 0; j < 61; j += 6) {
      ink.beginPath();
      ink.ellipse(j, 0, 13, 54, 0, -PI / 2, PI / 2);
      ink.lineWidth = 1.6;
      ink.strokeStyle = tone(45 + j);
      ink.stroke();
    }
    ink.beginPath();
    ink.ellipse(0, 0, 13, 54, 0, 0, T);
    ink.fillStyle = "#260000";
    ink.fill();
    ink.strokeStyle = "#fa0000";
    ink.lineWidth = 4;
    ink.stroke();
    ink.restore();
  }
}
function forge(t, p, k) {
  ink.rotate(-0.16);
  let twist = p * 9 + t * 1.5,
    throat = 120 * (p - 0.5) + k * 54;
  for (let j = 0; j < 52; j++) {
    let a = (j * T) / 52;
    ink.beginPath();
    for (let i = -230; i <= 230; i += 3) {
      let u = (i + 230) / 460,
        w = a + twist + u * 12,
        r =
          (69 + 14 * sin(5 * a + t)) * (1 - ease(throat - 88, throat + 60, i)) +
          6;
      let y = cos(w) * r + sin(i * 0.018 - t) * 8;
      ink.lineTo(i, y);
    }
    ink.lineWidth = 1.4;
    ink.strokeStyle = tone(96 + 67 * sin(a * 7 + t));
    ink.stroke();
  }
  for (let j = 0; j < 9; j++) {
    let x = throat + 10 * j - 32,
      r = 88 - 7 * j + 6 * sin(t * 3 - j * 0.51);
    ink.beginPath();
    ink.ellipse(x, 0, 16, r, 0, 0, T);
    ink.strokeStyle = tone(224 - 10 * j);
    ink.lineWidth = 3;
    ink.stroke();
  }
  for (let j = 0; j < 670; j++) {
    let u = (rnd() + t * 0.37 + p) % 1,
      a = rnd() * T,
      r = 7 + rnd() * u * 57;
    ink.fillStyle = tone(230 - u * 139);
    ink.fillRect(throat + 44 + u * 194, r * sin(a), 2 + u * 6, 1.8);
  }
}
function terrain(t, p, k) {
  if (!rows.length) return;
  let focus,
    phase = p * 6 + t * 0.75;
  ink.transform(1, -0.1, 0, 1, 0, 0);
  for (let j = 0; j < rows.length; j++) {
    let i = (j + idx + Math.ceil(rows.length / 2)) % rows.length,
      ratio = rows[i].ratios[metric];
    let base = -40 + j * 1.95,
      offset = sin(j * 0.21 + phase) * 45 + cos(i * 13) * 28;
    let amp = 17 + min(66, abs(Math.log2(ratio)) * 20) + k * 32,
      selected = i === idx;
    let path = new Path2D();
    for (let x = -202; x <= 202; x += 2) {
      let d = x - offset,
        y =
          base -
          exp((-d * d) / 3000) *
            amp *
            (0.75 + 0.25 * cos(0.14 * d + j * 0.39 + phase)) +
          sin(x * 0.07 + j * 0.3 + phase) * 2;
      path.lineTo(x + j * 0.4 - 15, y);
    }
    ink.strokeStyle = tone(selected ? 255 : ratio > 1 ? 187 : 83);
    ink.lineWidth = selected ? 4 : 1.65;
    ink.stroke(path);
    if (selected) focus = new Path2D(path);
    path.lineTo(240, 180);
    path.lineTo(-240, 180);
    ink.fillStyle = "#000";
    ink.fill(path);
  }
  ink.strokeStyle = "#ff0000";
  ink.lineWidth = 2.6;
  ink.stroke(focus);
}
function vessels(t, p, k) {
  let open = document.querySelectorAll("details[open]").length;
  ink.lineCap = "round";
  let pulse = (p * 1.1 + t * 0.22 + k * 0.2) % 1;
  function fork(x, y, a, len, w, level) {
    let pts = [[x, y]],
      d = level / 8;
    for (let j = 1; j <= 7; j++) {
      a += (rnd() - 0.5) * 0.42 + 0.024 * sin(t * 1.4 + level + j + p * 9);
      x += (len * cos(a)) / 7;
      y += (len * sin(a)) / 7;
      pts.push([x, y]);
    }
    let glow = exp(-(((d - pulse) * 7) ** 2)),
      width = w * (1 + glow * 0.58 + k * 0.26);
    stroke(pts, 134 + glow * 116, width);
    if (w > 3) stroke(pts, 45 + glow * 71, width * 0.38);
    if (level === 7) {
      ink.fillStyle = tone(115 + glow * 134);
      ink.fillRect(x - 1, y - 1, 2.4, 2.4);
      return;
    }
    for (let s of [-1, 1])
      fork(
        x,
        y,
        a + s * (0.22 + rnd() * 0.64 + 0.024 * open),
        len * (0.69 + rnd() * 0.12),
        w * 0.71,
        level + 1,
      );
  }
  ink.scale(1, 0.66);
  ink.rotate(0.14 * sin(t * 0.54) + p * 0.48);
  for (let j = 0; j < 7; j++)
    fork(0, 0, (j * T) / 7, 54 + 7 * sin(p * 5 + j), 14, 0);
  ink.drawImage(cellFrame(13), -23, -23, 46, 46);
}
let clock = 0,
  sectionTime = 0,
  prevY = scrollY,
  inertia = 0;
const figures = [...document.querySelectorAll("article canvas")].map(
  (el, i) => {
    let state = {
      el,
      ctx: el.getContext("2d"),
      render: [capsule, forge, terrain, vessels][i],
      p: null,
      k: 0,
      on: false,
      dirty: true,
    };
    el.addEventListener("click", () => {
      if (!halt) state.k = 1;
    });
    new IntersectionObserver(([e]) => {
      state.on = e.isIntersecting;
      state.dirty = true;
    }).observe(el);
    return state;
  },
);
document.querySelectorAll("details").forEach(
  (el) =>
    (el.ontoggle = () => {
      figures[3].dirty = true;
      if (!halt) figures[3].k = 0.82;
    }),
);
function exhibit(s) {
  seed = 83;
  ink.setTransform(1, 0, 0, 1, 0, 0);
  ink.fillStyle = "#000";
  ink.fillRect(0, 0, sw, sh);
  ink.save();
  ink.translate(sw / 2, sh / 2);
  let i = figures.indexOf(s),
    beat = pulse(t - 0.18 * (1 + i)),
    approach = exp(-(((s.p - 0.5) * 6) ** 2));
  let swell = 1 + 0.046 * beat + 0.064 * approach + 0.034 * inertia;
  ink.scale(swell, 1 + 0.065 * beat + 0.07 * approach);
  ink.rotate((s.p - 0.5) * 0.19);
  s.render(clock, s.p, s.k + inertia * 0.14 + 0.15 * beat * approach);
  ink.restore();
  let im = ink.getImageData(0, 0, sw, sh),
    v = im.data;
  for (let j = 0, i = 0; j < sw * sh; j++, i += 4) {
    let a = v[i],
      d = grain[j],
      red = a > d,
      hot = a > 209 + d * 0.18;
    v[i] = red ? 255 : 8;
    v[i + 1] = hot ? 80 + (a - 209) * 2 : red ? 32 : 5;
    v[i + 2] = hot ? 53 + (a - 209) : red ? 21 : 6;
  }
  s.ctx.putImageData(im, 0, 0);
}
function animateSections(dt, render) {
  let y = scrollY;
  if (!halt) {
    inertia += (min(1, abs(y - prevY) / 44) - inertia) * (1 - exp(-dt * 10));
    clock += dt * (1 + inertia * 3);
    sectionTime += dt;
  }
  prevY = y;
  if (!render && !halt) return;
  const elapsed = sectionTime;
  sectionTime = 0;
  for (let s of figures) {
    if (!s.on || (halt && !s.dirty)) continue;
    let r = s.el.getBoundingClientRect(),
      target = clamp((innerHeight - r.top) / (innerHeight + r.height));
    if (s.p === null) s.p = halt ? 0.5 : target;
    if (!halt) {
      s.p += (target - s.p) * (1 - exp(-elapsed * 9));
      s.k *= exp(-elapsed * 3.6);
    }
    exhibit(s);
    s.dirty = false;
  }
}

// Map the cell trajectory to the current responsive layout
const river = document.getElementById("river"),
  water = river.getContext("2d");
let path = [],
  lengthPx = 0,
  waypoints = [],
  dirty = true,
  lastScroll = -1,
  small = false,
  runner = 0,
  started = false;
const spriteCache = new Map();
function sprite(n, size) {
  let key = n + size * 100;
  if (spriteCache.has(key)) return spriteCache.get(key);
  let c = document.createElement("canvas");
  c.width = c.height = size;
  let b = c.getContext("2d");
  b.drawImage(cellFrame(n), 0, 0, size, size);
  let im = b.getImageData(0, 0, size, size),
    v = im.data;
  for (let i = 0; i < size * size; i++) {
    let a = v[4 * i],
      on = a > screen[(i % 4) + 4 * (((i / size) | 0) % 4)] * 15;
    v[4 * i] = on ? 255 : 14;
    v[4 * i + 1] = on ? (a > 203 ? 91 : 37) : 4;
    v[4 * i + 2] = on ? 23 : 5;
  }
  b.putImageData(im, 0, 0);
  spriteCache.set(key, c);
  return c;
}
function sizeRiver() {
  const w = document.documentElement.clientWidth;
  small = w <= 800;
  const unit = small ? 1.5 : 2,
    width = Math.ceil(w / unit),
    height = Math.ceil(innerHeight / unit);
  if (river.width !== width) river.width = width;
  if (river.height !== height) river.height = height;
  water.setTransform(1 / unit, 0, 0, 1 / unit, 0, 0);
  water.imageSmoothingEnabled = false;
}
function shape() {
  dirty = false;
  const w = document.documentElement.clientWidth;
  path = [];
  waypoints = [];
  lengthPx = 0;
  function add(a, b, size) {
    let prev = path[path.length - 1];
    if (prev) lengthPx += hypot(a - prev.x, b - prev.y);
    path.push({ x: a, y: b, d: lengthPx, size });
  }
  let rect = cv.getBoundingClientRect(),
    cx = rect.left + rect.width / 2,
    cy = rect.top + scrollY + rect.height / 2;
  let rail = small ? 17 : max(24, w * 0.024),
    left = rail,
    right = w - rail;
  let heroBottom = $("main").getBoundingClientRect().bottom + scrollY;
  add(cx, cy, 0);
  function curve(x1, y1, x2, y2, x3, y3, size) {
    let a = path[path.length - 1];
    for (let i = 1; i <= 90; i++) {
      let u = i / 90,
        v = 1 - u;
      add(
        a.x * v * v * v +
          3 * x1 * u * v * v +
          3 * x2 * u * u * v +
          x3 * u * u * u,
        a.y * v * v * v +
          3 * y1 * u * v * v +
          3 * y2 * u * u * v +
          y3 * u * u * u,
        a.size + (size - a.size) * smooth(u),
      );
    }
  }
  let start = small ? right : w * 0.56;
  curve(
    cx + rect.width * 0.13,
    cy + rect.height * 0.23,
    start,
    cy + rect.height * 0.17,
    start,
    small ? cy + rect.height * 0.33 : heroBottom - 90,
    small ? 0.36 : 0.86,
  );
  waypoints.push([cy, 0]);
  for (let i = 0; i < 4; i++) {
    let r = figures[i].el.getBoundingClientRect(),
      article = figures[i].el.closest("article").getBoundingClientRect();
    let top = article.top + scrollY,
      ax = r.left + r.width * 0.5,
      ay = r.top + scrollY + r.height * 0.5,
      side = i % 2 ? right : left,
      dir = i % 2 ? -1 : 1,
      prev = path[path.length - 1],
      span = small ? 54 : min(95, w * 0.068),
      h = r.height * 0.48;
    if (top - span > prev.y)
      curve(
        prev.x,
        prev.y + 20,
        prev.x,
        top - span - 20,
        prev.x,
        top - span,
        small ? 0.34 : 0.54,
      );
    prev = path[path.length - 1];
    let before = lengthPx;
    curve(
      prev.x,
      top + span * 0.48,
      side,
      top - span * 0.48,
      side,
      top + span,
      small ? 0.4 : 0.65,
    );
    let after = lengthPx;
    waypoints.push(
      [top - span, before],
      [top, (before + after) / 2],
      [top + span, after],
    );
    let entrance = ay - h;
    curve(
      side,
      top + span + 20,
      side,
      entrance - 20,
      side,
      entrance,
      small ? 0.34 : 0.65,
    );
    curve(
      side,
      ay - h * 0.4,
      ax - dir * r.width * 0.12,
      ay - h * 0.6,
      ax,
      ay,
      1.15,
    );
    waypoints.push([ay, lengthPx]);
    curve(
      ax + dir * r.width * 0.12,
      ay + h * 0.6,
      side,
      ay + h * 0.29,
      side,
      ay + h,
      small ? 0.36 : 0.58,
    );
  }
  let end = $("footer").getBoundingClientRect().top + scrollY;
  curve(right, end - 60, w * 0.62, end - 38, w * 0.49, end - 32, 0);
  waypoints.push([end, lengthPx]);
}
function locate(d) {
  let l = 0,
    h = path.length - 1;
  while (h - l > 1) {
    let mid = (l + h) >> 1;
    if (path[mid].d < d) l = mid;
    else h = mid;
  }
  let a = path[l],
    b = path[h],
    f = clamp((d - a.d) / max(0.01, b.d - a.d)),
    dx = b.x - a.x,
    dy = b.y - a.y,
    mag = max(0.1, hypot(dx, dy));
  return {
    x: a.x + dx * f,
    y: a.y + dy * f - scrollY,
    nx: -dy / mag,
    ny: dx / mag,
    s: a.size + (b.size - a.size) * f,
  };
}
function follow(y) {
  let j = 1;
  while (j < waypoints.length - 1 && waypoints[j][0] < y) j++;
  let [a, b] = waypoints[j - 1],
    [c, d] = waypoints[j];
  return b + (d - b) * clamp((y - a) / (c - a));
}
// Mobile browser chrome changes viewport height without moving the landmarks.
new ResizeObserver(() => {
  sizeRiver();
  dirty = true;
}).observe(document.body);
addEventListener("resize", sizeRiver);
document
  .querySelectorAll("details")
  .forEach((el) => el.addEventListener("toggle", () => (dirty = true)));

// Sample the letter contours to anchor the droplets
const word = $("h1 em"),
  drops = $("#drops"),
  dc = drops.getContext("2d");
let roots = [],
  wordVisible = true,
  font = 0,
  base = 0;
new IntersectionObserver(([e]) => (wordVisible = e.isIntersecting)).observe(word);
function lettering() {
  base = document.getElementById("baseline").offsetTop;
  font = parseFloat(getComputedStyle(word).fontSize);
  let w = (drops.width = Math.ceil(word.offsetWidth)),
    h = (drops.height = Math.ceil(font * 1.6));
  dc.font = "italic " + font + "px f";
  dc.letterSpacing = -0.055 * font + "px";
  dc.textBaseline = "alphabetic";
  dc.fillText("Drip Blood.", 0, font);
  let pixels = dc.getImageData(0, 0, w, h).data;
  roots = [0.12, 0.32, 0.52, 0.7, 0.92].map((u, i) => {
    let best = 0,
      X = 0;
    for (let x = floor(w * (u - 0.05)); x < w * (u + 0.05); x++)
      for (let y = floor(font * 1.35); y > best; y--)
        if (pixels[4 * (y * w + x) + 3] > 200) {
          best = y;
          X = x;
          break;
        }
    return [X, best - font, i];
  });
  dc.clearRect(0, 0, w, h);
}
document.fonts.ready.then(lettering);
new ResizeObserver(lettering).observe(word);
function pulse(z) {
  let u = ((z % 1.54) + 1.54) % 1.54;
  return (
    exp(-(((u - 0.24) / 0.088) ** 2)) + 0.47 * exp(-(((u - 0.48) / 0.12) ** 2))
  );
}
function bleed() {
  dc.clearRect(0, 0, drops.width, drops.height);
  dc.fillStyle = "#ff392b";
  for (let [x, b, i] of roots) {
    let u = life(i),
      r = font * 0.029,
      L = dropLength(i, font);
    if (u > 2.28) continue;
    let h = L * (smooth(u / 2) - ease(2, 2.28, u));
    dc.save();
    dc.translate(x, b + base);
    dc.beginPath();
    dc.moveTo(-1.8 * r, -r);
    dc.quadraticCurveTo(0, 0, -0.42 * r, h);
    dc.lineTo(0.42 * r, h);
    dc.quadraticCurveTo(0, 0, 1.8 * r, -r);
    dc.fill();
    if (u < 2) {
      dc.beginPath();
      dc.ellipse(0, h, r * (0.41 + u * 0.45), r * (0.7 + u * 0.6), 0, 0, T);
      dc.fill();
    }
    dc.restore();
  }
}
function life(i) {
  return (t + [2.68, 8.9, 1.52, 5.7, 3.99][i]) % 9.24;
}
function dropLength(i, f) {
  return f * (0.045 + 0.087 * sin(i + 1) ** 2);
}
function deliver(dt) {
  if (halt) {
    if (started) {
      water.clearRect(0, 0, innerWidth, innerHeight);
      started = false;
    }
    return;
  }
  if (dirty) shape();
  let y0 = scrollY,
    target = follow(y0 + innerHeight * 0.5);
  if (!started || abs(y0 - lastScroll) > innerHeight * 0.55) runner = target;
  runner += (target - runner) * (1 - exp(-dt * 9));
  lastScroll = y0;
  started = true;
  water.clearRect(0, 0, innerWidth, innerHeight);
  let rect = cv.getBoundingClientRect(),
    label = word.getBoundingClientRect();
  let scale = rect.width / W,
    fall = clamp(y0 / innerHeight),
    pull = ease(0, 0.59, age) - ease(0.6, 1.52, age),
    hit = ease(0.57, 0.67, age) - ease(0.67, 1.35, age);
  let cx = rect.left + rect.width * 0.5 + 18 * x * scale,
    cy = rect.top + rect.height * 0.5 + 15 * y * scale;
  let R =
    (73 + 4 * sin(3 * t) - 48 * pull + 31 * hit) * scale * (1 + 0.31 * fall);
  for (let [X, b, i] of roots) {
    let u = life(i),
      m = ease(0.065 + i * 0.021, 0.64 + i * 0.04, fall);
    let fromX = label.left + X,
      fromY = label.top + base + b + dropLength(i, font);
    let theta = small ? 1.02 : 2.67;
    let a = theta - (u - 3.34) * 1.62 - pull * 1.1;
    let radius =
      R *
      (1.03 + 0.37 * ease(3.34, 5, u) + 0.17 * sin(2 * (u - 3.34))) *
      (1 - 0.48 * ease(8.35, 9.24, u));
    let ox = cx + cos(a) * radius,
      oy = cy + sin(a) * radius * 0.98;
    let endX = cx + cos(theta) * R * 1.03,
      endY = cy + sin(theta) * R * 1.01;
    function point(v) {
      let q = clamp((v - 2) / 1.34),
        s = q * q * 0.72 + q * 0.28,
        r = 1 - s;
      let x1 = fromX + font * 0.025,
        y1 = fromY + font * 0.34;
      let x2 = small ? innerWidth * 0.985 : endX - R * 0.45,
        y2 = small ? fromY + font * 0.31 : fromY + font * 0.23;
      if (small) {
        let edge = document.documentElement.clientWidth * 0.959;
        if (q < 0.53) {
          let g = q / 0.53;
          return [
            fromX + (edge - fromX) * smooth(g),
            fromY + font * 0.23 * sin(g * PI),
          ];
        }
        let h = (q - 0.53) / 0.47;
        return [
          edge + (endX - edge) * h ** 4,
          fromY + (endY - fromY) * smooth(h),
        ];
      }
      return [
        r ** 3 * fromX +
          3 * r * r * s * x1 +
          3 * r * s * s * x2 +
          s ** 3 * endX,
        r ** 3 * fromY +
          3 * r * r * s * y1 +
          3 * r * s * s * y2 +
          s ** 3 * endY,
      ];
    }
    let q = point(u),
      f = ease(3.28, 3.63, u);
    if (u < 3.34) {
      ox = q[0];
      oy = q[1];
    }
    let dist =
      runner +
      (i - 2) * (small ? 52 : 107) +
      23 * sin(t * 1.45 + i * 2) +
      pulse(t - i * 0.12) * 7;
    let p = locate(dist),
      sweep = abs(p.ny),
      o = p.s * (small ? 6 : 15) * sin(t * 1.7 + i * 3);
    let tx = p.x + p.nx * o,
      ty = p.y + p.ny * o;
    let phase = m;
    // Keep cells in orbit through the handoff, even when a new drop starts.
    let birth = ease(3.25, 3.8, u) * (1 - ease(8.45, 9.2, u));
    let carry = phase > 0 ? (1 - birth) * ease(0, 0.18, phase) : 0;
    ox += carry * (cx + R * 1.12 * cos(t + i * 2.4) - ox);
    oy += carry * (cy + R * 1.12 * sin(t + i * 2.4) - oy);
    if (u >= 2 && u < 3.63 && m < 1) {
      water.save();
      for (let j = 11; j >= 0; j--) {
        let v = u - j * 0.011;
        if (v < 2) continue;
        let [sx, sy] = point(v),
          r = font * (0.035 + 0.025 * ease(2, 3.3, v)) * (1 - j / 13);
        water.globalAlpha = (1 - f) * (1 - m) * (1 - j / 13);
        water.fillStyle = j ? "#e41b14" : "#ff392b";
        water.beginPath();
        water.arc(sx, sy, r, 0, T);
        water.fill();
      }
      water.restore();
    }
    let alpha = birth;
    let travelAlpha =
      (0.23 + 0.42 * sweep + 0.17 * inertia) *
      ease(-40, 16, dist) *
      ease(lengthPx, lengthPx - 45, dist);
    let vis = alpha * (1 - phase) + phase * travelAlpha;
    if (vis < 0.01) continue;
    let size =
      (11 + scale * (11 + i * 2.4)) *
        (0.33 + 0.67 * max(birth, carry)) *
        (1 - m) +
      m * (small ? 14 : 21) * (1 + 0.32 * sin(i * 8)) * (0.65 + 0.46 * sweep);
    water.save();
    water.globalAlpha = clamp(vis);
    water.translate(ox * (1 - m) + tx * m, oy * (1 - m) + ty * m);
    water.rotate(t * 0.94 + i * 1.5);
    water.drawImage(
      sprite(Math.round(abs(sin(t * 0.88 + i * 2)) * 32), 24),
      -size / 2,
      -size / 2,
      size,
      size,
    );
    water.restore();
  }
}
loadBenchmarks().catch(() => {
  $("#benchmarks canvas").hidden = true;
});
sync();
prepareDisk();
draw();
sizeRiver();
requestAnimationFrame(loop);

const modes = document.querySelectorAll("#modes [data-report]");
async function showProject(mode) {
  modes.forEach((button) => button.setAttribute("aria-pressed", button === mode));
  const output = $("#project-result");
  $("#project-cmd").textContent = "hgb run . --proof" +
    (mode.dataset.report === "all" ? "" : ` --${mode.dataset.report}`);
  output.textContent = "Loading the stock report…";
  try {
    const response = await fetch(`wasm/stock-${mode.dataset.report}.txt`);
    if (!response.ok) throw new Error(response.status);
    const text = await response.text();
    if (mode.matches('[aria-pressed="true"]')) output.textContent = text;
  } catch {
    if (mode.matches('[aria-pressed="true"]')) {
      output.textContent = "Report unavailable. Run the command in your project to see its paths.";
    }
  }
}
modes.forEach((button) => { button.onclick = () => showProject(button); });
showProject(modes[0]);

const viewer = $("#viewer");
const fibInput = $("#fib-input");
fibInput.oninput = () => {
  const n = Number(fibInput.value);
  let a = 0, b = 1;
  for (let i = 0; i < n; i++) [a, b] = [b, a + b];
  const lookup = n < 2 ? "return n" : `SERIES_0[${n - 2}]`;
  $("#fib-index").textContent = `fib(${n}) → ${lookup} → ${a}`;
};
fibInput.oninput();
const panels = Array.from(viewer.querySelector(".switcher").children);
const tour = $("#tour");
let step = 0,
  timer;
function stopTour() {
  clearInterval(timer);
  timer = null;
  tour.textContent = "Play tour";
}
function showStage(i) {
  step = i;
  panels.forEach((panel, j) => {
    panel.hidden = j !== i;
    $("#stages").children[j].setAttribute("aria-pressed", i === j);
  });
}
panels.forEach((panel, i) => {
  const button = document.createElement("button");
  button.textContent = panel.querySelector("h3").textContent;
  button.onclick = () => {
    stopTour();
    showStage(i);
  };
  $("#stages").append(button);
});
showStage(0);
tour.hidden = false;
fibInput.addEventListener("input", stopTour);
tour.onclick = () => {
  if (timer) return stopTour();
  showStage(0);
  tour.textContent = "Stop tour";
  timer = setInterval(() => {
    if (step === panels.length - 1) stopTour();
    else showStage(step + 1);
  }, 4000);
};
new IntersectionObserver(([entry]) => {
  if (!entry.isIntersecting) stopTour();
}).observe(viewer);
if (location.hash === "#speed") location.replace("#benchmarks");
