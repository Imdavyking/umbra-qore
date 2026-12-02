import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";
import { nodePolyfills } from "vite-plugin-node-polyfills";
import wasm from "vite-plugin-wasm";

// Barretenberg (multi-thread wasm) needs cross-origin isolation.
const isolationHeaders = {
  "Cross-Origin-Opener-Policy": "same-origin",
  "Cross-Origin-Embedder-Policy": "require-corp",
};

export default defineConfig({
  plugins: [
    tailwindcss(),
    react(),
    wasm(),
    nodePolyfills({ include: ["process", "util", "path", "buffer"] }),
  ],
  define: { global: "globalThis" },
  server: { headers: isolationHeaders },
  preview: { headers: isolationHeaders },
  optimizeDeps: {
    exclude: [
      "@aztec/bb.js",
      "@noir-lang/noir_js",
      "@noir-lang/acvm_js",
      "@noir-lang/noirc_abi",
    ],
    // bb.js is excluded from pre-bundling, so its CJS-only deps must be pre-bundled explicitly
    include: ["pino"],
    esbuildOptions: { target: "esnext" },
  },
  build: { target: "esnext" },
});
