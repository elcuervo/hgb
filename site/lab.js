const $ = (selector) => document.querySelector(selector);

// Each console owns its interpreter until reset. Proofs always start fresh.
function tool(mode, receive) {
  let worker, timeout;
  function stop() {
    clearTimeout(timeout);
    worker?.terminate();
    worker = null;
  }
  function finish(result) {
    clearTimeout(timeout);
    timeout = null;
    if (result.done || result.error) stop();
    receive(result);
  }
  function send(source) {
    if (!worker) {
      worker = new Worker("blood-worker.js?v=3");
      worker.onmessage = ({ data }) => finish(data);
      worker.onerror = () => finish({ error: "The browser worker could not start." });
    }
    timeout = setTimeout(() => finish({ error: "Stopped after 8 seconds." }), 8000);
    worker.postMessage({ mode, source });
  }
  return { send, stop, cancel() { if (timeout) stop(); } };
}

const source = $("#source"), run = $("#run-hirb"), session = $("#session"), log = $("#transcript");
let fresh = true;
const hirb = tool("h", ({ text, done, error }) => {
  run.disabled = false;
  source.readOnly = false;
  if (error) {
    session.textContent = `${error} Session ended.`;
    fresh = true;
    return;
  }
  log.textContent = ((fresh ? "" : log.textContent) + text).slice(-65536);
  log.scrollTop = log.scrollHeight;
  fresh = done;
  source.value = "";
  source.focus({ preventScroll: true });
  session.textContent = done ? "Session ended. Run to start again." : "Ctrl / Cmd + Enter";
});
run.onclick = () => {
  run.disabled = source.readOnly = true;
  session.textContent = "Running…";
  hirb.send(source.value);
};
$("#reset").onclick = () => {
  hirb.stop();
  run.disabled = source.readOnly = false;
  fresh = true;
  log.textContent = "hirb> ";
  session.textContent = "Session reset.";
  source.focus({ preventScroll: true });
};

