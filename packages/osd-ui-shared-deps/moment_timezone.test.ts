/*
 * Copyright OpenSearch Contributors
 * SPDX-License-Identifier: Apache-2.0
 */

import moment from 'moment-timezone';

const { timeFormatter } = jest.requireActual<typeof import('@elastic/charts')>('@elastic/charts');

describe('shared Moment Timezone data', () => {
  it.each([
    ['America/Mexico_City', '2026-10-14T12:00:00Z', '06:00 -06:00'],
    ['Asia/Almaty', '2026-10-14T12:00:00Z', '17:00 +05:00'],
    ['America/Vancouver', '2026-12-15T12:00:00Z', '05:00 -07:00'],
    ['Europe/Berlin', '2026-10-14T12:00:00Z', '14:00 +02:00'],
  ])('formats %s at %s as %s', (zone, instant, expected) => {
    expect(moment.utc(instant).tz(zone).format('HH:mm Z')).toBe(expected);
    expect(timeFormatter('HH:mm Z')(Date.parse(instant), { timeZone: zone })).toBe(expected);
  });
});
