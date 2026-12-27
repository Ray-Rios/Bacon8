type Place = { x: number; y: number; width: number; height: number };

/** The window's place moved and made smaller to fit an area this large, or null where it fits already. */
export function keptOnScreen(p: Place, w: number, h: number): Place | null {
  const width = Math.max(300, Math.min(p.width, Math.floor(w))), height = Math.max(200, Math.min(p.height, Math.floor(h)));
  const x = Math.max(0, Math.min(p.x, Math.floor(w) - width)), y = Math.max(0, Math.min(p.y, Math.floor(h) - height));
  return x === p.x && y === p.y && width === p.width && height === p.height ? null : { x, y, width, height };
}