const editor = $("#proof-source"), check = $("#check-proof"), tree = $("#scenario-tree");
const state = $("#proof-state"), verdict = $("#verdict");
const cases = [...document.querySelectorAll(".cases button")];
const presets = [...document.querySelectorAll(".presets button")];
const quantity = $("#quantity input"), report = $("#report");
const examples = [
  {
    file: "release.rb",
    question: "Publishing requires review and a signature. The happy path passes. Can a reviewed but unsigned build ship?",
    ruby: step => `def release(reviewed, signed)
  return "draft" unless reviewed
  if ${["reviewed || signed", "reviewed && signed", "signed"][step]}
    "publish"
  else
    "hold"
  end
end
puts release(true, false)`,
    line: 3,
    labels: { 2: ["", '"draft"'], 3: ['"publish"', '"hold"'] },
    operand: "signed",
    lessons: [
      'Line 2 filters out every unreviewed build. On line 3, reviewed is already truthy, so || never reads signed. release(true, false) returns "publish" instead of "hold".',
      'With &&, every reviewed build reaches the signature check. The impossible skip is harmless now: the first guard already guarantees review.',
      'Drop the redundant review check. release(true, false) now returns "hold". Test (false, true) for "draft" and (true, true) for "publish".',
    ],
  },
  {
    file: "retry.rb",
    question: "A worker has 900 ms left and needs 250 ms for another attempt. Why does it abandon every retryable job?",
    ruby: step => `def retry_job(transient, busy)
  return "discard" unless transient
  if ${step ? "900" : "900 / 1000 * 1000"} >= 250
    busy ? "queue" : "retry"
  else
    "timeout"
  end
end
puts retry_job(true, false)`,
    line: 3,
    labels: {
      2: ["", '"discard"'],
      3: ["", '"timeout"'],
      4: ['"queue"', '"retry"'],
    },
    lessons: [
      'Converting 900 ms to whole seconds loses the remainder. Multiplying back gives 0 ms. Blood folds the test to 0 >= 250, so neither queueing nor retrying is reachable.',
      'Compare milliseconds directly. The timeout is impossible for this budget, but the queue decision is live again. Change 900 to 249 to check the boundary.',
    ],
  },
  {
    file: "cache.rb",
    question: "The cache uses −1 for a miss and 0 for the first slot. A refresh bypasses the cache. Can an ordinary miss trigger a rebuild?",
    ruby: step => `def lookup(matches, refresh)
  return "bypass" if refresh
  slot = -1
  if matches > 0
    slot = 0
  end
  if slot${step ? " >= 0" : ""}
    "serve"
  else
    "rebuild"
  end
end
puts lookup(0, false)`,
    line: 7,
    labels: {
      2: ['"bypass"', ""],
      4: ["slot = 0", "slot = -1"],
      7: ['"serve"', '"rebuild"'],
    },
    lessons: [
      'Both assignments reach line 7. Ruby treats −1 and 0 as truthy, so lookup(0, false) tries to serve a missing entry. A hit-only test never exercises the sentinel.',
      'Check the slot range, not its truthiness. A miss now returns "rebuild" and slot 0 still returns "serve". The model allows both outcomes; test both values.',
    ],
  },
  {
    file: "stock.rb",
    question: "Four items are reserved. Can we ship another? Move the stock slider, then compare the two checks.",
    ruby: (step, n) => `def availability
  if ${n} - 4${step ? " > 0" : ""}
    "ship"
  else
    "restock"
  end
end
puts availability()`,
    stock: true,
    labels: { 2: ['"ship"', '"restock"'] },
    lessons: [
      "In Ruby, even zero and negative numbers are truthy. The restock branch can never run.",
      "Compare the remaining stock with zero. With four items or fewer, the store now asks for a restock.",
    ],
  },
  {
    file: "price.rb",
    question: "Ruby prints 21 for price(3) in all three versions. What could price(0) return?",
    ruby: (step) => `#: (Integer) -> Integer
def price(n)
  if ${step ? "n > 0" : "2 * 3 < 7"}
    n * 7
  else
    ${step === 2 ? "0" : '"free"'}
  end
end
puts price(3)`,
    labels: { 3: ["n * 7", '"free"'] },
    fixed: { 3: ["n * 7", "0"] },
    lessons: [
      "No input reaches the string. hgb still checks it against the promised Integer return type.",
      'Now price(0) returns "free". A test of price(3) still misses the type error.',
      "Now price(0) returns 0. Both branches satisfy the method’s contract.",
    ],
  },
  {
    file: "discount.rb",
    question: "A missing amount and a zero amount should get different discounts. Why does the second return never run?",
    ruby: (step) => `def discount(n)
  return 0 if n.nil?
  return 1 if ${step ? "n == 0" : "n.nil?"}
  2
end
puts discount(0)`,
    line: 3,
    labels: { 2: ["return 0", ""], 3: ["return 1", "return 2"] },
    lessons: [
      "Line 2 already returned for nil. At line 3, testing for nil again can’t succeed.",
      "The second guard now checks for zero. The model allows both outcomes.",
    ],
  },
  {
    file: "shipping.rb",
    question: "A customer asks for express shipping. Can the express branch ever run?",
    ruby: (step) => `if ARGV.length > 0${step ? "" : " && false"}
  puts "express"
else
  puts "standard"
end`,
    kind: "if",
    labels: { 1: ['"express"', '"standard"'] },
    operand: "false",
    lessons: [
      "Even with a command-line argument, the disabled flag makes the whole condition false.",
      "Without the flag, shipping depends on whether an argument was supplied.",
    ],
  },
];
let current = examples[0], version = 0;
function selectVersion(step) {
  version = step;
  $("#quantity output").textContent = quantity.value;
  editor.value = current.ruby(step, quantity.value);
  editor.rows = Math.max(9, editor.value.split("\n").length);
  editor.scrollTop = editor.scrollLeft = 0;
  presets.forEach((button, i) => {
    button.hidden = i === 1 && current.lessons.length === 2;
    button.setAttribute("aria-pressed", (i === 2 ? current.lessons.length - 1 : i) === step && !button.hidden);
  });
  runProof();
}
function selectCase(example) {
  current = example;
  cases.forEach((button, i) => button.setAttribute("aria-pressed", examples[i] === example));
  $("#quantity").hidden = !example.stock;
  $("#question").textContent = example.question;
  $("#filename").textContent = example.file;
  $("#proof-command").textContent = `hgb --proof ${example.file}`;
  selectVersion(0);
}

