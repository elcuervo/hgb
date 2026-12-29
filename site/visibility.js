const $ = selector => document.querySelector(selector);
const examples = [
  {
    question: "Does adding a gift change the shopper’s original cart?",
    after: `def add_gift(items)
  basket = items
  basket << 9
  basket.length
end

cart = [3, 7]
puts add_gift(cart)
p cart`,
    change: ["basket = items", "basket = items.dup"],
  },
  {
    question: "Which call now writes the order total to stdout?",
    after: `def discount(total)
  puts total
  total / 10
end

def checkout(amount)
  amount - discount(amount)
end

puts checkout(120)`,
    change: ["  puts total\n", ""],
  },
  {
    question: "Can an order exactly 30 days old still be refunded?",
    after: `def refund(days, amount)
  return 0 if days >= 30
  amount
end

puts refund(30, 125)`,
    change: [">= 30", "> 30"],
  },
  {
    question: "Does every call to price need to multiply 6 by 7?",
    after: `def price(quantity)
  quantity * (6 * 7)
end

puts price(3)`,
    change: ["(6 * 7)", "42"],
  },
  {
    question: "Which method has no caller in this file?",
    after: `def old_price(n)
  n * 10
end

def price(n)
  n * 12
end

puts price(3)`,
    change: ["puts price(3)", "puts old_price(3)"],
  },
];
const tips = [
  "Select a flow to find its Ruby line. An alias shares storage; dup makes a shallow copy. These are Ruby bindings, not Blood move checks.",
  "Follow a call site or effect back to Ruby. One static route per method, including guarded operations. Unlinked methods have no path from main.",
  "Select a removed or added fact to jump to that version. hgb compares folded operations, types and order, not formatting. A match doesn’t prove equivalent behavior.",
  "Folded expressions are calculated at compile time. Inline expressions are emitted directly at their use. Counts can overlap; they don’t measure a speedup.",
];
function tag(name, text, cls) {
  const node = document.createElement(name);
  node.textContent = text;
  if (cls) node.className = cls;
  return node;
}

