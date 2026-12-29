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
      worker = new Worker("blood-worker.js?v=2");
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

const editor = $("#proof-source"), check = $("#check-proof"), site = $("#site");
const state = $("#proof-state"), verdict = $("#verdict"), fork = $("#fork");
const cases = [...document.querySelectorAll(".cases button")];
const presets = [...document.querySelectorAll(".presets button")];
const quantity = $("#quantity input"), report = $("#report");
const examples = [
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
    arms: ['"ship"', '"restock"'],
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
    arms: ["n * 7", '"free"'],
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
    arms: ["return 1", "continue"],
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
    arms: ['"express"', '"standard"'],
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
  $("#quantity").hidden = example !== examples[0];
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
function displayBranch(branch) {
  const [, line, column, , left, yes, right, no, reason] = branch;
  const lines = editor.value.split("\n");
  const code = lines[line - 1];
  const before = lines.slice(0, line - 1).join("\n");
  const start = line === "1" ? 0 : new TextEncoder().encode(before).length + 1;
  overlay.querySelector(".decision")?.classList.remove("decision");
  overlay.querySelector(`[data-start="${start + Number(column) - 1}"]`)?.classList.add("decision");
  editor.parentElement.style.setProperty("--decision-line", Number(line) - 1);
  const height = parseFloat(getComputedStyle(editor).lineHeight);
  if ((line - 1) * height < editor.scrollTop || line * height > editor.scrollTop + editor.clientHeight) {
    editor.scrollTop = Math.max(0, (line - 2) * height);
  }
  $("#condition").textContent = `L${line}  ${code.trim()}`;
  state.textContent = reason === "unknown test" ? "The condition depends on the input." : reason;
  const guided = version !== null && (!current.line || current.line === +line) &&
    (!current.kind || current.kind === branch[3]);
  $("#lesson").textContent = guided ? current.lessons[version] : "";
  [yes, no].forEach((status, i) => {
    const arm = $(".arms").children[i];
    arm.querySelector("span").textContent = i ? right : left;
    arm.querySelector("strong").textContent = status;
    arm.querySelector("code").textContent = !guided ? "" :
      (current.file === "price.rb" && i && version === 2 ? "0" : current.arms[i]);
    for (const node of [arm, fork.querySelectorAll("path")[i], fork.querySelectorAll("circle")[i]]) {
      node.classList.toggle("excluded", status === "excluded");
    }
  });
  fork.hidden = false;
}

const proof = tool("p", ({ proof: text, spans, error }) => {
  check.disabled = false;
  $("#path-count").textContent = "Blood verify";
  if (error) {
    state.textContent = `${error} Try hgb --proof ${current.file} locally.`;
    return;
  }
  highlight(spans);
  report.hidden = false;
  report.querySelector("pre").textContent = text;
  // Read only the compiler's reachability section, never the echoed Ruby line.
  const [paths, types] = text.split("\n\nType check ", 2);
  const branches = [...paths.matchAll(/^(\d+):(\d+)  .+?  (\S+): (\w+) (possible|excluded), (\w+) (possible|excluded) \((.*)\)$/gm)];
  if (branches.length) {
    const excluded = branches.reduce((n, b) => n + (b[5] === "excluded") + (b[7] === "excluded"), 0);
    $("#path-count").textContent = `${excluded} of ${2 * branches.length} outcomes excluded`;
    site.replaceChildren(...branches.map(([, line, col, kind], i) => new Option(`L${line}:${col} · ${kind}`, i)));
    site.hidden = branches.length === 1;
    site.onchange = () => displayBranch(branches[site.selectedIndex]);
    if (version !== null) site.selectedIndex = Math.max(0, branches.findIndex(b =>
      (!current.line || current.line === +b[1]) && (!current.kind || current.kind === b[3])));
    site.onchange();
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
  site.hidden = fork.hidden = report.hidden = verdict.hidden = true;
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
    $("#quantity").hidden = current !== examples[0];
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
