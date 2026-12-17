/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import { csvValueNeedsQuotes, neutralizeCsvFormula } from './neutralize_csv_formula';

describe('neutralizeCsvFormula', () => {
  it.each([
    '=1+1',
    '+1+1',
    '-2+3',
    '@SUM(1+1)',
    '\t=1+1',
    '\r=1+1',
    '＝1+1',
    '＋1',
    '－1',
    '＠a',
    '-',
    '-5KB',
    '-$5.00',
    '@user',
  ])('prefixes %j with an apostrophe', (value) => {
    expect(neutralizeCsvFormula(value)).toBe(`'${value}`);
  });

  it.each(['-5', '+1.5', '-1,234.5', '.5', '-1e3', '-5%', 'a=1', 'alice', ''])(
    'keeps %j as it is',
    (value) => {
      expect(neutralizeCsvFormula(value)).toBe(value);
    }
  );

  it('keeps values that are not strings as they are', () => {
    const array = ['=1+1', 'x'];
    const object = { a: '=1+1' };
    expect(neutralizeCsvFormula(-5)).toBe(-5);
    expect(neutralizeCsvFormula(true)).toBe(true);
    expect(neutralizeCsvFormula(null)).toBe(null);
    expect(neutralizeCsvFormula(undefined)).toBe(undefined);
    expect(neutralizeCsvFormula(array)).toBe(array);
    expect(neutralizeCsvFormula(object)).toBe(object);
  });
});

describe('csvValueNeedsQuotes', () => {
  it.each([
    ['foo,=1+1', ','],
    ['foo;=1+1', ';'],
    ['say "hi"', ','],
    ['a\nb', ','],
    ['a\rb', ','],
  ])('quotes %j with the separator %j', (value, separator) => {
    expect(csvValueNeedsQuotes(value, separator)).toBe(true);
  });

  it.each([
    ['foo,bar', ';'],
    ['alice', ','],
    ['=1+1', ','],
    ['a b', ''],
  ])('does not quote %j with the separator %j', (value, separator) => {
    expect(csvValueNeedsQuotes(value, separator)).toBe(false);
  });
});