// The compiler's lexer uses byte offsets; JS string indices would split UTF-8.
const overlay = $("#highlight");
function highlight(spans) {
  const bytes = new TextEncoder().encode(editor.value);
  const decode = new TextDecoder();
  const fragment = document.createDocumentFragment();
  const tones = ["name", "keyword", "literal", "operator"];
  let at = 0;
  for (let i = 0; i < spans.length; i += 3) {
    const start = spans[i], end = spans[i + 1];
    if (start > at) fragment.append(decode.decode(bytes.subarray(at, start)));
    const token = document.createElement("span");
    token.dataset.start = start;
    token.className = tones[spans[i + 2]];
    token.textContent = decode.decode(bytes.subarray(start, end));
    fragment.append(token);
    at = end;
  }
  fragment.append(decode.decode(bytes.subarray(at)), "\n");
  overlay.replaceChildren(fragment);
  editor.classList.add("highlighted");
  syncScroll();
}
function selectDecision(decision, button) {
  const { line, offset, reason } = decision;
  tree.querySelector('[aria-pressed="true"]')?.setAttribute("aria-pressed", false);
  button.setAttribute("aria-pressed", true);
  overlay.querySelector(".decision")?.classList.remove("decision");
  const token = overlay.querySelector(`[data-start="${offset}"]`);
  token?.classList.add("decision");
  editor.parentElement.style.setProperty("--decision-line", line - 1);
  const height = parseFloat(getComputedStyle(editor).lineHeight);
  if ((line - 1) * height < editor.scrollTop || line * height > editor.scrollTop + editor.clientHeight) {
    editor.scrollTop = Math.max(0, (line - 2) * height);
  }
  if (token && (token.offsetLeft < editor.scrollLeft || token.offsetLeft + token.offsetWidth > editor.scrollLeft + editor.clientWidth)) {
    editor.scrollLeft = Math.max(0, token.offsetLeft - editor.clientWidth / 2);
  }
  state.textContent = `L${line} · ${reason === "unknown test" ? "Both outcomes are possible." : reason}`;
}

// Choose one parent per decision, preferring a possible route. A shared
// continuation or a loop links back to its row instead of duplicating paths.
function drawTree(decisions) {
  const lines = editor.value.split("\n");
  const roots = decisions.filter(d => d.entry);
  const rows = new Map();
  const parent = new Map(roots.map(d => [d.id, null]));
  const byId = new Map(decisions.map(d => [d.id, d]));
  const queue = [...roots], deferred = [];
  function attach(arm) {
    if (!arm.next || parent.has(arm.next)) return;
    parent.set(arm.next, arm);
    queue.push(byId.get(arm.next));
  }
  for (const d of queue) {
    for (const arm of [d.yes, d.no]) {
      if (arm.possible) attach(arm);
      else deferred.push(arm);
    }
  }
  // Excluded arms can themselves contain arbitrarily many decisions.
  // Code after an unconditional exit has no incoming edge at all.
  let at = queue.length;
  for (const arm of deferred) attach(arm);
  for (const candidate of decisions) {
    if (!parent.has(candidate.id)) {
      parent.set(candidate.id, null);
      queue.push(candidate);
    }
    while (at < queue.length) {
      const { yes, no } = queue[at++];
      attach(yes);
      attach(no);
    }
  }

  const guided = version !== null;
  const outcomes = guided ? (version === 2 && current.fixed ? current.fixed : current.labels) : {};
  const focus = guided && queue.find(d =>
    (!current.line || current.line === d.line) && (!current.kind || current.kind === d.kind));
  const active = focus || decisions.find(d => !d.yes.possible || !d.no.possible) || roots[0];
  const fragment = document.createDocumentFragment();
  const tag = (name, text) => {
    const node = document.createElement(name);
    node.textContent = text;
    return node;
  };
  for (const d of decisions) {
    const button = tag("button", lines[d.line - 1].trim());
    button.prepend(tag("span", `L${d.line} · ${d.kind}`));
    button.setAttribute("aria-pressed", false);
    button.onclick = () => selectDecision(d, button);
    rows.set(d.id, button);
  }
  for (const d of queue) {
    const container = parent.get(d.id);
    const branch = container ? container.container : fragment;
    if (!container) branch.append(tag("strong", d.entry ? d.scope : `${d.scope} · unreachable`));
    const list = document.createElement("ul");
    branch.append(rows.get(d.id), list);
    const logical = d.kind === "&&" || d.kind === "||";
    const labels = outcomes[d.line];
    [d.yes, d.no].forEach((arm, index) => {
      const item = document.createElement("li");
      item.classList.toggle("impossible", !arm.possible);
      const row = document.createElement("div");
      const verb = arm.label === "rhs" ? "evaluate" : arm.label;
      row.append(tag("span", verb));
      const label = logical ? guided && current.operand : labels?.[index];
      if (label) row.append(tag("code", label));
      if (arm.next && parent.get(arm.next) !== arm && arm.possible) {
        const next = byId.get(arm.next);
        const link = tag("button", `→ L${next.line} ${next.kind}`);
        link.onclick = () => {
          rows.get(next.id).focus();
          rows.get(next.id).click();
        };
        row.append(link);
      } else if (!arm.next && !label && arm.label !== "exit") {
        row.append(tag("code", "end"));
      }
      row.append(tag("b", arm.possible ? "possible" : "impossible"));
      item.append(row);
      list.append(item);
      arm.container = item;
    });
  }
  tree.replaceChildren(fragment);
  tree.hidden = false;
  selectDecision(active, rows.get(active.id));
  $("#lesson").textContent = guided ? current.lessons[version] : "";
}

