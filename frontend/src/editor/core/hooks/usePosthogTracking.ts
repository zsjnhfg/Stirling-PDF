import { useEffect } from "react";
import { setActivePosthog } from "@editor/services/analytics";

/**
 * offline build: product analytics is removed.
 *
 * <p>Upstream lazily imported posthog-js here and pointed it at eu.i.posthog.com. This build never
 * loads the SDK (the dynamic import is gone, so no chunk is even emitted) and never publishes a
 * client, which makes every capture() call in services/analytics.ts a no-op.
 */
export function usePosthogTracking(): void {
  useEffect(() => {
    setActivePosthog(null);
  }, []);
}