export function mountVisibility(tool) {
  const input = $("#sight-source"), lines = $("#sight-lines"), map = $("#sight-map");
  const count = $("#sight-count"), scope = $("#sight-scope"), example = $("#sight-example");
  const tabs = [...document.querySelectorAll(".sight-tabs button")];
  const revisions = [...document.querySelectorAll("#sight-revisions button[aria-pressed]")];
  const impact = $("#sight-impact"), log = $("#sight-log");
  let pair, side = 1, mode = 0, timer, report, guided = true;
  const worker = tool("v", result => {
    report = result;
    draw();
  });
  function number() {
    lines.textContent = input.value.split("\n").map((_, i) => i + 1).join("\n");
    lines.scrollTop = input.scrollTop;
    input.style.removeProperty("--row");
  }
  function show(index) {
    side = index;
    revisions.forEach((button, i) => button.setAttribute("aria-pressed", i === side));
    input.setAttribute("aria-label", `${revisions[side].textContent} Ruby`);
    input.value = pair[side];
    input.scrollTop = input.scrollLeft = 0;
    number();
    $("#sight-command").textContent = mode === 2 ? "hgb --semantic-diff before.rb after.rb" :
      `hgb --inspect ${side ? "after" : "before"}.rb --${["ownership", "effects", "", "optimizations"][mode]}`;
  }
  function locate(index, line, row) {
    if (index !== side) show(index);
    map.querySelector('[aria-pressed="true"]')?.setAttribute("aria-pressed", false);
    row?.setAttribute("aria-pressed", true);
    input.style.setProperty("--row", line - 1);
    input.scrollTop = (line - 1) * parseFloat(getComputedStyle(input).lineHeight) - input.clientHeight / 2;
    input.scrollLeft = 0;
    if (matchMedia("(max-width: 800px)").matches) input.scrollIntoView({ block: "nearest" });
  }
  function routeTitle(route, calls) {
    const title = document.createElement("h3");
    const steps = route.split(" → ");
    steps.forEach((name, i) => {
      if (i) title.append(" → ");
      const call = i + 1 < steps.length && calls.get(`${name}→${steps[i + 1]}`);
      if (!call) {
        title.append(name);
        return;
      }
      const hop = tag("button", `${name}:L${call.line}`);
      hop.setAttribute("aria-pressed", false);
      hop.onclick = () => locate(side, call.line, hop);
      title.append(hop);
    });
    return title;
  }
  function explain(heading, message) {
    impact.replaceChildren(tag("strong", heading), message);
    impact.hidden = false;
  }
  function highlight(fact, index, row) {
    const label = `${mode === 2 ? (index ? "After" : "Before") + " · " : ""}${fact.scope} · L${fact.line}`;
    if (fact.impact || fact.detail) explain(label, fact.impact || fact.detail);
    else explain(label, `${fact.value}${fact.target ? " → " + fact.target : ""}`);
    locate(index, fact.line, row);
  }
  function drawOptimizations() {
    const { folded, inlined, changes, rewrites } = report;
    count.textContent = `${folded} folded · ${inlined} inline`;
    log.hidden = !changes;
    log.querySelector("pre").textContent = changes;
    const ruby = pair[side].split("\n");
    const first = rewrites.find(r => r.kind === "fold") || rewrites[0];
    if (!first) {
      map.append(tag("p", "No folded or inline expressions. Check the pass decisions for other rewrites."));
      return;
    }
    for (const step of rewrites) {
      const row = tag("button", "", "sight-row");
      row.setAttribute("aria-pressed", step === first);
      const fold = step.kind === "fold";
      row.append(tag("span", `L${step.line}`, "location"),
        tag("span", fold ? "Folded at compile time" : "Inline Blood", "kind"),
        tag("span", step.label), tag("b", "→"), tag("span", step.result, "sink"));
      function describe() {
        const message = fold ? `hgb computes ${step.label} → ${step.result} at compile time. The executable doesn’t repeat this calculation.` :
          `hgb emits ${step.result} at its use instead of creating a separate temporary.`;
        explain(step.line ? `L${step.line} · ${ruby[step.line - 1].trim()}` : "Generated expression", message);
      }
      row.onclick = () => { describe(); locate(side, step.line, row); };
      if (step === first) {
        describe();
        input.style.setProperty("--row", step.line - 1);
      }
      map.append(row);
    }
  }
  function draw() {
    map.replaceChildren();
    map.scrollTop = 0;
    scope.hidden = impact.hidden = log.hidden = true;
    if (!report) return;
    const { error, before_error, facts, removed } = report;
    if (error || before_error) {
      const index = error ? (mode === 2 ? 1 : side) : 0;
      const problem = error || before_error;
      count.textContent = facts || report.rewrites ? `${index ? "After" : "Before"} · cannot analyze` : "Analysis unavailable";
      map.append(tag("pre", problem, "failure"));
      const line = problem.match(/^(\d+):/);
      if (line) locate(index, Number(line[1]));
      return;
    }
    if (mode === 3) return drawOptimizations();
    const rows = mode === 2 ? [...removed, ...facts.filter(f => f.added)] :
      facts.filter(f => mode === 1 ? f.route : f.kind !== "control");
    const methods = new Set(rows.map(f => f.scope));
    const filter = methods.has(scope.value) ? scope.value : "";
    scope.replaceChildren(new Option("All methods", ""), ...Array.from(methods, name => new Option(name, name)));
    scope.value = filter;
    scope.hidden = methods.size < 2;
    const visible = filter ? rows.filter(f => f.scope === filter) : rows;
    const label = ["flow", "effect", "change"][mode];
    count.textContent = `${visible.length} ${label}${visible.length === 1 ? "" : "s"}`;
    if (!visible.length) {
      map.append(tag("p", ["No value flow.", "No tracked effects.", "No changes in tracked facts."][mode]));
      return;
    }
    const focus = visible.find(f => (mode !== 2 || f.added) && f.kind === "mutate" && f.impact) ||
      visible.find(f => (mode !== 2 || f.added) && (f.impact || f.detail)) || visible[0];
    const fragment = document.createDocumentFragment();
    const calls = new Map();
    if (mode === 1) {
      for (const fact of facts) {
        if (!fact.callee) continue;
        const key = `${fact.scope}→${fact.callee}`;
        if (!calls.has(key)) calls.set(key, fact);
      }
    }
    let previous;
    for (const fact of visible) {
      const index = mode === 2 ? Number(fact.added) : side;
      const title = (mode === 2 ? (index ? "+ After  /  " : "− Before  /  ") : "") + (mode === 1 ? fact.route : fact.scope);
      if (title !== previous) fragment.append(mode === 1 ? routeTitle(title, calls) : tag("h3", title));
      previous = title;
      const row = document.createElement(fact.line ? "button" : "div");
      row.className = "sight-row " + (mode === 2 ? (index ? "added" : "removed") : fact.route ? "effect" : "");
      row.append(tag("span", fact.line ? `L${fact.line}` : "—", "location"),
        tag("span", [fact.kind, fact.ty].filter(Boolean).join(" · "), "kind"), tag("span", fact.value));
      if (fact.target) row.append(tag("b", "→"), tag("span", fact.target, "sink"));
      if (fact.detail) row.append(tag("span", fact.detail, "detail"));
      if (fact.line) {
        row.setAttribute("aria-pressed", false);
        row.onclick = () => highlight(fact, index, row);
        if (fact === focus) row.setAttribute("aria-pressed", true);
      }
      fragment.append(row);
    }
    map.append(fragment);
    const selected = map.querySelector('[aria-pressed="true"]');
    if (selected) {
      if (mode !== 2 || side === Number(focus.added)) input.style.setProperty("--row", focus.line - 1);
      const offset = selected.getBoundingClientRect().top - map.getBoundingClientRect().top;
      if (offset + selected.offsetHeight > map.clientHeight) map.scrollTop = offset - map.clientHeight / 2;
    }
    const original = examples[example.selectedIndex];
    const matching = pair[1] === original.after && pair[0] === original.after.replace(...original.change);
    if (matching && !filter && example.selectedIndex === 0 && (side || mode === 2)) {
      explain("Shared cart · L2–3", "Removing .dup saves a copy but changes the caller’s cart. Both versions return 3. Only After adds 9 to the original array.");
    } else if (matching && !filter && example.selectedIndex === 2 && mode === 2) {
      explain("Refund cutoff · L2", "At exactly 30 days the refund drops from 125 to 0. The new >= guard rejects a day that > allowed.");
    } else if (focus.impact || focus.detail) {
      explain(`${focus.scope} · L${focus.line}`, focus.impact || focus.detail);
    } else if (mode === 2) {
      explain("Review the changed operations", "Select a removed or added row to see the corresponding revision.");
    }
  }
  function inspect(delay = 0) {
    clearTimeout(timer);
    worker.cancel();
    report = null;
    count.textContent = "Checking Ruby…";
    draw();
    timer = setTimeout(() => {
      if (mode === 3) worker.send(pair[side], "o");
      else worker.send(JSON.stringify(mode === 2 ? pair : [pair[side]]));
    }, delay);
  }
  function chooseMode(i) {
    mode = i;
    tabs.forEach((button, j) => button.setAttribute("aria-pressed", j === mode));
    $("#sight-tip").textContent = tips[mode];
  }
  function reset() {
    const { after, change, question } = examples[example.selectedIndex];
    pair = [after.replace(...change), after];
    $("#sight-question").textContent = question;
    scope.value = "";
    show(1);
    inspect();
  }
  revisions.forEach((button, i) => button.onclick = () => {
    show(i);
    if (mode !== 2) inspect();
    else map.querySelector('[aria-pressed="true"]')?.setAttribute("aria-pressed", false);
  });
  tabs.forEach((button, i) => button.onclick = () => {
    chooseMode(i);
    if (guided) {
      example.selectedIndex = i;
      reset();
    } else {
      show(side);
      inspect();
    }
  });
  input.oninput = () => {
    guided = false;
    $("#sight-question").textContent = "Your Ruby";
    pair[side] = input.value;
    number();
    inspect(300);
  };
  input.onscroll = () => { lines.scrollTop = input.scrollTop; };
  $("#sight-save").onclick = () => {
    guided = false;
    pair[0] = pair[1];
    side = 1;
    tabs[2].click();
    input.focus();
  };
  scope.onchange = draw;
  example.onchange = () => {
    guided = false;
    chooseMode(example.selectedIndex < tabs.length ? example.selectedIndex : 0);
    reset();
  };
  $("#sight-reset").onclick = () => {
    guided = true;
    reset();
  };
  chooseMode(0);
  const lazy = new IntersectionObserver(([entry]) => {
    if (entry.intersectionRatio < 0.01) return;
    lazy.disconnect();
    if (!pair) reset();
  }, { threshold: 0.01 });
  lazy.observe($("#visibility"));
}
