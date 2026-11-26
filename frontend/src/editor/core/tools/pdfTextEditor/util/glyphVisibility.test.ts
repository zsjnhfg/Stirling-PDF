import { describe, expect, it } from "vitest";
import { shouldShowGlyphs } from "./glyphVisibility";

describe("shouldShowGlyphs", () => {
  it("hides the overlay glyphs while the page raster shows the current text", () => {
    expect(
      shouldShowGlyphs({
        dragging: false,
        stalled: false,
        edited: false,
        invisible: false,
      }),
    ).toBe(false);
  });

  it("shows the overlay glyphs as soon as the box holds text the page has not rasterised", () => {
    // Regression: this window used to stay transparent, so typed characters were
    // invisible and the caret sat on stale glyphs until the engine caught up.
    expect(
      shouldShowGlyphs({
        dragging: false,
        stalled: false,
        edited: true,
        invisible: false,
      }),
    ).toBe(true);
  });

  it("still shows the drag chip and the stalled run", () => {
    expect(
      shouldShowGlyphs({
        dragging: true,
        stalled: false,
        edited: false,
        invisible: false,
      }),
    ).toBe(true);
    expect(
      shouldShowGlyphs({
        dragging: false,
        stalled: true,
        edited: false,
        invisible: false,
      }),
    ).toBe(true);
  });

  it("never paints an invisible (OCR) text layer, whatever else is true", () => {
    expect(
      shouldShowGlyphs({
        dragging: true,
        stalled: true,
        edited: true,
        invisible: true,
      }),
    ).toBe(false);
  });
});
