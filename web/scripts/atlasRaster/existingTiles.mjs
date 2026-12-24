import { existsSync, readdirSync } from 'node:fs';
import path from 'node:path';

function readColumn(dir) {
  const names = new Set();
  try {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      if (entry.isSymbolicLink() && !existsSync(path.join(dir, entry.name))) continue;
      names.add(entry.name);
    }
    return names;
  } catch (error) {
    // A new output tree has no columns. Where listing is forbidden,
    // individual files can still be accessible by their exact paths.
    return error.code === 'ENOENT' ? new Set() : null;
  }
}

/**
 * During planning no workers have started. Read each requested column once
 * per style and zoom, then discard the index before rendering. The receipt
 * still comes from a fresh scan after all writes have finished.
 */
export function existingTiles(zoomDir) {
  const columns = new Map();
  return (x, y) => {
    if (!columns.has(x)) columns.set(x, readColumn(path.join(zoomDir, String(x))));
    const file = `${y}.webp`;
    return columns.get(x)?.has(file) ?? existsSync(path.join(zoomDir, String(x), file));
  };
}
