// node --no-warnings bench/targets.mjs [hgb]
// Set HGB_WASM_STRIP (e.g. llvm-strip) or HGB_STRIP to measure stripped copies.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { closeSync, copyFileSync, mkdtempSync, openSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { WASI } from 'node:wasi';

const hgb = process.argv[2] ?? './hgb';
const source = fileURLToPath(new URL('./programs/loop.rb', import.meta.url));
const dir = mkdtempSync(join(tmpdir(), 'hgb-deploy-'));
const calls = 100_000;
const report = {};

function median(fn) {
  const samples = [];
  for (let i = 0; i < 7; i++) {
    const start = performance.now();
    fn();
    samples.push(performance.now() - start);
  }
  return samples.sort((a, b) => a - b)[3];
}

function build(target, file) {
  const path = join(dir, file);
  const start = performance.now();
  execFileSync(hgb, [source, '--target', target, '-o', path]);
  const data = report[target] = { cold_build_ms: performance.now() - start, bytes: statSync(path).size };
  const strip = target === 'cdylib' ? process.env.HGB_STRIP : process.env.HGB_WASM_STRIP;
  if (strip) {
    const copy = path + '.stripped';
    copyFileSync(path, copy);
    execFileSync(strip, target === 'cdylib' ? ['-x', copy] : [copy]);
    data.stripped_bytes = statSync(copy).size;
  }
  return path;
}

function compile(target, file) {
  const bytes = readFileSync(file);
  const start = performance.now();
  const module = new WebAssembly.Module(bytes);
  report[target].module_compile_ms = performance.now() - start;
  return module;
}

try {
  report.node_startup_ms = median(() => execFileSync(process.execPath, ['-e', '']));
  const wasm = build('wasm', 'loop.wasm');
  const library = compile('wasm', wasm);
  const { instantiate } = await import(pathToFileURL(wasm + '.mjs'));
  const api = instantiate(library);
  assert.equal(api.advance(4_000_000n), 111912599n);
  report.wasm.fresh_instance_and_bind_ms = median(() => instantiate(library));
  // One iteration per call deliberately exposes binding overhead. Do not
  // compare this with running the entire command in a new WASI instance.
  function repeat() {
    let result;
    for (let i = 0; i < calls; i++) result = api.advance(1n);
    assert.equal(result, 48271n);
  }
  repeat();
  report.wasm.bound_call_ns = median(repeat) * 1e6 / calls;

  const command = compile('wasi', build('wasi', 'command.wasm'));
  function fresh(stdout) {
    const wasi = new WASI({ version: 'preview1', args: ['app'], stdout, returnOnExit: true });
    return { wasi, instance: new WebAssembly.Instance(command, wasi.getImportObject()) };
  }
  const out = join(dir, 'stdout');
  const fd = openSync(out, 'w');
  const { wasi, instance } = fresh(fd);
  assert.equal(wasi.start(instance), 0);
  closeSync(fd);
  assert.equal(readFileSync(out, 'utf8'), '111912599\n');
  const sink = openSync('/dev/null', 'w');
  report.wasi.fresh_context_and_instance_ms = median(() => fresh(sink));
  report.wasi.fresh_command_ms = median(() => {
    const { wasi, instance } = fresh(sink);
    assert.equal(wasi.start(instance), 0);
  });
  closeSync(sink);

  const lib = build('cdylib', process.platform === 'darwin' ? 'loop.dylib' : 'loop.so');
  const host = join(dir, 'host');
  writeFileSync(host + '.c', `
#include <stdio.h>
#include <time.h>
static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1e9 + t.tv_nsec;
}
int main(int argc, char **argv) {
    if (argc == 1) return 0;
    int64_t value;
    if (hgbCall_advance(4000000, &value) || value != 111912599) return 1;
    double start = now();
    for (int i = 0; i < ${calls}; i++) if (hgbCall_advance(1, &value)) return 1;
    double elapsed = now() - start;
    if (value != 48271) return 1;
    printf("%.3f", elapsed / ${calls});
    return 0;
}
`);
  execFileSync(process.env.CC ?? 'cc', ['-O2', '-include', lib + '.h', host + '.c', lib, '-Wl,-rpath,' + dir, '-o', host]);
  report.cdylib.linked_host_startup_ms = median(() => execFileSync(host));
  report.cdylib.bound_call_ns = Array.from({ length: 7 }, () => Number(execFileSync(host, ['run']))).sort((a, b) => a - b)[3];
  console.log(JSON.stringify(report, null, 2));
} finally {
  rmSync(dir, { recursive: true, force: true });
}
