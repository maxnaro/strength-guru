import { resolve } from "node:path";
import { build } from "vite";

await build({
  configFile: false,
  build: {
    outDir: resolve(process.argv[2] ?? "build"),
    emptyOutDir: false,
    lib: {
      entry: "replica/replica-bridge.ts",
      name: "StrengthGuruReplica",
      formats: ["iife"],
      fileName: () => "replica-bridge.js",
    },
  },
});