const proof = tool("p", ({ proof: text, spans, decisions, error }) => {
  check.disabled = false;
  $("#path-count").textContent = "Blood verify";
  if (error) {
    state.textContent = `${error} Try hgb --proof ${current.file} locally.`;
    return;
  }
  highlight(spans);
  report.hidden = false;
  report.querySelector("pre").textContent = text;
  const [paths, types] = text.split("\n\nType check ", 2);
  if (decisions.length) {
    const excluded = decisions.reduce((n, d) => n + !d.yes.possible + !d.no.possible, 0);
    $("#path-count").textContent = `${excluded} of ${2 * decisions.length} outcomes impossible`;
    drawTree(decisions);
  } else {
    state.textContent = paths.split("\n")[0];
  }
  const diagnostic = (types || paths).match(/^(\d+):(\d+): (.+)$/m);
  if (diagnostic) {
    const [, line, column, message] = diagnostic;
    editor.parentElement.style.setProperty("--error-line", Number(line) - 1);
    verdict.textContent = `${types ? "Type error" : "Source error"} at ${line}:${column}\n${message}`;
  } else {
    verdict.textContent = types?.startsWith("passed.") ? "Type check passed." : "Type check unavailable.";
  }
  verdict.classList.toggle("failure", !!diagnostic);
  verdict.hidden = false;
});
function invalidate() {
  proof.cancel();
  check.disabled = false;
  tree.hidden = report.hidden = verdict.hidden = true;
  tree.replaceChildren();
  editor.parentElement.style.removeProperty("--error-line");
  editor.parentElement.style.removeProperty("--decision-line");
  editor.classList.remove("highlighted");
  overlay.replaceChildren();
  $("#path-count").textContent = "Blood verify";
  $("#lesson").textContent = "";
  state.textContent = "Check the edited source to see its paths.";
  $("#numbers").textContent = editor.value.split("\n").map((_, i) => i + 1).join("\n");
  syncScroll();
}
function syncScroll() {
  $("#numbers").scrollTop = overlay.scrollTop = editor.scrollTop;
  overlay.scrollLeft = editor.scrollLeft;
}
function runProof() {
  invalidate();
  check.disabled = true;
  state.textContent = "Checking paths and types…";
  proof.send(editor.value);
}
editor.oninput = () => {
  version = null;
  presets.forEach(button => button.setAttribute("aria-pressed", false));
  $("#quantity").hidden = true;
  invalidate();
};
editor.onscroll = syncScroll;
check.onclick = runProof;
quantity.oninput = () => selectVersion(version);
presets.forEach((button, i) => {
  button.onclick = () => {
    $("#quantity").hidden = !current.stock;
    selectVersion(i === 2 ? current.lessons.length - 1 : i);
  };
});
cases.forEach((button, i) => { button.onclick = () => selectCase(examples[i]); });
for (const [field, action] of [[source, run], [editor, check]]) {
  field.onkeydown = (event) => {
    if ((event.ctrlKey || event.metaKey) && event.key === "Enter") {
      event.preventDefault();
      action.click();
    }
  };
}
const lazyCheck = new IntersectionObserver(([entry]) => {
  if (!entry.isIntersecting) return;
  lazyCheck.disconnect();
  if (!editor.value && version !== null) selectCase(current);
});
lazyCheck.observe($("#proof"));
