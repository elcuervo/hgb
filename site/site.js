const motion = document.querySelector('#motion');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const tour = document.querySelector('#tour');
const tourStatus = document.querySelector('#tour-status');
let timer;

function stopTour() {
  clearInterval(timer);
  timer = undefined;
  tour.textContent = 'Play tour';
  tourStatus.textContent = '';
}

function setMotion(running) {
  document.documentElement.toggleAttribute('data-running', running);
  if (!running) stopTour();
  motion.querySelector('span').textContent = running ? 'pause motion' : 'play motion';
}

setMotion(!reduced.matches);
motion.hidden = false;
motion.addEventListener('click', () => setMotion(!document.documentElement.hasAttribute('data-running')));
reduced.addEventListener('change', () => setMotion(!reduced.matches));

// Without JavaScript, each example and setup method stays visible under its heading.
for (const group of document.querySelectorAll('.switcher')) {
  const choices = document.createElement('div');
  choices.className = 'choices';
  const panels = Array.from(group.children);
  function show(index) {
    panels.forEach((item, i) => {
      item.hidden = index !== i;
      choices.children[i].setAttribute('aria-pressed', index === i);
    });
  }
  for (const panel of panels) {
    const heading = panel.querySelector('h3');
    const button = document.createElement('button');
    button.textContent = heading.textContent;
    heading.hidden = true;
    const index = choices.childElementCount;
    button.addEventListener('click', () => {
      if (group.contains(tour)) stopTour();
      show(index);
    });
    choices.append(button);
  }
  group.prepend(choices);
  show(0);
  if (group.closest('#viewer')) {
    choices.append(tour);
    tour.hidden = false;
    tour.addEventListener('click', () => {
      if (timer !== undefined) return stopTour();
      let step = 0;
      function advance() {
        const index = ++step % panels.length;
        show(index);
        if (index === 0) stopTour();
        tourStatus.textContent = `${step} of ${panels.length}: ${choices.children[index].textContent}. ${panels[index].querySelector('p').textContent}`;
      }
      tour.textContent = 'Stop tour';
      timer = setInterval(advance, 4800);
      advance();
    });
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) stopTour();
    });
  }
}

for (const button of document.querySelectorAll('.copy')) {
  const code = button.previousElementSibling;
  button.hidden = false;
  let reset;
  button.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(code.textContent);
      button.textContent = 'copied';
    } catch {
      window.getSelection().selectAllChildren(code);
      button.textContent = 'selected';
    }
    clearTimeout(reset);
    reset = setTimeout(() => { button.textContent = 'copy'; }, 2000);
  });
}

const chart = document.querySelector('.chart');
const programs = document.querySelector('#benchmarks select');
if ('IntersectionObserver' in window) {
  const observer = new IntersectionObserver(entries => {
    if (!entries[0].isIntersecting) return;
    chart.classList.add('entered');
    observer.disconnect();
  });
  observer.observe(chart);
}

// The CSV contains benchmark identifiers and four numeric columns, no quoted fields.
async function loadPrograms() {
  const response = await fetch('./native.csv');
  if (!response.ok) throw new Error(`native.csv: HTTP ${response.status}`);
  const rows = (await response.text()).trim().split('\n').slice(1);
  const totals = [0, 0, 0, 0];
  const samples = rows.map(row => {
    const [name, ...fields] = row.split(',');
    programs.add(new Option(`${name}.rb`));
    const values = fields.map(Number);
    values.forEach((value, i) => { totals[i] += value; });
    return values;
  });
  samples.unshift(totals);
  programs.addEventListener('change', () => {
    const index = programs.selectedIndex;
    const values = samples[index];
    chart.querySelectorAll('figure').forEach((figure, metric) => {
      const pair = values.slice(metric * 2, metric * 2 + 2);
      const max = Math.max(...pair);
      const scale = metric === 0 ? 1 : index ? 1024 : 1024 ** 2;
      const unit = metric === 0 ? 'ms' : index ? 'KiB' : 'MiB';
      const digits = metric === 0 ? (index ? 3 : 1) : 2;
      const format = new Intl.NumberFormat('en-US', { minimumFractionDigits: digits, maximumFractionDigits: digits });
      figure.querySelector('figcaption').textContent = metric === 0
        ? (index ? 'Median run time' : 'Sum of median run times')
        : (index ? 'Binary size' : 'Combined binary size');
      figure.querySelectorAll('div').forEach((line, i) => {
        line.querySelector('i').style.setProperty('--length', `${100 * pair[i] / max}%`);
        line.querySelector('samp').textContent = `${format.format(pair[i] / scale)} ${unit}`;
      });
    });
  });
  programs.hidden = false;
}

loadPrograms().catch(error => console.error(error));

// The demo calls the same checked BigInt binding that hgb emits for users.
async function startDemo() {
  const form = document.querySelector('#run');
  const status = document.querySelector('#wasm-status');
  const input = form.querySelector('input');
  const output = form.querySelector('output');
  const [{ instantiate }, response] = await Promise.all([
    import('./wasm/loop.wasm.mjs'),
    fetch('./wasm/loop.wasm'),
  ]);
  if (!response.ok) throw new Error(`loop.wasm: HTTP ${response.status}`);
  const module = await WebAssembly.compile(await response.arrayBuffer());
  const api = instantiate(module);
  function run() {
    const steps = BigInt(input.valueAsNumber);
    output.value = `advance(${steps}) = ${api.advance(steps)}`;
  }
  form.addEventListener('submit', event => {
    event.preventDefault();
    run();
  });
  run();
  form.hidden = false;
  status.hidden = true;
}

const wasm = document.querySelector('#wasm');
wasm.addEventListener('toggle', function loadDemo() {
  if (!wasm.open) return;
  wasm.removeEventListener('toggle', loadDemo);
  startDemo().catch(error => {
    console.error(error);
    document.querySelector('#wasm-status').append(' The live module could not load. Serve the built site over HTTP and reload to try it.');
  });
});
