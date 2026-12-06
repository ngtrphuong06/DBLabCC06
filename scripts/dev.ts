// Starts the backend (http://localhost:5000/api) and the frontend (http://localhost:5173)
// in one terminal, each output line tagged [api] or [web]. Ctrl+C stops both;
// if one of them crashes, the other is stopped too.
// Usage from the repo root: bun run dev
import { join } from "node:path";

const root = join(import.meta.dir, "..");

const apps = [
  { name: "api", cwd: join(root, "app", "backend"), color: "\x1b[36m" },
  { name: "web", cwd: join(root, "app", "frontend"), color: "\x1b[35m" },
];

async function forward(stream: ReadableStream<Uint8Array>, tag: string, out: NodeJS.WriteStream) {
  const decoder = new TextDecoder();
  let pending = "";
  for await (const chunk of stream) {
    pending += decoder.decode(chunk, { stream: true });
    const lines = pending.split(/\r?\n/);
    pending = lines.pop() ?? "";
    for (const line of lines) out.write(tag + line + "\n");
  }
  if (pending) out.write(tag + pending + "\n");
}

// Each child runs in its own folder, so Bun loads that app's own .env file.
// A PORT inherited from this terminal would override the backend's .env and
// put both apps on one port, so it is not passed on.
const childEnv = { ...process.env };
delete childEnv.PORT;

const procs = apps.map((app) => {
  const proc = Bun.spawn(["bun", "run", "dev"], { cwd: app.cwd, env: childEnv, stdout: "pipe", stderr: "pipe" });
  const tag = `${app.color}[${app.name}]\x1b[0m `;
  forward(proc.stdout, tag, process.stdout);
  forward(proc.stderr, tag, process.stderr);
  return proc;
});

let stopping = false;
function stopAll(code = 0) {
  if (stopping) return;
  stopping = true;
  for (const proc of procs) {
    if (proc.exitCode !== null) continue;
    // On Windows "bun run dev" starts Vite as a child process; kill the whole tree.
    if (process.platform === "win32") {
      Bun.spawnSync(["taskkill", "/pid", String(proc.pid), "/T", "/F"], { stdout: "ignore", stderr: "ignore" });
    } else {
      proc.kill();
    }
  }
  process.exit(code);
}

process.on("SIGINT", () => stopAll(0));
process.on("SIGTERM", () => stopAll(0));

const first = await Promise.race(procs.map((proc, i) => proc.exited.then((code) => ({ i, code }))));
console.error(`[${apps[first.i].name}] exited with code ${first.code}; stopping the other app.`);
stopAll(first.code || 1);
