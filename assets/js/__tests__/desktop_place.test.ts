// The desktop's windows: one kept from a larger screen comes back on this one.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { keptOnScreen } from '../desktop_place';

test('a window stays where it fits', () => assert.equal(keptOnScreen({ x: 100, y: 80, width: 900, height: 600 }, 1920, 1000), null));
test('one off the screen comes back on it', () => assert.deepEqual(keptOnScreen({ x: 1900, y: 900, width: 900, height: 600 }, 1366, 700), { x: 466, y: 100, width: 900, height: 600 }));
test('one larger than the screen shrinks', () => assert.deepEqual(keptOnScreen({ x: 50, y: 50, width: 2400, height: 1300 }, 1366, 700), { x: 0, y: 0, width: 1366, height: 700 }));
