const motion = document.querySelector('#motion');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const tour = document.querySelector('#tour');
const tourStatus = document.querySelector('#tour-status');
let timer;

const track = document.querySelector('.track');
track.append(track.firstElementChild.cloneNode(true));

function stopTour() {
  clearInterval(timer);
  timer = undefined;
  tour.textContent = 'Play tour';
  tourStatus.textContent = '';
}

function setMotion(running) {
  document.documentElement.toggleAttribute('data-running', running);
  if (!running) stopTour();
  motion.title = running ? 'Pause motion' : 'Play motion';
  motion.querySelector('span').textContent = motion.title;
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

// The harness emits simple identifiers followed by three pairs of numbers.
// Leave the printed aggregate intact when offline or when the CSV is stale.
async function loadPrograms() {
  const response = await fetch('./native.csv');
  if (!response.ok) throw new Error(`native.csv: HTTP ${response.status}`);
  const rows = (await response.text()).trim().split('\n').slice(1);
  const samples = rows.map(row => {
    const [name, ...fields] = row.split(',');
    const values = fields.map(Number);
    if (values.length !== 6 || !values.every(n => Number.isFinite(n) && n > 0)) {
      throw new Error(`Invalid benchmark data for ${name}`);
    }
    programs.add(new Option(`${name}.rb`));
    return values;
  });

  const aggregate = chart.cloneNode(true);
  const metrics = [
    ['Median run time', 1, 'ms', 3],
    ['Binary size', 1024, 'KiB', 1],
    ['Median peak memory (RSS)', 1024 ** 2, 'MiB', 2],
  ];
  programs.addEventListener('change', () => {
    if (!programs.selectedIndex) {
      chart.replaceChildren(...aggregate.cloneNode(true).children);
      return;
    }
    const values = samples[programs.selectedIndex - 1];
    chart.querySelectorAll('figure').forEach((figure, metric) => {
      const [label, scale, unit, digits] = metrics[metric];
      const pair = values.slice(metric * 2, metric * 2 + 2);
      const max = Math.max(...pair);
      figure.querySelector('figcaption').textContent = label;
      figure.querySelectorAll('div').forEach((line, i) => {
        line.querySelector('i').style.setProperty('--length', `${100 * pair[i] / max}%`);
        line.querySelector('samp').textContent = `${(pair[i] / scale).toFixed(digits)} ${unit}`;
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
