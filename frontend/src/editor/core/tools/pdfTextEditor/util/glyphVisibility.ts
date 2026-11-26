/**
 * Whether the overlay should paint the run's text itself (with an editing mask
 * underneath) instead of staying transparent and letting the page raster show
 * through.
 *
 * On the page raster the text is crisp and in the real PDF font, so the overlay
 * hides its own glyphs and only draws a caret. That only works while the raster
 * still shows the run's CURRENT text. As soon as the box holds different text -
 * the engine re-measures pen positions and re-rasterises a moment later - the
 * raster is stale and the transparent overlay leaves the user typing into
 * invisible text, with a caret that sits on glyphs the page no longer shows.
 *
 * Showing the overlay's own glyphs in that window keeps the typed characters
 * visible and keeps the caret anchored to the text it is actually editing; the
 * mask it draws at the same time hides the stale ink underneath.
 */
export interface GlyphVisibilityArgs {
  /** The box is being dragged, so it reads as a floating chip. */
  dragging: boolean;
  /** The run has fallen behind its own page render for longer than the stall budget. */
  stalled: boolean;
  /** The box's text differs from the text the page currently has rasterised. */
  edited: boolean;
  /** The run is an invisible text layer (OCR); it must never be painted. */
  invisible: boolean;
}

export function shouldShowGlyphs({
  dragging,
  stalled,
  edited,
  invisible,
}: GlyphVisibilityArgs): boolean {
  if (invisible) return false;
  return dragging || stalled || edited;
}
