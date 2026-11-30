import { defineConfig, type Plugin } from "vite";
import elmPlugin from "vite-plugin-elm";
import {
  cpSync,
  createReadStream,
  existsSync,
  mkdirSync,
  statSync,
} from "node:fs";
import type { IncomingMessage, ServerResponse } from "node:http";
import { extname, join, resolve } from "node:path";

const staticDir = resolve(import.meta.dirname, "static");

// Where `nix run .#serve-api` listens.
const apiOrigin = "http://127.0.0.1:8080";

const mimeTypes: Record<string, string> = {
  ".json": "application/json",
  ".jsonl": "application/jsonl",
  ".geojson": "application/geo+json",
  ".png": "image/png",
  ".webp": "image/webp",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".svg": "image/svg+xml",
};

function sendFile(res: ServerResponse, filePath: string): boolean {
  if (!existsSync(filePath) || !statSync(filePath).isFile()) return false;
  const mime = mimeTypes[extname(filePath).toLowerCase()];
  if (mime) res.setHeader("Content-Type", mime);
  createReadStream(filePath).pipe(res);
  return true;
}

// What answers `/api` while no server is running, out of the one round the
// export keeps under `static/wec`: one path is the other with its root
// replaced. Every other round is in the rows and nowhere else, so this answers
// for it with the 502 below rather than with a race that never ran.
function serveExport(urlPath: string, res: ServerResponse): void {
  const exported = urlPath.startsWith("/api/wec/")
    ? join(staticDir, "wec", urlPath.slice("/api/wec/".length))
    : "";
  if (exported.startsWith(staticDir) && sendFile(res, exported)) return;
  res.statusCode = 502;
  res.end("no API server, and nothing exported at this path");
}

// The headers the server's answer is made of. `Accept-Encoding` is not among
// them on purpose: `fetch` decodes whatever it accepted, so asking for gzip
// here would leave this hop holding a decoded body under a header saying it is
// compressed.
const forwarded = ["content-type", "etag", "cache-control"];

// Forwarded by hand rather than by `server.proxy`: Vite answers a proxy error
// with a 500 of its own, and a handler added to that proxy cannot get to the
// response first.
function apiServer(): Plugin {
  return {
    name: "serve-api",
    configureServer(server) {
      server.middlewares.use("/api", async (req, res) => {
        const urlPath = "/api" + decodeURIComponent((req.url ?? "").split("?")[0]);
        try {
          const answer = await fetch(apiOrigin + urlPath, {
            headers: revalidating(req),
          });
          res.statusCode = answer.status;
          for (const name of forwarded) {
            const value = answer.headers.get(name);
            if (value) res.setHeader(name, value);
          }
          if (answer.status === 304) res.end();
          else res.end(Buffer.from(await answer.arrayBuffer()));
        } catch {
          serveExport(urlPath, res);
        }
      });
    },
  };
}

function revalidating(req: IncomingMessage): Record<string, string> {
  const tag = req.headers["if-none-match"];
  return typeof tag === "string" ? { "If-None-Match": tag } : {};
}

// Serve (dev) and copy (build) the `static/` directory at `/static`. It is kept
// outside `public/` so the paths the CLI writes under `static/` stay stable.
function staticAssets(): Plugin {
  return {
    name: "serve-static-dir",
    configureServer(server) {
      server.middlewares.use("/static", (req, res, next) => {
        const urlPath = decodeURIComponent((req.url ?? "").split("?")[0]);
        const filePath = join(staticDir, urlPath);
        if (filePath.startsWith(staticDir) && sendFile(res, filePath)) return;
        next();
      });
    },
    closeBundle() {
      if (!existsSync(staticDir)) return;
      const dist = resolve(import.meta.dirname, "dist");
      // The rounds are asked for at `/api/wec`, which is where the dev server answers them from too -- out of its own files when no server is up.
      // A bundle with none behind it needs the same words to resolve, and the Le Mans laps are 24MB, so they are placed once rather than copied twice.
      const rounds = join(staticDir, "wec");
      cpSync(staticDir, join(dist, "static"), {
        recursive: true,
        filter: (src) => resolve(src) !== rounds,
      });
      if (!existsSync(rounds)) return;
      mkdirSync(join(dist, "api"), { recursive: true });
      cpSync(rounds, join(dist, "api/wec"), { recursive: true });
    },
  };
}

export default defineConfig({
  // `@/*` is the import alias `components.json` names, so it has to resolve the
  // same way here as it does in `tsconfig.json` for `shadcn add` to write
  // imports this build can follow.
  resolve: { alias: { "@": resolve(import.meta.dirname, "src") } },
  // `debug: false` disables the Elm time-travel debugger overlay in dev so it
  // never appears in VRT screenshots. Production build still optimizes because
  // `vite build` sets NODE_ENV=production (optimize defaults to true then).
  plugins: [elmPlugin({ debug: false }), staticAssets(), apiServer()],
  publicDir: "public",
  server: { port: 1234, strictPort: true },
  build: {
    outDir: "dist",
    emptyOutDir: true,
    rollupOptions: {
      onwarn(warning, warn) {
        // Base UI and whichever vendored components `shadcn add` writes a
        // "use client" onto carry one; nothing in this bundle reads the
        // directive, and Rollup reports every file that has one.
        if (warning.code === "MODULE_LEVEL_DIRECTIVE") return;
        warn(warning);
      },
    },
  },
});
