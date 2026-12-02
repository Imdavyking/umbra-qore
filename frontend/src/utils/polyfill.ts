const proc = (globalThis as any).process;
if (typeof proc !== "undefined" && !proc.cwd) {
  proc.cwd = () => "/";
}
