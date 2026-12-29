// One WASI instance per console session or proof. The only imports are stdio
// and exit. The worker never receives a URL or a file handle from Ruby.
const encoder = new TextEncoder();
const decoder = new TextDecoder();
const exit = Symbol("exit");
let compiled, api, mode, input, stack, status, started;
let output = "", written = 0;

function fd_write(fd, ptr, count, result) {
  if (fd !== 1 && fd !== 2) return 8; // BADF
  const memory = api.memory.buffer;
  const iov = new Uint32Array(memory, ptr, count * 2);
  let total = 0;
  for (let i = 0; i < iov.length; i += 2) {
    const len = iov[i + 1];
    written += len;
    if (mode === "h" && written > 65536) throw new Error("Output exceeded 64 KiB.");
    if (mode === "p" && written > 1048576) throw new Error("Proof exceeded 1 MiB.");
    output += decoder.decode(new Uint8Array(memory, iov[i], len), { stream: true });
    total += len;
  }
  new Uint32Array(memory, result, 1)[0] = total;
  return 0;
}

function fd_read(fd, ptr, count, result) {
  if (fd !== 0) return 8;
  if (api.asyncify_get_state() === 2) api.asyncify_stop_rewind();
  if (!input.length && mode === "h") {
    // Asyncify saves the suspended read in one extra page. No Ruby runs
    // between unwind and rewind, and the next read resumes without replay.
    if (!stack) stack = api.memory.grow(1) * 65536;
    new Uint32Array(api.memory.buffer, stack, 2).set([stack + 8, stack + 65536]);
    api.asyncify_start_unwind(stack);
    return 0;
  }
  const memory = api.memory.buffer;
  const [dest, size] = new Uint32Array(memory, ptr, 2);
  // Return a single line per read so prompts and pasted source stay in order.
  const line = mode === "h" ? input.indexOf(10) + 1 : 0;
  const n = count ? Math.min(size, line || input.length) : 0;
  const chunk = input.subarray(0, n);
  new Uint8Array(memory, dest, n).set(chunk);
  if (mode === "h" && started) output += decoder.decode(chunk, { stream: true });
  started = true;
  input = input.subarray(n);
  new Uint32Array(memory, result, 1)[0] = n;
  return 0;
}

async function run(request) {
  written = 0;
  output = "";
  if (!api || request.mode === "p") {
    // A proof needs fresh memory, not another download on every slider step.
    compiled ??= await WebAssembly.compileStreaming(fetch("wasm/browser.wasm?v=4"));
    mode = request.mode;
    started = false;
    status = 0;
    const instance = await WebAssembly.instantiate(compiled, {
      wasi_snapshot_preview1: {
        fd_read, fd_write,
        proc_exit(code) { status = code; throw exit; },
      },
    });
    api = instance.exports;
  }
  const source = mode === "h" ? request.source.replace(/\n?$/, "\n") : request.source;
  input = encoder.encode(started ? source : mode + source);
  if (stack) api.asyncify_start_rewind(stack);
  const start = performance.now();
  try {
    api._start();
  } catch (error) {
    if (error !== exit) throw error;
  }
  const elapsed = performance.now() - start;
  const waiting = api.asyncify_get_state() === 1;
  if (waiting) api.asyncify_stop_unwind();
  if (status === 2) throw new Error("Blood could not read the source or write the result.");
  const text = output + decoder.decode();
  postMessage(mode === "p" ? JSON.parse(text) : { text, done: !waiting, elapsed });
}

onmessage = ({ data }) => {
  run(data).catch((error) => postMessage({ error: error.message }));
};
