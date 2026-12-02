import { useEffect, useRef, useState } from "react";

/** Run `fn` now and every `ms`; returns the latest value (undefined until first success). */
export function usePoll<T>(fn: () => Promise<T>, deps: unknown[], ms = 10_000, enabled = true) {
  const [data, setData] = useState<T>();
  const [error, setError] = useState<unknown>();
  const [loading, setLoading] = useState(false);
  const ref = useRef(fn);
  ref.current = fn;

  const [tick, setTick] = useState(0);
  useEffect(() => {
    if (!enabled) return;
    let alive = true;
    const run = async () => {
      setLoading(true);
      try {
        const v = await ref.current();
        if (alive) { setData(v); setError(undefined); }
      } catch (e) {
        if (alive) setError(e);
      } finally {
        if (alive) setLoading(false);
      }
    };
    void run();
    const id = setInterval(run, ms);
    return () => { alive = false; clearInterval(id); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [...deps, ms, enabled, tick]);

  return { data, error, loading, refetch: () => setTick((t) => t + 1) };
}
